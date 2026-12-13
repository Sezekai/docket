import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/backup.dart';
import '../core/dates.dart';
import '../core/filterq.dart';
import '../core/model.dart';
import '../core/paths.dart';
import '../core/quickadd.dart';
import '../core/settings.dart';
import '../core/todoist.dart';
import 'app.dart';
import 'calendar_page.dart';
import 'common.dart';
import 'lists.dart';
import 'pickers.dart';
import 'quick_add.dart';
import 'task_detail.dart';
import 'widgets.dart';

/// The Tasks screen: lists on the left, the list in the middle, the open task on the right.
class TasksPage extends StatefulWidget {
  const TasksPage({super.key});
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  @override
  void initState() {
    super.initState();
    openTaskFromToast = (id) => Nav.I.openTask(id);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Nav.I, st, cfg]),
      builder: (context, _) {
        final nav = Nav.I;
        if (nav.task != null && nav.taskWide) {
          return TaskDetail(key: ValueKey('w${nav.task}'), id: nav.task!, wide: true);
        }
        return Row(children: [
          if (!nav.railHidden && !nav.panelsHidden) ...[
            SizedBox(width: cfg.sidebarWidth, child: const Sidebar()),
            Splitter(onDrag: (dx) {
              cfg.sidebarWidth = (cfg.sidebarWidth + dx).clamp(240, 480);
              setState(() {});
            }, onEnd: cfg.save),
          ],
          // Clicking empty space in the list closes the side panel.
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: nav.task == null ? null : nav.closeTask,
              child: ListArea(key: ValueKey(nav.list), listKey: nav.list),
            ),
          ),
          if (nav.task != null) ...[
            Splitter(onDrag: (dx) {
              cfg.detailWidth = (cfg.detailWidth - dx).clamp(320, 720);
              setState(() {});
            }, onEnd: cfg.save),
            SizedBox(width: cfg.detailWidth, child: TaskDetail(key: ValueKey('d${nav.task}'), id: nav.task!)),
          ],
        ]);
      },
    );
  }
}

// ---------------- sidebar ----------------

class Sidebar extends StatefulWidget {
  const Sidebar({super.key});
  @override
  State<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<Sidebar> {
  final searchCtl = TextEditingController();
  Timer? _deb;
  bool showArchived = false;
  /// Projects whose sub-projects and sections are showing.
  final Set<String> opened = {};
  bool projectsOpen = true, labelsOpen = true, filtersOpen = true;

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([Nav.I, st]), builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final nav = Nav.I;
    Widget item(String key, IconData icon, String label, {Color? iconColor, int? count, Widget? trailing, double indent = 0, VoidCallback? onMenu, bool hasKids = false, bool open = true, VoidCallback? onToggle}) {
      final active = nav.list == key;
      return Hoverable(
        builder: (h) => GestureDetector(
          onTap: () => nav.openList(key),
          onSecondaryTapUp: onMenu == null ? null : (_) => onMenu(),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              height: 27 * sc,
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              padding: EdgeInsets.only(left: 10 + indent, right: 8),
              decoration: BoxDecoration(
                color: active ? lk.tint(tk.panel, 0.12) : (h ? tk.raised : null),
                borderRadius: BorderRadius.circular(lk.rControl),
                border: active ? Border.all(color: lk.outline.withValues(alpha: 0.6), width: 1) : null,
              ),
              child: Row(children: [
                if (hasKids)
                  GestureDetector(onTap: onToggle, child: SizedBox(width: 18 * sc, child: Icon(open ? Icons.expand_more : Icons.chevron_right, size: 16 * sc, color: tk.faint)))
                else if (indent > 0)
                  SizedBox(width: 18 * sc),
                Icon(icon, size: 19 * sc, color: iconColor ?? (active ? lk.acc : tk.sec)),
                const SizedBox(width: 10),
                Expanded(child: Text(label, style: ts(size: 14, w: active ? FontWeight.w600 : null), overflow: TextOverflow.ellipsis)),
                if (h && onMenu != null)
                  Builder(builder: (bctx) => IconBtn(Icons.more_horiz, size: 16, box: 26, onTap: () => onMenu()))
                else if (count != null && count > 0)
                  Text('$count', style: ts(size: 13, c: tk.faint, tab: true)),
                ?trailing,
              ]),
            ),
          ),
        ),
      );
    }

    Widget header(String text, bool open, VoidCallback toggle, {VoidCallback? onAdd, String? addTip}) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 2),
          child: Row(children: [
            GestureDetector(
              onTap: toggle,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Row(children: [
                  Text(text, style: ts(size: 13, c: tk.sec, w: FontWeight.w600)),
                  const SizedBox(width: 2),
                  Icon(open ? Icons.expand_more : Icons.chevron_right, size: 16 * sc, color: tk.faint),
                ]),
              ),
            ),
            const Spacer(),
            if (onAdd != null) IconBtn(Icons.add, size: 18, box: 28, tooltip: addTip, onTap: onAdd),
          ]),
        );

    final rows = <Widget>[];
    // Each project's arrow shows its sub-projects and its sections.
    void projectRows(String? parent, double indent, {bool archived = false}) {
      for (final pr in st.childProjects(parent, archived: archived)) {
        final subs = st.childProjects(pr.id, archived: archived);
        final secs = st.sectionsOf(pr.id);
        final kids = subs.isNotEmpty || secs.isNotEmpty;
        final open = opened.contains(pr.id);
        rows.add(Builder(
          builder: (bctx) => item('project:${pr.id}', Icons.tag, pr.name,
              iconColor: recColor(pr.color),
              count: countFor('project:${pr.id}'),
              indent: indent,
              hasKids: kids,
              open: open,
              onToggle: () => setState(() => open ? opened.remove(pr.id) : opened.add(pr.id)),
              onMenu: () => projectMenu(bctx, pr)),
        ));
        if (kids && open) {
          projectRows(pr.id, indent + 14, archived: archived);
          for (final sec in secs) {
            rows.add(Builder(
              builder: (bctx) => item('section:${sec.id}', Icons.segment, sec.name,
                  iconColor: recColor(pr.color).withValues(alpha: 0.8),
                  count: countFor('section:${sec.id}'),
                  indent: indent + 14,
                  onMenu: () => sectionMenu(bctx, context, sec)),
            ));
          }
        }
      }
    }

    final favs = <Widget>[
      for (final pr in st.projects.where((x) => x.favorite && !x.archived))
        Builder(builder: (bctx) => item('project:${pr.id}', Icons.tag, pr.name, iconColor: recColor(pr.color), count: countFor('project:${pr.id}'), onMenu: () => projectMenu(bctx, pr))),
      for (final l in st.labels.where((x) => x.favorite))
        Builder(builder: (bctx) => item('label:${l.name}', Icons.label_outline, l.name, iconColor: recColor(l.color), count: countFor('label:${l.name}'), onMenu: () => labelMenu(bctx, l))),
      for (final f in st.filters.where((x) => x.favorite))
        Builder(builder: (bctx) => item('filter:${f.id}', Icons.filter_alt_outlined, f.name, iconColor: recColor(f.color), onMenu: () => filterMenu(bctx, f))),
    ];
    if (projectsOpen) projectRows(null, 0);
    final archived = st.childProjects(null, archived: true);
    return Container(
      color: tk.panel,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 16, 10, 8),
          child: Row(children: [
            Expanded(child: Btn('Quick add', icon: Icons.add, onTap: () => showQuickAdd(context, project: _ctxProject()), tooltip: 'Q')),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Field(
            controller: searchCtl,
            focusNode: nav.searchFocus,
            hint: 'Search  ( / )',
            icon: Icons.search,
            onClear: () => nav.openList('today'),
            onChanged: (v) {
              _deb?.cancel();
              _deb = Timer(const Duration(milliseconds: 250), () {
                if (v.trim().isEmpty) return;
                if (nav.list.startsWith('search:')) {
                  nav.list = 'search:${v.trim()}';
                  nav.changed();
                } else {
                  nav.openList('search:${v.trim()}');
                }
              });
            },
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 12), children: [
            item('inbox', Icons.inbox_outlined, 'Inbox', iconColor: const Color(0xFF4A8CF2), count: countFor('inbox')),
            item('today', Icons.today, 'Today', iconColor: tk.ok, count: countFor('today')),
            item('upcoming', Icons.date_range_outlined, 'Upcoming', iconColor: const Color(0xFFA78BFA)),
            item('all', Icons.view_list_outlined, 'All tasks', iconColor: const Color(0xFF38BDF8), count: countFor('all')),
            item('completed', Icons.task_alt, 'Completed', iconColor: tk.sec),
            if (favs.isNotEmpty) ...[header('Favourites', true, () {}), ...favs],
            header('My projects', projectsOpen, () => setState(() => projectsOpen = !projectsOpen), onAdd: () => editProject(context, null), addTip: 'New project'),
            ...rows,
            if (archived.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Btn.ghost(showArchived ? 'Hide archived (${archived.length})' : 'Archived (${archived.length})',
                    dense: true, icon: Icons.archive_outlined, onTap: () => setState(() => showArchived = !showArchived)),
              ),
              if (showArchived)
                for (final pr in archived)
                  Builder(builder: (bctx) => item('project:${pr.id}', Icons.archive_outlined, pr.name, iconColor: recColor(pr.color), onMenu: () => projectMenu(bctx, pr))),
            ],
            header('Labels', labelsOpen, () => setState(() => labelsOpen = !labelsOpen), onAdd: () => editLabel(context, null), addTip: 'New label'),
            if (labelsOpen)
              for (final l in (st.labels.toList()..sort((a, b) => a.order.compareTo(b.order))))
                Builder(builder: (bctx) => item('label:${l.name}', Icons.label_outline, l.name, iconColor: recColor(l.color), count: countFor('label:${l.name}'), onMenu: () => labelMenu(bctx, l))),
            header('Filters', filtersOpen, () => setState(() => filtersOpen = !filtersOpen), onAdd: () => editFilter(context, null), addTip: 'New filter'),
            if (filtersOpen)
              for (final f in (st.filters.toList()..sort((a, b) => a.order.compareTo(b.order))))
                Builder(builder: (bctx) => item('filter:${f.id}', Icons.filter_alt_outlined, f.name, iconColor: recColor(f.color), onMenu: () => filterMenu(bctx, f))),
          ]),
        ),
      ]),
    );
  }

  String? _ctxProject() {
    final l = Nav.I.list;
    if (l.startsWith('project:')) return l.substring(8);
    return null;
  }

  Future<void> projectMenu(BuildContext anchor, Project pr) async {
    final r = await menuAt(anchor, [
      ('Edit project', Icons.edit_outlined, 'edit'),
      ('Add section', Icons.segment, 'section'),
      ('Add sub-project', Icons.subdirectory_arrow_right, 'sub'),
      if (pr.parent != null) ('Make it its own project', Icons.north_west, 'out'),
      (pr.favorite ? 'Remove from favourites' : 'Add to favourites', pr.favorite ? Icons.star : Icons.star_border, 'fav'),
      ('Move up', Icons.arrow_upward, 'up'),
      ('Move down', Icons.arrow_downward, 'down'),
      ('-', null, '-'),
      ('Export as CSV (Todoist template)', Icons.download_outlined, 'csv'),
      ('Import a Todoist CSV into it', Icons.upload_outlined, 'import'),
      ('-', null, '-'),
      (pr.archived ? 'Unarchive' : 'Archive', Icons.archive_outlined, 'archive'),
      ('Delete project', Icons.delete_outline, 'delete'),
    ], width: 270);
    if (!mounted || r == null) return;
    switch (r) {
      case 'edit':
        await editProject(context, pr);
      case 'section':
        final name = await ask(context, 'New section in ${pr.name}', confirmLabel: 'Add section');
        if (name != null && name.isNotEmpty) st.create(T.section, {'name': name, 'project': pr.id, 'order': st.nextOrder(st.sectionsOf(pr.id))});
      case 'sub':
        await editProject(context, null, parent: pr.id);
      case 'out':
        projectOut(pr);
      case 'fav':
        st.update(pr, {'favorite': !pr.favorite});
      case 'up':
      case 'down':
        final sibs = st.childProjects(pr.parent, archived: pr.archived);
        final i = sibs.indexOf(pr);
        final j = r == 'up' ? i - 1 : i + 1;
        if (j < 0 || j >= sibs.length) return;
        st.batch(() {
          final a = sibs[i].order, b = sibs[j].order;
          st.update(sibs[i], {'order': b == a ? b + (r == 'up' ? -0.5 : 0.5) : b}, kind: 'move');
          st.update(sibs[j], {'order': a});
        });
      case 'csv':
        await exportProjectCsv(pr);
      case 'import':
        final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['csv']);
        final path = f?.path;
        if (path == null) return;
        final n = importTodoistCsv(st, File(path).readAsStringSync(), projectId: pr.id);
        toast('Added $n tasks to ${pr.name}');
      case 'archive':
        st.update(pr, {'archived': !pr.archived}, kind: pr.archived ? 'unarchive' : 'archive');
        toastAction(pr.archived ? '"${pr.name}" unarchived' : '"${pr.name}" archived', 'Undo', () => st.undo());
      case 'delete':
        await deleteWithConfirm(context, pr);
        if (Nav.I.list == 'project:${pr.id}') Nav.I.openList('today');
    }
  }

  Future<void> labelMenu(BuildContext anchor, Label l) async {
    final r = await menuAt(anchor, [
      ('Edit label', Icons.edit_outlined, 'edit'),
      (l.favorite ? 'Remove from favourites' : 'Add to favourites', l.favorite ? Icons.star : Icons.star_border, 'fav'),
      ('Delete label', Icons.delete_outline, 'delete'),
    ]);
    if (!mounted) return;
    if (r == 'edit') await editLabel(context, l);
    if (r == 'fav') st.update(l, {'favorite': !l.favorite});
    if (r == 'delete') await deleteWithConfirm(context, l);
  }

  Future<void> filterMenu(BuildContext anchor, Filter f) async {
    final r = await menuAt(anchor, [
      ('Edit filter', Icons.edit_outlined, 'edit'),
      (f.favorite ? 'Remove from favourites' : 'Add to favourites', f.favorite ? Icons.star : Icons.star_border, 'fav'),
      ('Delete filter', Icons.delete_outline, 'delete'),
    ]);
    if (!mounted) return;
    if (r == 'edit') await editFilter(context, f);
    if (r == 'fav') st.update(f, {'favorite': !f.favorite});
    if (r == 'delete') await deleteWithConfirm(context, f);
  }
}

Future<void> exportProjectCsv(Project pr) async {
  final dir = Directory(AppPaths.I.exports)..createSync(recursive: true);
  final path = uniquePath(p.join(dir.path, '${safeFileName(pr.name)}.csv'));
  File(path).writeAsStringSync(projectTemplateCsv(st, pr.id));
  toastAction('Saved ${p.basename(path)} in ${dir.path}', 'Open folder', () => openPath(dir.path));
}

// ---------------- editors for projects, labels, filters ----------------

Future<void> editProject(BuildContext context, Project? pr, {String? parent}) async {
  final name = TextEditingController(text: pr?.name ?? '');
  final notes = TextEditingController(text: pr?.notes ?? '');
  var color = pr?.color ?? '#808080';
  var view = pr?.view ?? 'list';
  var fav = pr?.favorite ?? false;
  String? par = pr?.parent ?? parent;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        title: pr == null ? 'New project' : 'Edit project',
        width: 480,
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          FormRow('Name', Field(controller: name, autofocus: true)),
          FormRow('Colour', Builder(
            builder: (b) => Btn(colorNames[color] ?? color, icon: Icons.circle, dense: true, onTap: () async {
              final r = await pickColorName(b, color);
              if (r != null) set(() => color = r);
            }),
          )),
          FormRow('Inside', Drop<String?>(
            value: par,
            items: [
              (null, 'Nothing (top level)'),
              for (final x in st.projects.where((x) => !x.inbox && x.id != pr?.id && !x.archived)) (x.id, x.name),
            ],
            onChanged: (v) => set(() => par = v),
          )),
          FormRow('Layout', Seg<String>(value: view, items: const [('list', 'List'), ('board', 'Board'), ('grid', 'Grid'), ('calendar', 'Calendar')], onChanged: (v) => set(() => view = v))),
          FormRow('Favourite', Switch(value: fav, onChanged: (v) => set(() => fav = v))),
          FormRow('Description', Field(controller: notes)),
        ]),
        actions: [
          Btn('Cancel', onTap: () => Navigator.pop(c)),
          Btn.primary(pr == null ? 'Add project' : 'Save', onTap: () {
            final n = name.text.trim();
            if (n.isEmpty) return;
            final f = {'name': n, 'color': color, 'view': view, 'favorite': fav, 'parent': par, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim()};
            if (pr == null) {
              final id = st.create(T.project, {...f, 'order': st.nextOrder(st.childProjects(par))});
              Navigator.pop(c);
              Nav.I.openList('project:$id');
            } else {
              st.update(pr, f);
              if (view != pr.view) Settings.I.view('project:${pr.id}').layout = view;
              Navigator.pop(c);
            }
          }),
        ],
      ),
    ),
  );
}

Future<void> editLabel(BuildContext context, Label? l) async {
  final name = TextEditingController(text: l?.name ?? '');
  var color = l?.color ?? '#808080';
  var fav = l?.favorite ?? false;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        title: l == null ? 'New label' : 'Edit label',
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          FormRow('Name', Field(controller: name, autofocus: true)),
          FormRow('Colour', Builder(
            builder: (b) => Btn(colorNames[color] ?? color, icon: Icons.circle, dense: true, onTap: () async {
              final r = await pickColorName(b, color);
              if (r != null) set(() => color = r);
            }),
          )),
          FormRow('Favourite', Switch(value: fav, onChanged: (v) => set(() => fav = v))),
        ]),
        actions: [
          Btn('Cancel', onTap: () => Navigator.pop(c)),
          Btn.primary(l == null ? 'Add label' : 'Save', onTap: () {
            final n = name.text.trim().replaceAll(' ', '_');
            if (n.isEmpty) return;
            if (l == null) {
              if (st.labelNamed(n) == null) st.create(T.label, {'name': n, 'color': color, 'favorite': fav, 'order': st.nextOrder(st.labels)});
            } else {
              st.batch(() {
                if (n != l.name) st.renameLabel(l, n);
                st.update(l, {'color': color, 'favorite': fav});
              });
            }
            Navigator.pop(c);
          }),
        ],
      ),
    ),
  );
}

Future<void> editFilter(BuildContext context, Filter? f) async {
  final name = TextEditingController(text: f?.name ?? '');
  final query = TextEditingController(text: f?.query ?? '');
  var color = f?.color ?? '#808080';
  var fav = f?.favorite ?? false;
  String check() {
    try {
      final q = FilterQuery.parse(query.text);
      final n = q.run(st).fold<int>(0, (s, e) => s + e.$2.length);
      return 'OK · $n tasks match';
    } on FormatException catch (e) {
      return e.message;
    }
  }

  var status = query.text.isEmpty ? '' : check();
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        title: f == null ? 'New filter' : 'Edit filter',
        width: 560,
        body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          FormRow('Name', Field(controller: name, autofocus: true)),
          FormRow('Query', Field(controller: query, mono: true, hint: '(today | overdue) & #Work', onChanged: (_) => set(() => status = check()))),
          Padding(
            padding: const EdgeInsets.only(left: 110, bottom: 6),
            child: Text(status, style: ts(size: 12, c: status.startsWith('OK') ? tk.ok : tk.warn)),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 110, bottom: 6),
            child: Text(
              'today · tomorrow · overdue · no date · 7 days · p1 · #Project · ##Project (with sub-projects) · /Section · @label · '
              'no labels · recurring · subtask · due before: jan 5 · created after: -7 days · search: words · & | ! ( ) · a comma makes separate lists',
              style: ts(size: 12, c: tk.faint),
            ),
          ),
          FormRow('Colour', Builder(
            builder: (b) => Btn(colorNames[color] ?? color, icon: Icons.circle, dense: true, onTap: () async {
              final r = await pickColorName(b, color);
              if (r != null) set(() => color = r);
            }),
          )),
          FormRow('Favourite', Switch(value: fav, onChanged: (v) => set(() => fav = v))),
        ]),
        actions: [
          Btn('Cancel', onTap: () => Navigator.pop(c)),
          Btn.primary(f == null ? 'Add filter' : 'Save', onTap: () {
            final n = name.text.trim();
            if (n.isEmpty || !status.startsWith('OK')) return;
            final fields = {'name': n, 'query': query.text.trim(), 'color': color, 'favorite': fav};
            if (f == null) {
              final id = st.create(T.filter, {...fields, 'order': st.nextOrder(st.filters)});
              Navigator.pop(c);
              Nav.I.openList('filter:$id');
            } else {
              st.update(f, fields);
              Navigator.pop(c);
            }
          }),
        ],
      ),
    ),
  );
}

// ---------------- the list ----------------

class ListArea extends StatefulWidget {
  const ListArea({super.key, required this.listKey});
  final String listKey;
  @override
  State<ListArea> createState() => _ListAreaState();
}

class _ListAreaState extends State<ListArea> {
  /// The group with its add-task box open.
  String? adding;
  final Set<String> closedGroups = {};
  double gridSize = 300;

  String get key => widget.listKey;
  bool get isUpcoming => key == 'upcoming';

  ViewPrefs get prefs {
    final pr = key.startsWith('project:') ? st.project(key.substring(8)) : null;
    final def = pr?.view ?? (key == 'inbox' ? st.inbox.view : 'list');
    return cfg.view(key, defaultLayout: def);
  }

  @override
  Widget build(BuildContext context) {
    if (isUpcoming) return const UpcomingView();
    final v = prefs;
    final info = buildList(key, v);
    final visible = <String>[];
    final total = info.groups.fold<int>(0, (s, g) => s + g.tasks.length);
    final overdue = info.groups.where((g) => g.overdue).fold<int>(0, (s, g) => s + g.tasks.length);
    final pr = info.project;
    Widget content;
    if (info.error != null) {
      content = EmptyState(icon: Icons.error_outline, text: info.error!);
    } else if (v.layout == 'calendar' && key != 'completed') {
      content = MonthGrid(filter: (t) => info.groups.any((g) => g.tasks.contains(t)) || (pr != null && t.project == pr.id), project: pr?.id);
    } else if (v.layout == 'board' && key != 'completed') {
      content = _board(info, v, visible);
    } else if (v.layout == 'grid' && key != 'completed') {
      content = _grid(info, v, visible);
    } else {
      content = _list(info, v, visible);
    }
    Nav.I.visibleTasks = visible;
    return Container(
      color: tk.ground,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(
          listTitle(key),
          _desc(total, overdue, pr),
          maxWidth: v.layout == 'list' || key == 'completed' || key.startsWith('search:') ? cfg.listWidth : null,
          leading: pr != null && !pr.inbox ? Dot(recColor(pr.color), size: 11) : null,
          trailing: [
            if (key != 'completed' && !key.startsWith('search:'))
              Seg<String>(value: v.layout, items: const [('list', 'List'), ('board', 'Board'), ('grid', 'Grid'), ('calendar', 'Calendar')], onChanged: (x) {
                v.layout = x;
                cfg.save();
              }),
            const SizedBox(width: 8),
            Builder(builder: (b) => Btn('View', icon: Icons.tune, onTap: () => _viewMenu(b, v))),
            if (pr != null) ...[
              const SizedBox(width: 8),
              Builder(builder: (b) => IconBtn(Icons.more_horiz, tooltip: 'Project', onTap: () => _projectMore(b, pr))),
            ],
            const SizedBox(width: 8),
            Btn.primary('Add task', icon: Icons.add, onTap: () => showQuickAdd(context, project: pr?.id, day: info.defaultDay)),
          ],
        ),
        if (Nav.I.ticked.isNotEmpty) BulkBar(ids: Nav.I.ticked.toList()),
        if (pr != null && pr.notes.isNotEmpty)
          Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 8), child: Text.rich(markdownSpan(pr.notes, ts(c: tk.sec)))),
        Expanded(child: content),
      ]),
    );
  }

  String _desc(int total, int overdue, Project? pr) {
    if (key == 'completed') return 'Everything ticked off, newest first';
    if (key.startsWith('search:')) return '$total found in titles, descriptions and comments';
    if (key.startsWith('filter:')) {
      final f = st.get(T.filter, key.substring(7)) as Filter?;
      return '${f?.query ?? ''} · $total tasks';
    }
    return '$total task${total == 1 ? '' : 's'}${overdue > 0 ? ' · $overdue overdue' : ''}';
  }

  Future<void> _viewMenu(BuildContext anchor, ViewPrefs v) async {
    await popupAt<void>(anchor, (c) => StatefulBuilder(
          builder: (c, set) {
            void save(VoidCallback f) {
              set(f);
              cfg.save();
            }

            return Padding(
              padding: const EdgeInsets.all(12),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                FormRow('Group by', Drop<String>(
                  value: v.group,
                  items: const [('default', 'Default'), ('none', 'Nothing'), ('project', 'Project'), ('priority', 'Priority'), ('date', 'Date'), ('label', 'Label')],
                  onChanged: (x) => save(() => v.group = x),
                ), labelWidth: 90),
                FormRow('Sort by', Drop<String>(
                  value: v.sort,
                  items: const [('manual', 'Manual'), ('date', 'Date'), ('priority', 'Priority'), ('name', 'Name'), ('added', 'Date added')],
                  onChanged: (x) => save(() => v.sort = x),
                ), labelWidth: 90),
                FormRow('Direction', Seg<bool>(value: v.desc, items: const [(false, 'Ascending'), (true, 'Descending')], onChanged: (x) => save(() => v.desc = x)), labelWidth: 90),
                FormRow('Completed', Switch(value: v.showDone, onChanged: (x) => save(() => v.showDone = x)), labelWidth: 90),
                if (v.layout == 'list')
                  FormRow('List width', Row(children: [
                    Expanded(child: Slider(value: cfg.listWidth.clamp(600, 2400), min: 600, max: 2400, divisions: 36, onChanged: (x) {
                      cfg.listWidth = x;
                      set(() {});
                      setState(() {});
                    }, onChangeEnd: (_) => cfg.save())),
                    SizedBox(width: 56, child: Text(cfg.listWidth >= 2400 ? 'Full' : '${cfg.listWidth.round()}', style: ts(tab: true))),
                  ]), labelWidth: 90),
                if (v.layout == 'grid')
                  FormRow('Card size', Slider(value: gridSize, min: 220, max: 520, onChanged: (x) {
                    set(() {});
                    setState(() => gridSize = x);
                  }), labelWidth: 90),
              ]),
            );
          },
        ), width: 330);
    setState(() {});
  }

  Future<void> _projectMore(BuildContext anchor, Project pr) async {
    final r = await menuAt(anchor, [
      ('Edit project', Icons.edit_outlined, 'edit'),
      ('Add section', Icons.segment, 'section'),
      ('Comments on the project', Icons.chat_bubble_outline, 'comments'),
      if (pr.parent != null) ('Make it its own project', Icons.north_west, 'out'),
      ('Export as CSV (Todoist template)', Icons.download_outlined, 'csv'),
      if (!pr.inbox) (pr.archived ? 'Unarchive' : 'Archive', Icons.archive_outlined, 'archive'),
      if (!pr.inbox) ('Delete project', Icons.delete_outline, 'delete'),
    ], width: 270);
    if (!mounted) return;
    switch (r) {
      case 'edit':
        await editProject(context, pr);
      case 'section':
        final name = await ask(context, 'New section', confirmLabel: 'Add section');
        if (name != null && name.isNotEmpty) st.create(T.section, {'name': name, 'project': pr.id, 'order': st.nextOrder(st.sectionsOf(pr.id))});
      case 'comments':
        await showProjectComments(context, pr);
      case 'out':
        projectOut(pr);
      case 'csv':
        await exportProjectCsv(pr);
      case 'archive':
        st.update(pr, {'archived': !pr.archived}, kind: pr.archived ? 'unarchive' : 'archive');
      case 'delete':
        await deleteWithConfirm(context, pr);
        Nav.I.openList('today');
    }
  }

  // ---- list layout ----

  Widget _list(ListInfo info, ViewPrefs v, List<String> visible) {
    final items = <Widget>[];
    for (final g in info.groups) {
      final closed = closedGroups.contains(g.key) || (st.section(g.section)?.collapsed ?? false);
      final hasHeader = g.title.isNotEmpty;
      if (hasHeader) items.add(_groupHeader(g, closed, info));
      if (closed && hasHeader) continue;
      void addRow(Task t, int depth) {
        visible.add(t.id);
        items.add(TaskRow(task: t, depth: depth, group: g, showProject: info.project == null, nestedView: info.nested));
        if (info.nested && !t.collapsed) {
          for (final c in st.childrenOf(t.id, withDone: v.showDone)) {
            addRow(c, depth + 1);
          }
        }
      }

      for (final t in g.tasks) {
        addRow(t, 0);
      }
      if (g.canAdd && key != 'completed') {
        items.add(adding == g.key
            ? Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 0, 10),
                child: TaskEditor(
                  project: g.project ?? info.project?.id ?? (key.startsWith('project:') ? key.substring(8) : null),
                  section: g.section,
                  day: g.day,
                  priority: g.priority,
                  label: g.label ?? (key.startsWith('label:') ? key.substring(6) : null),
                  onClose: () => setState(() => adding = null),
                ),
              )
            : _AddRow(onTap: () => setState(() => adding = g.key)));
      }
      if (g.tasks.isEmpty && !g.canAdd && info.groups.length == 1) {
        items.add(Padding(padding: const EdgeInsets.all(40), child: EmptyState(icon: Icons.inbox_outlined, text: 'Nothing here.')));
      }
    }
    if (info.project != null && v.group == 'default') {
      items.add(Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Btn.ghost('Add section', icon: Icons.segment, dense: true, onTap: () async {
            final name = await ask(context, 'New section', confirmLabel: 'Add section');
            if (name != null && name.isNotEmpty) st.create(T.section, {'name': name, 'project': info.project!.id, 'order': st.nextOrder(st.sectionsOf(info.project!.id))});
          }),
        ),
      ));
    }
    if (key == 'today' && info.groups.every((g) => g.tasks.isEmpty)) {
      items.insert(0, Padding(padding: const EdgeInsets.all(30), child: EmptyState(icon: Icons.wb_sunny_outlined, text: 'Nothing due today.')));
    }
    // The list sits in the middle with margins either side (View → List width).
    return LayoutBuilder(builder: (context, box) {
      final pad = math.max(16.0, (box.maxWidth - cfg.listWidth) / 2);
      return ListView(padding: EdgeInsets.fromLTRB(pad, 0, pad, 80), children: items);
    });
  }

  Widget _groupHeader(Group g, bool closed, ListInfo info) {
    final sec = st.section(g.section);
    return DragTarget<List<String>>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (d) => dropInto(d.data, g, null),
      builder: (context, cand, _) => GestureDetector(
        // Right-click a section's heading for its menu.
        onSecondaryTapUp: sec == null ? null : (_) => _sectionMenu(context, sec),
        child: Container(
        margin: const EdgeInsets.fromLTRB(0, 20, 0, 2),
        padding: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cand.isNotEmpty ? lk.acc : tk.line)),
        ),
        child: Row(children: [
          GestureDetector(
            onTap: () => setState(() => closed ? closedGroups.remove(g.key) : closedGroups.add(g.key)),
            child: Icon(closed ? Icons.chevron_right : Icons.expand_more, size: 16 * sc, color: tk.faint),
          ),
          const SizedBox(width: 4),
          if (g.color != null) ...[Dot(g.color!), const SizedBox(width: 6)],
          Text(g.title, style: ts(w: FontWeight.w700, c: g.overdue ? tk.danger : tk.text)),
          if (g.sub != null) ...[const SizedBox(width: 6), Text('· ${g.sub}', style: ts(c: tk.faint))],
          const SizedBox(width: 8),
          Text('${g.tasks.length}', style: ts(c: tk.faint, size: 12, tab: true)),
          const Spacer(),
          if (g.overdue && g.tasks.isNotEmpty)
            Builder(
              builder: (b) => Btn.ghost('Reschedule', dense: true, icon: Icons.event_repeat, onTap: () async {
                final r = await pickDue(b, null, allowRepeat: false);
                if (r?.due == null) return;
                st.batch(() {
                  for (final t in g.tasks) {
                    final old = t.due;
                    st.update(t, {'due': Due(date: r!.due!.date, time: r.due!.time ?? old?.time, rule: old?.rule, text: old?.text).toJson()});
                  }
                });
                toastAction('${g.tasks.length} tasks moved to ${dayLabel(r!.due!.date)}', 'Undo', () => st.undo());
              }),
            ),
          if (sec != null)
            Builder(builder: (b) => IconBtn(Icons.more_horiz, size: 15, box: 24, onTap: () => _sectionMenu(b, sec))),
        ]),
      ),
      ),
    );
  }

  Future<void> _sectionMenu(BuildContext anchor, Section s) async {
    final r = await menuAt(anchor, [
      ('Make it its own project', Icons.north_west, 'out'),
      ('-', null, '-'),
      ('Rename section', Icons.edit_outlined, 'rename'),
      ('Move up', Icons.arrow_upward, 'up'),
      ('Move down', Icons.arrow_downward, 'down'),
      ('Move to another project', Icons.drive_file_move_outline, 'move'),
      ('Archive section', Icons.archive_outlined, 'archive'),
      ('Delete section', Icons.delete_outline, 'delete'),
    ]);
    if (!mounted) return;
    switch (r) {
      case 'out':
        final id = sectionToProject(s);
        Nav.I.openList('project:$id');
      case 'rename':
        final n = await ask(context, 'Rename section', initial: s.name, confirmLabel: 'Save');
        if (n != null && n.isNotEmpty) st.update(s, {'name': n});
      case 'up':
      case 'down':
        final sibs = st.sectionsOf(s.project);
        final i = sibs.indexOf(s), j = r == 'up' ? i - 1 : i + 1;
        if (j < 0 || j >= sibs.length) return;
        st.batch(() {
          final a = sibs[i].order, b = sibs[j].order;
          st.update(sibs[i], {'order': a == b ? b + (r == 'up' ? -0.5 : 0.5) : b}, kind: 'move');
          st.update(sibs[j], {'order': a});
        });
      case 'move':
        final to = await ask(context, 'Move "${s.name}" to which project?', body: 'Type the project\'s name.', confirmLabel: 'Move');
        if (to == null) return;
        final target = st.projects.where((x) => x.name.toLowerCase() == to.toLowerCase()).firstOrNull;
        if (target == null) return toast('No project called "$to".', ToastKind.error);
        st.batch(() {
          st.update(s, {'project': target.id, 'order': st.nextOrder(st.sectionsOf(target.id))}, kind: 'move');
          for (final t in st.tasks.where((t) => t.section == s.id).toList()) {
            st.update(t, {'project': target.id}, kind: 'move');
          }
        });
      case 'archive':
        st.update(s, {'archived': true}, kind: 'archive');
      case 'delete':
        await deleteWithConfirm(context, s);
    }
  }

  // ---- board layout: one column per group; columns wrap instead of scrolling sideways ----

  Widget _board(ListInfo info, ViewPrefs v, List<String> visible) {
    final groups = info.groups.where((g) => g.title.isNotEmpty || g.tasks.isNotEmpty || info.groups.length == 1).toList();
    return LayoutBuilder(builder: (context, box) {
      // As many columns side by side as fit at 300 px or more; with few columns
      // each gets wider (up to 560 px), and the board sits in the middle.
      const gap = 12.0;
      final avail = box.maxWidth - 32;
      final fit = ((avail + gap) / (300 * sc + gap)).floor().clamp(1, 12);
      final perRow = groups.isEmpty ? 1 : (groups.length < fit ? groups.length : fit);
      final w = ((avail - (perRow - 1) * gap) / perRow).clamp(260.0, 560.0 * sc);
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 60),
        child: Wrap(spacing: gap, runSpacing: 16, alignment: WrapAlignment.center, children: [
          for (final g in groups)
            SizedBox(
              width: w,
              child: DragTarget<List<String>>(
                onAcceptWithDetails: (d) => dropInto(d.data, g, null),
                builder: (context, cand, _) => Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: cand.isNotEmpty ? lk.tint(tk.panel, 0.08) : tk.panel,
                    borderRadius: BorderRadius.circular(lk.rPanel),
                    border: Border.all(color: cand.isNotEmpty ? lk.acc : tk.line),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      if (g.color != null) ...[Dot(g.color!), const SizedBox(width: 6)],
                      Expanded(child: Text(g.title.isEmpty ? (info.project == null ? 'Tasks' : '(No section)') : g.title, style: ts(w: FontWeight.w700, c: g.overdue ? tk.danger : tk.text), overflow: TextOverflow.ellipsis)),
                      Text('${g.tasks.length}', style: ts(c: tk.faint, size: 12, tab: true)),
                    ]),
                    const SizedBox(height: 10),
                    for (final t in g.tasks) ...[
                      Builder(builder: (_) {
                        visible.add(t.id);
                        return TaskCard(task: t, group: g, showProject: info.project == null);
                      }),
                      const SizedBox(height: 8),
                    ],
                    if (g.canAdd)
                      adding == g.key
                          ? TaskEditor(project: g.project ?? info.project?.id, section: g.section, day: g.day, priority: g.priority, label: g.label, onClose: () => setState(() => adding = null))
                          : _AddRow(onTap: () => setState(() => adding = g.key)),
                  ]),
                ),
              ),
            ),
        ]),
      );
    });
  }

  // ---- grid layout: cards ----

  Widget _grid(ListInfo info, ViewPrefs v, List<String> visible) {
    // An empty "no section" heading is left out when there are sections.
    final groups = info.groups.where((g) => g.title.isNotEmpty || g.tasks.isNotEmpty || info.groups.length == 1).toList();
    return LayoutBuilder(builder: (context, box) {
      // Cards fill each row: as many as fit at the chosen size, then stretched to the full width.
      const gap = 12.0;
      final avail = box.maxWidth - 32;
      final cols = ((avail + gap) / (gridSize * sc + gap)).floor().clamp(1, 20);
      final w = (avail - (cols - 1) * gap) / cols;
      return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 60), children: [
        for (final g in groups) ...[
          if (g.title.isNotEmpty || groups.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 10),
              child: Row(children: [
                if (g.color != null) ...[Dot(g.color!), const SizedBox(width: 6)],
                Text(g.title.isEmpty ? '(No section)' : g.title, style: ts(w: FontWeight.w700, c: g.overdue ? tk.danger : tk.text)),
                const SizedBox(width: 8),
                Text('${g.tasks.length}', style: ts(c: tk.faint, size: 12)),
              ]),
            ),
          Wrap(spacing: gap, runSpacing: gap, children: [
            for (final t in g.tasks)
              SizedBox(
                width: w,
                child: Builder(builder: (_) {
                  visible.add(t.id);
                  return TaskCard(task: t, group: g, showProject: info.project == null, big: true);
                }),
              ),
            if (g.canAdd)
              SizedBox(
                width: adding == g.key ? avail : w,
                child: adding == g.key
                    ? TaskEditor(project: g.project ?? info.project?.id, section: g.section, day: g.day, priority: g.priority, label: g.label, onClose: () => setState(() => adding = null))
                    : _AddRow(onTap: () => setState(() => adding = g.key)),
              ),
          ]),
        ],
      ]);
    });
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Hoverable(
        builder: (h) => GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              height: lk.hRow + 12,
              padding: const EdgeInsets.only(left: 4),
              child: Row(children: [
                // Lined up with the tick circles above.
                SizedBox(width: 22 * sc + 4),
                SizedBox(width: 18 * sc, child: Icon(Icons.add, size: 18 * sc, color: h ? lk.acc : tk.faint)),
                const SizedBox(width: 12),
                Text('Add task', style: ts(c: h ? lk.acc : tk.faint)),
              ]),
            ),
          ),
        ),
      );
}

/// Drops dragged tasks into a group, before [before] (or at the end).
void dropInto(List<String> ids, Group g, Task? before) {
  st.batch(() {
    for (final id in ids) {
      final t = st.task(id);
      if (t == null || t.id == before?.id) continue;
      final project = g.project ?? before?.project ?? t.project;
      final section = g.project != null || g.section != null ? g.section : (before?.section ?? t.section);
      final parent = before?.parent;
      double order;
      if (before != null) {
        final sibs = st.tasks.where((x) => x.project == project && x.section == section && x.parent == parent && x.id != t.id).toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        final i = sibs.indexWhere((x) => x.id == before.id);
        final prev = i > 0 ? sibs[i - 1].order : before.order - 1;
        order = (prev + before.order) / 2;
      } else {
        order = st.nextOrder(st.tasks.where((x) => x.project == project && x.section == section && x.parent == null));
      }
      final changes = <String, Object?>{};
      if (project != t.project || section != t.section || parent != t.parent) {
        st.moveTask(t, project: project, section: section, parent: parent, order: order);
      } else {
        changes['order'] = order;
      }
      if (g.day != null && t.due?.date != g.day) {
        changes['due'] = Due(date: g.day!, time: t.due?.time, rule: t.due?.rule, text: t.due?.text).toJson();
      }
      if (g.priority != null && t.priority != g.priority) changes['priority'] = g.priority;
      if (g.label != null && !t.labels.contains(g.label)) changes['labels'] = [...t.labels, g.label];
      if (changes.isNotEmpty) st.update(st.task(t.id)!, changes, kind: changes.keys.every((k) => k == 'order') ? 'move' : 'update');
    }
  });
}

// ---------------- one task ----------------

class TaskRow extends StatelessWidget {
  const TaskRow({super.key, required this.task, this.depth = 0, this.group, this.showProject = true, this.nestedView = false});
  final Task task;
  final int depth;
  final Group? group;
  final bool showProject;
  final bool nestedView;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final nav = Nav.I;
    final selected = nav.task == t.id;
    final ticked = nav.ticked.contains(t.id);
    final kids = st.childrenOf(t.id);
    final row = Hoverable(
      builder: (h) => GestureDetector(
        // Middle-click: open it in its own window.
        onTertiaryTapUp: (_) => openTaskWindow(context, t.id),
        onTap: () {
          if (ctrlDown) return nav.tick(t.id);
          if (shiftDown) return nav.tick(t.id, range: true);
          tapTask(context, t.id);
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            margin: EdgeInsets.only(left: depth * 28.0 * sc),
            padding: const EdgeInsets.fromLTRB(4, 9, 8, 9),
            decoration: BoxDecoration(
              color: ticked ? lk.tint(tk.ground, 0.17) : (selected ? lk.tint(tk.ground, 0.12) : (h ? tk.panel : null)),
              borderRadius: BorderRadius.circular(lk.rControl),
              border: selected ? Border.all(color: lk.outline, width: lk.outlineWidth) : Border(bottom: BorderSide(color: tk.line.withValues(alpha: 0.6))),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 18 * sc,
                height: 18 * sc,
                child: nestedView && kids.isNotEmpty
                    ? GestureDetector(
                        onTap: () => st.update(t, {'collapsed': !t.collapsed}),
                        child: Icon(t.collapsed ? Icons.chevron_right : Icons.expand_more, size: 18 * sc, color: tk.faint),
                      )
                    : (h ? Icon(Icons.drag_indicator, size: 15 * sc, color: tk.faint) : null),
              ),
              const SizedBox(width: 4),
              TickCircle(done: t.done, priority: t.priority, size: 18, onTap: () => toggleDone(t), recurring: t.due?.recurring ?? false),
              const SizedBox(width: 12),
              // The title's first line sits level with the tick circle.
              Expanded(child: Padding(padding: EdgeInsets.only(top: sc), child: TaskSummary(task: t, showProject: showProject, kids: kids, showParent: !nestedView))),
              if (h) ...[
                const SizedBox(width: 6),
                Builder(
                  builder: (b) => IconBtn(Icons.calendar_today_outlined, size: 16, box: 26, tooltip: 'Date', onTap: () async {
                    final r = await pickDue(b, t.due);
                    if (r != null) st.update(t, {'due': r.due?.toJson()});
                  }),
                ),
                Builder(builder: (b) => IconBtn(Icons.more_horiz, size: 16, box: 26, tooltip: 'More', onTap: () => taskMenu(b, t))),
              ],
            ]),
          ),
        ),
      ),
    );
    final ids = nav.ticked.contains(t.id) ? nav.ticked.toList() : [t.id];
    return DragTarget<List<String>>(
      onWillAcceptWithDetails: (d) => !d.data.contains(t.id),
      onAcceptWithDetails: (d) => dropInto(d.data, group ?? Group('x', ''), t),
      builder: (context, cand, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (cand.isNotEmpty) Container(height: 2, margin: EdgeInsets.only(left: depth * 28.0 * sc), color: lk.acc),
        Draggable<List<String>>(
          data: ids,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: tk.raised2, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: lk.acc)),
              child: Text(ids.length > 1 ? '${ids.length} tasks' : t.title, style: ts(w: FontWeight.w600)),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: row),
          child: GestureDetector(onSecondaryTapUp: (_) => taskMenu(context, t), child: row),
        ),
      ]),
    );
  }
}

/// The title and the small line under it (date, labels, project…).
/// [compact] (cards): the project goes on the small line, so the title keeps the width.
class TaskSummary extends StatelessWidget {
  const TaskSummary({super.key, required this.task, this.showProject = true, this.kids, this.maxLines = 3, this.showParent = true, this.compact = false});
  final Task task;
  final bool showProject;
  final bool showParent;
  final bool compact;
  final List<Task>? kids;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final d = t.due;
    final ks = kids ?? st.childrenOf(t.id);
    final comments = st.commentsOf(task: t.id).length;
    final rems = st.remindersOf(t.id).length;
    final parent = st.task(t.parent);
    final proj = st.project(t.project);
    final sec = st.section(t.section);
    final place = proj == null ? null : [proj.inbox ? 'Inbox' : proj.name, if (sec != null) sec.name].join(' / ');
    final meta = <Widget>[
      if (d != null) metaItem(d.recurring ? Icons.repeat : Icons.calendar_today, dueText(d), dueColor(d)),
      if (t.deadline != null) metaItem(Icons.flag_circle_outlined, dayLabel(t.deadline!), t.deadline!.isBefore(Day.today()) ? tk.danger : tk.sec),
      if (t.duration != null) metaItem(Icons.timelapse, durationLabel(t.duration!), tk.faint),
      if (ks.isNotEmpty) metaItem(Icons.account_tree_outlined, '${ks.where((k) => k.done).length}/${ks.length}', tk.faint),
      if (comments > 0) metaItem(Icons.chat_bubble_outline, '$comments', tk.faint),
      if (rems > 0) metaItem(Icons.notifications_none, '', tk.faint),
      if (t.location != null) metaItem(Icons.place_outlined, '', tk.faint),
      for (final l in t.labels) metaItem(Icons.label_outline, l, recColor(st.labelNamed(l)?.color ?? '#808080')),
      if (parent != null && showParent) metaItem(Icons.subdirectory_arrow_right, plainMarkdown(parent.title), tk.faint),
      if (compact && showProject && place != null) _place(proj!, place),
    ];
    final title = Text.rich(
      markdownSpan(t.title, ts(c: t.done ? tk.faint : tk.text).copyWith(decoration: t.done ? TextDecoration.lineThrough : null, decorationColor: tk.faint), links: false),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (compact || !showProject || place == null)
        title
      else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: title),
          const SizedBox(width: 12),
          Flexible(flex: 2, child: Align(alignment: Alignment.topRight, child: _place(proj!, place))),
        ]),
      if (t.notes.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(plainMarkdown(t.notes.split('\n').first), style: ts(size: 12, c: tk.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Wrap(spacing: 12, runSpacing: 4, children: meta)),
    ]);
  }

  Widget _place(Project proj, String place) => Row(mainAxisSize: MainAxisSize.min, children: [
        proj.inbox ? Icon(Icons.inbox_outlined, size: 12 * sc, color: tk.faint) : Dot(recColor(proj.color), size: 7 * sc),
        const SizedBox(width: 5),
        Flexible(child: Text(place, style: ts(size: 12, c: tk.faint), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]);
}

/// A small icon and text under a task's title.
Widget metaItem(IconData icon, String text, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 12.5 * sc, color: c),
      if (text.isNotEmpty) ...[const SizedBox(width: 4), Text(text, style: ts(size: 12, c: c))],
    ]);

/// A task as a card (board and grid).
class TaskCard extends StatelessWidget {
  const TaskCard({super.key, required this.task, this.group, this.showProject = true, this.big = false});
  final Task task;
  final Group? group;
  final bool showProject;
  final bool big;
  @override
  Widget build(BuildContext context) {
    final t = task;
    final nav = Nav.I;
    final sel = nav.task == t.id;
    final ticked = nav.ticked.contains(t.id);
    final card = Hoverable(
      builder: (h) => GestureDetector(
        // Middle-click: open it in its own window.
        onTertiaryTapUp: (_) => openTaskWindow(context, t.id),
        onTap: () {
          if (ctrlDown) return nav.tick(t.id);
          if (shiftDown) return nav.tick(t.id, range: true);
          tapTask(context, t.id);
        },
        onSecondaryTapUp: (_) => taskMenu(context, t),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ticked ? lk.tint(tk.raised, 0.17) : (sel ? lk.tint(tk.raised, 0.12) : (h ? tk.raised2 : tk.raised)),
              borderRadius: BorderRadius.circular(lk.rPanel),
              border: Border.all(color: sel ? lk.outline : tk.line, width: sel ? lk.outlineWidth : 1),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TickCircle(done: t.done, priority: t.priority, onTap: () => toggleDone(t), size: 18),
              const SizedBox(width: 10),
              Expanded(child: Padding(padding: EdgeInsets.only(top: sc), child: TaskSummary(task: t, showProject: showProject, maxLines: big ? 4 : 3, compact: true))),
            ]),
          ),
        ),
      ),
    );
    final ids = nav.ticked.contains(t.id) ? nav.ticked.toList() : [t.id];
    return DragTarget<List<String>>(
      onWillAcceptWithDetails: (d) => !d.data.contains(t.id),
      onAcceptWithDetails: (d) => dropInto(d.data, group ?? Group('x', ''), t),
      builder: (context, cand, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (cand.isNotEmpty) Container(height: 2, margin: const EdgeInsets.only(bottom: 4), color: lk.acc),
        Draggable<List<String>>(
          data: ids,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: tk.raised2, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: lk.acc)),
              child: Text(ids.length > 1 ? '${ids.length} tasks' : t.title, style: ts(w: FontWeight.w600)),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: card),
          child: card,
        ),
      ]),
    );
  }
}

/// Right-click or "…" on a task.
Future<void> taskMenu(BuildContext anchor, Task t) async {
  final r = await menuAt(anchor, [
    ('Open', Icons.open_in_new, 'open'),
    (t.done ? 'Reopen' : 'Complete', t.done ? Icons.radio_button_unchecked : Icons.check_circle_outline, 'done'),
    ('-', null, '-'),
    ('Today', Icons.today, 'today'),
    ('Tomorrow', Icons.wb_sunny_outlined, 'tomorrow'),
    ('Next week', Icons.arrow_forward, 'nextweek'),
    ('No date', Icons.block, 'nodate'),
    ('-', null, '-'),
    ('Priority 1', Icons.flag, 'p1'),
    ('Priority 2', Icons.flag, 'p2'),
    ('Priority 3', Icons.flag, 'p3'),
    ('Priority 4', Icons.flag_outlined, 'p4'),
    ('-', null, '-'),
    ('Move to…', Icons.drive_file_move_outline, 'move'),
    ('Labels…', Icons.label_outline, 'labels'),
    ('Duplicate', Icons.copy_outlined, 'dup'),
    ('Add sub-task', Icons.subdirectory_arrow_right, 'sub'),
    ('Copy as text', Icons.content_copy, 'copy'),
    ('-', null, '-'),
    ('Delete', Icons.delete_outline, 'delete'),
  ], width: 220);
  if (!anchor.mounted || r == null) return;
  Due? keep(Day d) => Due(date: d, time: t.due?.time, rule: t.due?.rule, text: t.due?.text);
  switch (r) {
    case 'open':
      Nav.I.openTask(t.id);
    case 'done':
      toggleDone(t);
    case 'today':
      st.update(t, {'due': keep(Day.today())!.toJson()});
    case 'tomorrow':
      st.update(t, {'due': keep(Day.today().add(1))!.toJson()});
    case 'nextweek':
      st.update(t, {'due': keep(parseDue('next week', opts: cfg.dateOpts)!.date!)!.toJson()});
    case 'nodate':
      st.update(t, {'due': null});
    case 'p1':
    case 'p2':
    case 'p3':
    case 'p4':
      st.update(t, {'priority': int.parse(r.substring(1))});
    case 'move':
      final m = await pickProject(anchor, project: t.project, section: t.section);
      if (m != null) st.moveTask(t, project: m.$1, section: m.$2);
    case 'labels':
      final l = await pickLabels(anchor, t.labels);
      if (l != null) {
        st.batch(() {
          for (final x in l) {
            if (st.labelNamed(x) == null) st.create(T.label, {'name': x, 'color': '#808080', 'order': st.nextOrder(st.labels)});
          }
          st.update(t, {'labels': l});
        });
      }
    case 'dup':
      duplicateTask(t);
    case 'sub':
      if (anchor.mounted) await showQuickAdd(anchor, parent: t.id, project: t.project, section: t.section);
    case 'copy':
      await copyText(t.title);
    case 'delete':
      if (anchor.mounted) await deleteWithConfirm(anchor, t);
  }
}

// ---------------- bulk actions ----------------

class BulkBar extends StatelessWidget {
  const BulkBar({super.key, required this.ids});
  final List<String> ids;
  List<Task> get tasks => [for (final id in ids) ?st.task(id)];

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: lk.tint(tk.panel, 0.08), borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: lk.acc.withValues(alpha: 0.3))),
      child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${ids.length} ticked', style: ts(w: FontWeight.w600)),
        const SizedBox(width: 6),
        Btn('Complete', icon: Icons.check, dense: true, onTap: () {
          st.batch(() {
            for (final t in tasks) {
              if (!t.done) st.complete(t);
            }
          });
          toastAction('${ids.length} tasks completed', 'Undo', () => st.undo());
          Nav.I.clearTicks();
        }),
        Builder(
          builder: (b) => Btn('Date', icon: Icons.calendar_today_outlined, dense: true, onTap: () async {
            final r = await pickDue(b, null);
            if (r == null) return;
            st.batch(() {
              for (final t in tasks) {
                st.update(t, {'due': r.due?.toJson()});
              }
            });
          }),
        ),
        Builder(
          builder: (b) => Btn('Move', icon: Icons.drive_file_move_outline, dense: true, onTap: () async {
            final r = await pickProject(b);
            if (r == null) return;
            st.batch(() {
              for (final t in tasks) {
                st.moveTask(t, project: r.$1, section: r.$2);
              }
            });
          }),
        ),
        Builder(
          builder: (b) => Btn('Priority', icon: Icons.flag_outlined, dense: true, onTap: () async {
            final r = await pickPriority(b, 4);
            if (r == null) return;
            st.batch(() {
              for (final t in tasks) {
                st.update(t, {'priority': r});
              }
            });
          }),
        ),
        Builder(
          builder: (b) => Btn('Add labels', icon: Icons.label_outline, dense: true, onTap: () async {
            final r = await pickLabels(b, const []);
            if (r == null) return;
            st.batch(() {
              for (final l in r) {
                if (st.labelNamed(l) == null) st.create(T.label, {'name': l, 'color': '#808080', 'order': st.nextOrder(st.labels)});
              }
              for (final t in tasks) {
                st.update(t, {'labels': {...t.labels, ...r}.toList()});
              }
            });
          }),
        ),
        Btn('Delete', icon: Icons.delete_outline, dense: true, kind: BtnKind.dangerGhost, onTap: () async {
          final ok = await confirm(context, 'Delete ${ids.length} tasks?', 'They stay in the history, where they can be restored, and Ctrl+Z brings them back now.',
              confirmLabel: 'Delete ${ids.length} tasks', danger: true);
          if (!ok) return;
          st.batch(() {
            for (final t in tasks) {
              st.delete(t);
            }
          });
          Nav.I.clearTicks();
          toastAction('${ids.length} tasks deleted', 'Undo', () => st.undo());
        }),
        Btn.ghost('Clear', dense: true, onTap: Nav.I.clearTicks),
      ]),
    );
  }
}

// ---------------- Upcoming ----------------

/// Self-test hooks for Upcoming: move a week as the arrows do, then scroll back up by hand.
class UpcomingViewTest {
  static void move(int weeks) {
    final s = _UpcomingViewState._live;
    s?.goTo(s.week.add(7 * weeks));
  }

  static void scrollTop() {
    final s = _UpcomingViewState._live;
    if (s != null && s.scroll.hasClients) s.scroll.jumpTo(0);
  }
}

class UpcomingView extends StatefulWidget {
  const UpcomingView({super.key});
  @override
  State<UpcomingView> createState() => _UpcomingViewState();
}

class _UpcomingViewState extends State<UpcomingView> {
  /// The week shown in the strip (follows the scrolling).
  Day week = weekStartOf(Day.today(), cfg.weekStart);

  /// The day picked in the strip.
  Day? picked;

  /// Days added past the usual range when moving further ahead.
  int extra = 0;
  String? adding;
  final scroll = ScrollController();
  final viewport = GlobalKey();
  final Map<Day, GlobalKey> dayKeys = {};

  GlobalKey keyFor(Day d) => dayKeys[d] ??= GlobalKey();

  /// For the self-test: move a week ahead or back, as the arrows do.
  static _UpcomingViewState? _live;

  @override
  void initState() {
    super.initState();
    _live = this;
  }

  @override
  void dispose() {
    if (_live == this) _live = null;
    scroll.dispose();
    super.dispose();
  }

  /// Scrolls to a day (the whole list stays: today and earlier weeks are just above).
  void goTo(Day d) {
    final today = Day.today();
    if (d.isBefore(today)) d = today;
    final needed = d.diff(today) + 14 - cfg.upcomingDays;
    setState(() {
      if (needed > extra) extra = needed;
      week = weekStartOf(d, cfg.weekStart);
      picked = d;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (d == today && scroll.hasClients) {
        scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        return;
      }
      final ctx = dayKeys[d]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  /// As the list scrolls, the strip shows the week of the first day in view.
  bool _onScroll(ScrollNotification n) {
    if (n is! ScrollUpdateNotification && n is! ScrollEndNotification) return false;
    final vp = viewport.currentContext?.findRenderObject() as RenderBox?;
    if (vp == null) return false;
    final top = vp.localToGlobal(Offset.zero).dy;
    Day? first;
    for (final e in dayKeys.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y >= top - 4 && (first == null || e.key.isBefore(first))) first = e.key;
    }
    if (first != null) {
      final w = weekStartOf(first, cfg.weekStart);
      if (w != week) setState(() => week = w);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final today = Day.today();
    final days = cfg.upcomingDays + extra;
    final open = st.openTasks.toList();
    final overdue = open.where((t) => t.due != null && t.due!.date.isBefore(today)).toList()
      ..sort((a, b) => a.due!.date.compareTo(b.due!.date));
    final byDay = <Day, List<Task>>{};
    for (final t in open) {
      final d = t.due?.date;
      if (d == null || d.isBefore(today) || d.diff(today) >= days) continue;
      (byDay[d] ??= []).add(t);
    }
    final payments = cfg.calShowPayments ? contractDates(today, today.add(days)) : <ContractDate>[];
    final visible = <String>[];
    final ws = week;
    final items = <Widget>[];
    if (overdue.isNotEmpty) {
      final g = Group('overdue', 'Overdue', overdue: true, canAdd: false)..tasks.addAll(overdue);
      items.add(_dayHeader('Overdue', null, overdue.length, overdue: true, g: g));
      for (final t in overdue) {
        visible.add(t.id);
        items.add(TaskRow(task: t, group: g));
      }
    }
    for (var i = 0; i < days; i++) {
      final d = today.add(i);
      final list = (byDay[d] ?? [])..sort((a, b) => (a.due!.time ?? '99').compareTo(b.due!.time ?? '99') != 0 ? (a.due!.time ?? '99').compareTo(b.due!.time ?? '99') : a.priority.compareTo(b.priority));
      final g = Group('d$d', fullDayLabel(d), day: d)..tasks.addAll(list);
      items.add(KeyedSubtree(key: keyFor(d), child: _dayHeader(fullDayLabel(d), dayLabel(d), list.length, g: g)));
      for (final c in payments.where((c) => c.day == d)) {
        items.add(Padding(
          padding: EdgeInsets.fromLTRB(26 * sc + 4, 6, 8, 6),
          child: Row(children: [
            SizedBox(width: 18 * sc, child: Icon(Icons.receipt_long_outlined, size: 16 * sc, color: tk.sec)),
            const SizedBox(width: 8),
            Expanded(child: Text(c.label, style: ts(c: tk.sec))),
          ]),
        ));
      }
      for (final t in list) {
        visible.add(t.id);
        items.add(TaskRow(task: t, group: g));
      }
      items.add(adding == 'd$d'
          ? Padding(padding: const EdgeInsets.fromLTRB(0, 6, 0, 10), child: TaskEditor(day: d, onClose: () => setState(() => adding = null)))
          : _AddRow(onTap: () => setState(() => adding = 'd$d')));
    }
    Nav.I.visibleTasks = visible;
    return Container(
      color: tk.ground,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader('Upcoming', 'From today, $days days ahead${overdue.isEmpty ? '' : ' · ${overdue.length} overdue'}', maxWidth: cfg.listWidth, trailing: [
          Btn('Today', dense: false, onTap: () => goTo(today)),
          const SizedBox(width: 4),
          IconBtn(Icons.chevron_left, tooltip: 'Previous week', onTap: () => goTo(week.add(-7))),
          IconBtn(Icons.chevron_right, tooltip: 'Next week', onTap: () => goTo(week.add(7))),
          const SizedBox(width: 8),
          Btn.primary('Add task', icon: Icons.add, onTap: () => showQuickAdd(context, day: picked ?? today)),
        ]),
        if (Nav.I.ticked.isNotEmpty) BulkBar(ids: Nav.I.ticked.toList()),
        // The week strip: click a day to go to it; drop a task on it to move it there.
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: cfg.listWidth + 32),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Builder(builder: (_) {
                      final d = ws.add(i);
                      final n = open.where((t) => t.due?.date == d).length;
                      final past = d.isBefore(today);
                      final sel = d == (picked ?? today) && weekStartOf(d, cfg.weekStart) == week;
                      return DragTarget<List<String>>(
                        onAcceptWithDetails: (x) => dropInto(x.data, Group('d$d', '', day: d), null),
                        builder: (context, cand, _) => Hoverable(
                          builder: (h) => GestureDetector(
                            onTap: past ? null : () => goTo(d),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              decoration: BoxDecoration(
                                color: cand.isNotEmpty ? lk.tint(tk.panel, 0.2) : (sel ? lk.tint(tk.panel, 0.12) : (h && !past ? tk.raised : tk.panel)),
                                borderRadius: BorderRadius.circular(lk.rControl),
                                border: Border.all(color: d == today ? lk.acc.withValues(alpha: 0.6) : tk.line),
                              ),
                              child: Column(children: [
                                Text(weekdayShort[d.weekday - 1], style: ts(size: 11, c: past ? tk.faint : tk.sec)),
                                Text('${d.d}', style: ts(w: FontWeight.w700, c: past ? tk.faint : tk.text, tab: true)),
                                Text(n == 0 ? ' ' : '$n', style: ts(size: 11, c: tk.faint, tab: true)),
                              ]),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final pad = math.max(16.0, (box.maxWidth - cfg.listWidth) / 2);
            // One continuous list from today: earlier weeks are always just a scroll up.
            return NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: SingleChildScrollView(
                key: viewport,
                controller: scroll,
                padding: EdgeInsets.fromLTRB(pad, 0, pad, 80),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items),
              ),
            );
          }),
        ),
      ]),
    );
  }

  Widget _dayHeader(String title, String? sub, int n, {bool overdue = false, required Group g}) => DragTarget<List<String>>(
        onAcceptWithDetails: (d) => dropInto(d.data, g, null),
        builder: (context, cand, _) => Container(
          margin: const EdgeInsets.fromLTRB(0, 20, 0, 2),
          padding: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cand.isNotEmpty ? lk.acc : tk.line))),
          child: Row(children: [
            Text(title, style: ts(w: FontWeight.w700, c: overdue ? tk.danger : tk.text)),
            if (sub != null && sub != title) ...[const SizedBox(width: 6), Text('· $sub', style: ts(c: tk.faint))],
            const SizedBox(width: 8),
            if (n > 0) Text('$n', style: ts(c: tk.faint, size: 12, tab: true)),
            const Spacer(),
            if (overdue)
              Builder(
                builder: (b) => Btn.ghost('Reschedule', dense: true, icon: Icons.event_repeat, onTap: () async {
                  final r = await pickDue(b, null, allowRepeat: false);
                  if (r?.due == null) return;
                  st.batch(() {
                    for (final t in g.tasks) {
                      st.update(t, {'due': Due(date: r!.due!.date, time: r.due!.time ?? t.due?.time, rule: t.due?.rule, text: t.due?.text).toJson()});
                    }
                  });
                }),
              ),
          ]),
        ),
      );
}

// ---------------- project comments ----------------

Future<void> showProjectComments(BuildContext context, Project pr) async {
  final ctl = TextEditingController();
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (c) => ListenableBuilder(
      listenable: st,
      builder: (c, _) {
        final list = st.commentsOf(project: pr.id);
        return AppDialog(
          title: 'Comments on ${pr.name}',
          width: 560,
          body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                if (list.isEmpty) Text('No comments yet.', style: ts(c: tk.faint)),
                for (final cm in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(fullWhen(cm.posted), style: ts(size: 12, c: tk.faint)),
                      SelectableText.rich(markdownSpan(cm.text, ts())),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Field(controller: ctl, hint: 'Comment', onSubmitted: (v) {
              if (v.trim().isEmpty) return;
              st.create(T.comment, {'project': pr.id, 'text': v.trim(), 'posted': DateTime.now().millisecondsSinceEpoch});
              ctl.clear();
            }),
          ]),
          actions: [Btn('Close', onTap: () => Navigator.pop(c))],
        );
      },
    ),
  );
}

// ---------------- keys for task lists ----------------

/// Single keys on the Tasks screen (the selected task).
bool taskKeys(BuildContext context, LogicalKeyboardKey k) {
  final nav = Nav.I;
  final t = st.task(nav.task);
  switch (k) {
    case LogicalKeyboardKey.arrowDown:
      moveSelection(1);
      return true;
    case LogicalKeyboardKey.arrowUp:
      moveSelection(-1);
      return true;
  }
  if (t == null || t.deleted) return false;
  switch (k) {
    case LogicalKeyboardKey.enter:
      nav.openTask(t.id, wide: true);
    case LogicalKeyboardKey.keyE:
      toggleDone(t);
    case LogicalKeyboardKey.digit1:
    case LogicalKeyboardKey.digit2:
    case LogicalKeyboardKey.digit3:
    case LogicalKeyboardKey.digit4:
      st.update(t, {'priority': int.parse(k.keyLabel)});
    case LogicalKeyboardKey.keyT:
      st.update(t, {'due': Due(date: Day.today(), time: t.due?.time, rule: t.due?.rule, text: t.due?.text).toJson()});
    case LogicalKeyboardKey.keyY:
      st.update(t, {'due': Due(date: Day.today().add(1), time: t.due?.time, rule: t.due?.rule, text: t.due?.text).toJson()});
    case LogicalKeyboardKey.delete:
      deleteWithConfirm(context, t);
    case LogicalKeyboardKey.keyD when ctrlDown:
      nav.openTask(duplicateTask(t));
    default:
      return false;
  }
  return true;
}


/// Turns a sub-project into a project of its own (at the top level).
void projectOut(Project pr) {
  st.update(pr, {'parent': null, 'order': st.nextOrder(st.childProjects(null))}, kind: 'move');
  toastAction('"${pr.name}" is its own project now', 'Undo', () => st.undo());
}

/// Turns a section into a project of its own, with all its tasks.
String sectionToProject(Section s) {
  final parent = st.project(s.project);
  final id = st.batch(() {
    final id = st.create(T.project, {'name': s.name, 'color': parent?.color ?? 'charcoal', 'order': st.nextOrder(st.childProjects(null))});
    final moved = st.allTasks.where((t) => t.section == s.id && !t.deleted).toList();
    final all = <Task>{for (final t in moved) ...[t, ...st.descendants(t.id)]};
    for (final t in all) {
      st.update(t, {'project': id, 'section': null}, kind: 'move');
    }
    st.delete(s);
    return id;
  });
  toastAction('"${s.name}" is its own project now', 'Undo', () => st.undo());
  return id;
}

/// A section's menu in the sidebar.
Future<void> sectionMenu(BuildContext anchor, BuildContext context, Section s) async {
  final r = await menuAt(anchor, [
    ('Make it its own project', Icons.north_west, 'out'),
    ('Rename section', Icons.edit_outlined, 'rename'),
    ('Delete section', Icons.delete_outline, 'delete'),
  ]);
  if (!context.mounted) return;
  switch (r) {
    case 'out':
      final id = sectionToProject(s);
      Nav.I.openList('project:$id');
    case 'rename':
      final n = await ask(context, 'Rename section', initial: s.name, confirmLabel: 'Save');
      if (n != null && n.isNotEmpty) st.update(s, {'name': n});
    case 'delete':
      await deleteWithConfirm(context, s);
  }
}
