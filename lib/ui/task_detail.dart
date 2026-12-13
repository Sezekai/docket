import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/dates.dart';
import '../core/model.dart';
import '../core/quickadd.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'history_text.dart';
import 'pickers.dart';
import 'quick_add.dart';
import 'widgets.dart';

/// Everything about one task: its details, sub-tasks, comments, history and
/// (for repeating tasks) every time it was completed.
class TaskDetail extends StatefulWidget {
  const TaskDetail({super.key, required this.id, this.onClose, this.wide = false, this.popup = false, this.onOpen});
  final String id;
  final VoidCallback? onClose;
  final bool wide;

  /// Shown in its own window over the app (double-click, or the expand button).
  final bool popup;

  /// Where opening another task (a sub-task, the task above) goes. In the
  /// popup it stays in the popup; otherwise the side panel.
  final void Function(String id)? onOpen;
  @override
  State<TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends State<TaskDetail> {
  late final title = TextEditingController();
  late final notes = TextEditingController();
  final titleFocus = FocusNode();
  final notesFocus = FocusNode();
  bool editingNotes = false;

  /// Sub-tasks whose own sub-tasks are shown.
  final Set<String> openKids = {};

  void _go(String id) => widget.onOpen != null ? widget.onOpen!(id) : Nav.I.openTask(id, wide: widget.wide);
  bool addingSub = false;
  String tab = 'comments';
  Timer? _save;

  Task? get t => st.task(widget.id);

  @override
  void initState() {
    super.initState();
    _fill();
    titleFocus.addListener(() {
      if (!titleFocus.hasFocus) _commit();
    });
    notesFocus.addListener(() {
      if (!notesFocus.hasFocus) {
        _commit();
        setState(() => editingNotes = false);
      }
    });
  }

  void _fill() {
    final x = t;
    title.text = x?.title ?? '';
    notes.text = x?.notes ?? '';
    final hasDone = x != null && (x.due?.recurring ?? false);
    if (hasDone && tab == 'comments' && st.commentsOf(task: x.id).isEmpty) tab = 'completions';
  }

  @override
  void didUpdateWidget(TaskDetail old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      editingNotes = false;
      addingSub = false;
      tab = 'comments';
      _fill();
    }
  }

  @override
  void dispose() {
    // Saved just after, not while the screen is being rebuilt.
    final id = widget.id, tt = title.text.trim(), nt = notes.text.trimRight();
    Future.microtask(() {
      final x = st.task(id);
      if (x == null || x.deleted) return;
      st.update(x, {if (tt.isNotEmpty) 'title': tt, 'notes': nt.isEmpty ? null : nt});
    });
    _save?.cancel();
    title.dispose();
    notes.dispose();
    titleFocus.dispose();
    notesFocus.dispose();
    super.dispose();
  }

  void _commit() {
    final x = st.task(widget.id);
    if (x == null || x.deleted) return;
    final tt = title.text.trim();
    st.update(x, {if (tt.isNotEmpty) 'title': tt, 'notes': notes.text.trimRight().isEmpty ? null : notes.text.trimRight()});
  }

  void _set(Map<String, Object?> f) {
    final x = t;
    if (x == null) return;
    st.update(x, f);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: st, builder: (context, _) => _build(context));
  }

  Widget _build(BuildContext context) {
    final x = t;
    if (x == null) {
      return Center(child: Text('This task isn\'t here any more.', style: ts(c: tk.sec)));
    }
    if (!titleFocus.hasFocus && title.text != x.title) title.text = x.title;
    if (!notesFocus.hasFocus && notes.text != x.notes) notes.text = x.notes;
    final pr = st.project(x.project);
    final sec = st.section(x.section);
    final parent = st.task(x.parent);
    final readOnly = x.deleted;
    return Container(
      color: tk.panel,
      child: Column(
        children: [
          // Where it is, and the panel's buttons.
          if (isPhone) _phoneBar(context, x, pr, sec, parent) else Container(
            height: 32 + 12 * sc,
            padding: const EdgeInsets.only(left: 12, right: 4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line))),
            child: Row(children: [
              Icon(pr?.inbox ?? true ? Icons.inbox_outlined : Icons.tag, size: 15 * sc, color: pr == null ? tk.sec : recColor(pr.color)),
              const SizedBox(width: 6),
              // Takes all the room the buttons leave, so the name only gets
              // shortened when it really doesn't fit.
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    if (widget.popup) Navigator.of(context).maybePop();
                    Nav.I.openList(pr == null || pr.inbox ? 'inbox' : 'project:${pr.id}');
                  },
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Text(
                      [pr?.name ?? 'Inbox', if (sec != null) sec.name].join('  /  '),
                      style: ts(c: tk.sec, size: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              if (!widget.popup) ...[
                IconBtn(Icons.keyboard_arrow_up, size: _hIcon, tooltip: 'Previous task (↑)', onTap: () => moveSelection(-1)),
                IconBtn(Icons.keyboard_arrow_down, size: _hIcon, tooltip: 'Next task (↓)', onTap: () => moveSelection(1)),
                IconBtn(Icons.open_in_new, size: _hIcon, tooltip: 'Open in a window (or double-click a task)', onTap: () {
                  Nav.I.closeTask();
                  showTaskPopup(context, x.id);
                }),
              ] else
                IconBtn(Icons.vertical_split_outlined, size: _hIcon, tooltip: 'Show in the side panel instead', onTap: () {
                  Navigator.of(context).maybePop();
                  Nav.I.openTask(x.id);
                }),
              Builder(
                builder: (bctx) => IconBtn(Icons.more_horiz, size: _hIcon, tooltip: 'More', onTap: () => _more(bctx, x)),
              ),
              IconBtn(Icons.close, size: _hIcon, tooltip: 'Close (Esc)', onTap: widget.onClose ?? Nav.I.closeTask),
            ]),
          ),
          if (readOnly)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Banner1(
                icon: Icons.delete_outline,
                lead: 'Deleted',
                text: x.deletedAt == null ? '' : fullWhen(x.deletedAt!),
                action: Btn.primary('Restore', dense: true, icon: Icons.restore, onTap: () {
                  st.restore(x);
                  toast('"${x.title}" restored');
                }),
              ),
            ),
          Expanded(
            child: ListView(
              padding: isPhone ? const EdgeInsets.fromLTRB(20, 16, 20, 40) : EdgeInsets.fromLTRB(widget.wide ? 32 : 14, 12, widget.wide ? 32 : 14, 24),
              children: [
                ..._ancestors(x),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TickCircle(done: x.done, priority: x.priority, size: 20, onTap: readOnly ? null : () => toggleDone(x)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: title,
                      focusNode: titleFocus,
                      readOnly: readOnly,
                      maxLines: null,
                      style: ts(size: 17, w: FontWeight.w700, c: x.done ? tk.sec : tk.text).copyWith(
                        decoration: x.done ? TextDecoration.lineThrough : null,
                        decorationColor: tk.faint,
                      ),
                      cursorColor: lk.acc,
                      decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 2)),
                      onSubmitted: (_) => _commit(),
                    ),
                  ),
                ]),
                Padding(padding: const EdgeInsets.only(left: 30, top: 4), child: _notes(x, readOnly)),
                const SizedBox(height: 14),
                _props(context, x, readOnly),
                const SizedBox(height: 18),
                Divider(height: 1, color: tk.line),
                const SizedBox(height: 14),
                _subtasks(x, readOnly),
                const SizedBox(height: 14),
                _tabs(x),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _notes(Task x, bool readOnly) {
    if (editingNotes || (x.notes.isEmpty && !readOnly && notesFocus.hasFocus)) {
      return TextField(
        controller: notes,
        focusNode: notesFocus,
        autofocus: true,
        minLines: 2,
        maxLines: null,
        style: ts(c: tk.text),
        cursorColor: lk.acc,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Description (Markdown: **bold**, *italic*, [link](url))',
          hintStyle: ts(c: tk.faint),
          filled: true,
          fillColor: tk.field,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: tk.line)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: tk.line)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: lk.outline, width: lk.outlineWidth)),
        ),
      );
    }
    return GestureDetector(
      onTap: readOnly ? null : () => setState(() => editingNotes = true),
      child: MouseRegion(
        cursor: readOnly ? SystemMouseCursors.basic : SystemMouseCursors.text,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: x.notes.isEmpty
              ? Text('Description', style: ts(c: tk.faint))
              : Text.rich(markdownSpan(x.notes, ts(c: tk.sec))),
        ),
      ),
    );
  }

  /// The phone's top bar: back, where the task is (in full, wrapping if it's
  /// long), and More. Big icons with big touch targets.
  Widget _phoneBar(BuildContext context, Task x, Project? pr, Section? sec, Task? parent) => Container(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line))),
        child: Row(children: [
          IconButton(icon: Icon(Icons.arrow_back, color: tk.text), iconSize: 26, onPressed: widget.onClose ?? Nav.I.closeTask),
          Icon(pr?.inbox ?? true ? Icons.inbox_outlined : Icons.tag, size: 22, color: pr == null ? tk.sec : recColor(pr.color)),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () => Nav.I.openList(pr == null || pr.inbox ? 'inbox' : 'project:${pr.id}'),
              child: Text(
                [pr?.name ?? 'Inbox', if (sec != null) sec.name, if (parent != null) parent.title].join(' / '),
                style: ts(c: tk.sec, size: 15, w: FontWeight.w600),
                softWrap: true,
              ),
            ),
          ),
          Builder(builder: (bctx) => IconButton(icon: Icon(Icons.more_horiz, color: tk.sec), iconSize: 26, onPressed: () => _more(bctx, x))),
        ]),
      );

  Widget _prop(String label, IconData icon, Widget value) => Padding(
        padding: EdgeInsets.symmetric(vertical: isPhone ? 5 : 2),
        child: Row(children: [
          Icon(icon, size: 15 * sc, color: tk.faint),
          const SizedBox(width: 8),
          SizedBox(width: 100 * sc, child: Text(label, style: ts(c: tk.sec, size: 12))),
          Expanded(child: Align(alignment: Alignment.centerLeft, child: value)),
        ]),
      );

  Widget _valueBtn(String text, {Color? color, required Future<void> Function(BuildContext c)? onTap, VoidCallback? onClear}) => Builder(
        builder: (bctx) => Hoverable(
          builder: (h) => GestureDetector(
            onTap: onTap == null ? null : () => onTap(bctx),
            child: MouseRegion(
              cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: isPhone ? 9 : 4),
                decoration: BoxDecoration(color: h && onTap != null ? tk.raised2 : null, borderRadius: BorderRadius.circular(lk.rControl)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text(text, style: ts(c: color ?? tk.text), overflow: TextOverflow.ellipsis)),
                  if (onClear != null && (h || isPhone))
                    GestureDetector(onTap: onClear, child: Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.close, size: 13 * sc, color: tk.sec))),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _props(BuildContext context, Task x, bool ro) {
    final d = x.due;
    final pr = st.project(x.project);
    final sec = st.section(x.section);
    final rems = st.remindersOf(x.id);
    final loc = x.location;
    final rows = <Widget>[
      _prop('Project', Icons.tag, _valueBtn(sec == null ? (pr?.name ?? 'Inbox') : '${pr?.name ?? 'Inbox'} / ${sec.name}', onTap: ro ? null : (c) async {
        final r = await pickProject(c, project: x.project, section: x.section);
        if (r != null) st.moveTask(x, project: r.$1, section: r.$2, parent: r.$1 == x.project ? x.parent : null);
      })),
      _prop('Date', d?.recurring ?? false ? Icons.repeat : Icons.calendar_today_outlined,
          _valueBtn(d == null ? 'No date' : '${dueText(d)}${d.recurring ? '  ·  ${d.text ?? d.rule!.describe()}' : ''}',
              color: d == null ? tk.faint : dueColor(d),
              onClear: d == null || ro ? null : () => _set({'due': null}),
              onTap: ro ? null : (c) async {
                final r = await pickDue(c, d);
                if (r != null) _set({'due': r.due?.toJson()});
              })),
      if (d != null && d.recurring && d.rule == null)
        Padding(
          padding: const EdgeInsets.only(left: 100, bottom: 4),
          child: Text('Docket couldn\'t read this repeat, so it won\'t move on when completed. Set the date again.', style: ts(c: tk.warn, size: 12)),
        ),
      _prop('Deadline', Icons.flag_circle_outlined, _valueBtn(x.deadline == null ? 'None' : fullDayLabel(x.deadline!),
          color: x.deadline == null ? tk.faint : (x.deadline!.isBefore(Day.today()) ? tk.danger : tk.text),
          onClear: x.deadline == null || ro ? null : () => _set({'deadline': null}),
          onTap: ro ? null : (c) async {
            final r = await pickDay(c, x.deadline);
            if (r != null) _set({'deadline': r.$2?.toString()});
          })),
      _prop('Priority', Icons.flag_outlined, _valueBtn(x.priority == 4 ? 'Priority 4 (none)' : 'Priority ${x.priority}',
          color: priColor(x.priority), onTap: ro ? null : (c) async {
        final r = await pickPriority(c, x.priority);
        if (r != null) _set({'priority': r});
      })),
      _prop('Labels', Icons.label_outline, Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final l in x.labels)
          TagChip('@$l', recColor(st.labelNamed(l)?.color ?? '#808080'),
              onTap: () => Nav.I.openList('label:$l'),
              onRemove: ro ? null : () => _set({'labels': x.labels.where((e) => e != l).toList()})),
        if (!ro)
          _valueBtn(x.labels.isEmpty ? 'Add labels' : '+', color: tk.faint, onTap: (c) async {
            final r = await pickLabels(c, x.labels);
            if (r == null) return;
            st.batch(() {
              for (final l in r) {
                if (st.labelNamed(l) == null) st.create(T.label, {'name': l, 'color': '#808080', 'order': st.nextOrder(st.labels)});
              }
              _set({'labels': r});
            });
          }),
      ])),
      _prop('Reminders', Icons.notifications_none, Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final r in rems)
          TagChip(_remText(r, x), tk.sec, onRemove: ro ? null : () => st.delete(r)),
        if (!ro)
          _valueBtn(rems.isEmpty ? (d?.time != null && cfg.autoReminder >= 0 ? 'Automatic: ${cfg.autoReminder == 0 ? 'at the time' : '${durationLabel(cfg.autoReminder)} before'}' : 'Add a reminder') : '+',
              color: tk.faint, onTap: (c) async {
            final r = await pickReminder(c, x);
            if (r == null) return;
            st.create(T.reminder, r is int ? {'task': x.id, 'kind': 'before', 'minutes': r} : {'task': x.id, 'kind': 'at', 'at': r});
          }),
      ])),
      _prop('Duration', Icons.timelapse, _valueBtn(x.duration == null ? 'None' : durationLabel(x.duration!),
          color: x.duration == null ? tk.faint : null,
          onClear: x.duration == null || ro ? null : () => _set({'duration': null}),
          onTap: ro ? null : (c) async {
            final r = await pickDuration(c, x.duration);
            if (r != null) _set({'duration': r == -1 ? null : r});
          })),
      _prop('Location', Icons.place_outlined, Row(children: [
        Flexible(
          child: _valueBtn(loc == null ? 'None' : (loc['name'] as String? ?? 'A place'),
              color: loc == null ? tk.faint : null,
              onClear: loc == null || ro ? null : () => _set({'location': null}),
              onTap: ro ? null : (c) async {
                final r = await ask(context, 'Location', body: 'A place name or address. (Location reminders work on the phone app, coming in stage 2.)',
                    initial: loc?['name'] as String? ?? '', confirmLabel: 'Save');
                if (r == null) return;
                _set({'location': r.isEmpty ? null : {...?loc?.cast<String, Object?>(), 'name': r}});
              }),
        ),
        if (loc != null)
          IconBtn(Icons.map_outlined, tooltip: 'Open in Google Maps', onTap: () {
            final lat = loc['lat'], lng = loc['lng'];
            final q = lat != null && lng != null ? '$lat,$lng' : Uri.encodeComponent(loc['name'] as String? ?? '');
            openUrl('https://www.google.com/maps/search/?api=1&query=$q');
          }),
      ])),
    ];
    final info = <Widget>[
      _info('Added', x.created == 0 ? 'unknown' : fullWhen(x.created)),
      if (x.done && x.doneAt != null) _info('Completed', fullWhen(x.doneAt!)),
      if ((x.f['lastDone'] as num?) != null) _info('Last completed', fullWhen((x.f['lastDone'] as num).toInt())),
      _info('Last changed', fullWhen(x.updated)),
      if (x.todoistId != null) _info('From Todoist', 'id ${x.todoistId}'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ...rows,
      const SizedBox(height: 6),
      Wrap(spacing: 18, runSpacing: 2, children: info),
    ]);
  }

  Widget _info(String k, String v) => Text.rich(TextSpan(children: [
        TextSpan(text: '$k  ', style: ts(c: tk.faint, size: 12)),
        TextSpan(text: v, style: ts(c: tk.sec, size: 12, tab: true)),
      ]));

  String _remText(Reminder r, Task x) {
    switch (r.kind) {
      case 'before':
        return r.minutes == 0 ? 'At the due time' : '${durationLabel(r.minutes)} before';
      case 'at':
        final d = Day.tryParse(r.at);
        return d == null ? r.at ?? '' : '${dayLabel(d)} ${r.at!.length > 11 ? r.at!.substring(11) : ''}';
      case 'location':
        return '${(r.location?['trigger'] == 'leave') ? 'Leaving' : 'Arriving at'} ${r.location?['name'] ?? 'a place'}';
    }
    return r.kind;
  }

  Widget _subtasks(Task x, bool ro) {
    final kids = st.childrenOf(x.id);
    final done = kids.where((k) => k.done).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text('Sub-tasks', style: ts(w: FontWeight.w700)),
        const SizedBox(width: 8),
        if (kids.isNotEmpty) Text('$done of ${kids.length} done', style: ts(c: tk.faint, size: 12, tab: true)),
        if (kids.isNotEmpty) ...[const SizedBox(width: 8), SizedBox(width: 80, child: Progress(value: done / kids.length, height: 4))],
      ]),
      const SizedBox(height: 6),
      ..._kidRows(kids, 0, ro),
      if (!ro)
        addingSub
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: TaskEditor(parent: x.id, project: x.project, section: x.section, onClose: () => setState(() => addingSub = false)),
              )
            : Align(
                alignment: Alignment.centerLeft,
                child: Btn.ghost('Add sub-task', icon: Icons.add, dense: true, onTap: () => setState(() => addingSub = true)),
              ),
    ]);
  }

  static double get _hIcon => isPhone ? 22 : 18;

  /// The tasks this one sits under, top first: click one to go back up.
  List<Widget> _ancestors(Task x) {
    final chain = <Task>[];
    var p = st.task(x.parent);
    while (p != null && chain.length < 20) {
      chain.insert(0, p);
      p = st.task(p.parent);
    }
    return [
      for (var i = 0; i < chain.length; i++)
        Hoverable(
          builder: (h) => GestureDetector(
            onTap: () => _go(chain[i].id),
            onTertiaryTapUp: widget.popup ? null : (_) => openTaskWindow(context, chain[i].id),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                margin: EdgeInsets.only(left: i * 18.0 * sc, bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(color: h ? tk.raised : null, borderRadius: BorderRadius.circular(lk.rControl)),
                child: Row(children: [
                  Icon(Icons.subdirectory_arrow_right, size: 15 * sc, color: tk.faint),
                  const SizedBox(width: 6),
                  TickCircle(done: chain[i].done, priority: chain[i].priority, size: 14),
                  const SizedBox(width: 6),
                  Expanded(child: Text.rich(markdownSpan(chain[i].title, ts(c: tk.sec)), maxLines: 2, overflow: TextOverflow.ellipsis)),
                ]),
              ),
            ),
          ),
        ),
      if (chain.isNotEmpty) const SizedBox(height: 6),
    ];
  }

  /// Sub-tasks as a tree: an arrow opens a sub-task's own sub-tasks.
  List<Widget> _kidRows(List<Task> kids, int depth, bool ro) {
    final out = <Widget>[];
    for (final k in kids) {
      final grand = st.childrenOf(k.id);
      final open = openKids.contains(k.id);
      out.add(Hoverable(
        builder: (h) => GestureDetector(
          onTap: () => _go(k.id),
          onTertiaryTapUp: widget.popup ? null : (_) => openTaskWindow(context, k.id),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              margin: EdgeInsets.only(left: depth * 22.0 * sc),
              padding: EdgeInsets.symmetric(vertical: isPhone ? 9 : 5, horizontal: 2),
              decoration: BoxDecoration(color: h ? tk.raised : null, borderRadius: BorderRadius.circular(lk.rControl)),
              child: Row(children: [
                SizedBox(
                  width: 22 * sc,
                  child: grand.isEmpty
                      ? null
                      : GestureDetector(
                          onTap: () => setState(() => open ? openKids.remove(k.id) : openKids.add(k.id)),
                          child: Icon(open ? Icons.expand_more : Icons.chevron_right, size: 18 * sc, color: tk.sec),
                        ),
                ),
                TickCircle(done: k.done, priority: k.priority, size: 16, onTap: ro ? null : () => toggleDone(k)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(markdownSpan(k.title, ts(c: k.done ? tk.faint : tk.text).copyWith(decoration: k.done ? TextDecoration.lineThrough : null))),
                ),
                if (k.due != null) Text(dueText(k.due!), style: ts(size: 12, c: dueColor(k.due!))),
                if (grand.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text('${grand.where((g) => g.done).length}/${grand.length}', style: ts(size: 12, c: tk.faint, tab: true)),
                ],
              ]),
            ),
          ),
        ),
      ));
      if (open) out.addAll(_kidRows(grand, depth + 1, ro));
    }
    return out;
  }

  Widget _tabs(Task x) {
    final comments = st.commentsOf(task: x.id);
    final completions = st.completionsOf(x.id);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Seg<String>(
          value: tab,
          items: [
            ('comments', 'Comments${comments.isEmpty ? '' : ' ${comments.length}'}'),
            ('completions', 'Completed${completions.isEmpty ? '' : ' ${completions.length}'}'),
            ('activity', 'History'),
          ],
          onChanged: (v) => setState(() => tab = v),
        ),
      ),
      const SizedBox(height: 10),
      switch (tab) {
        'completions' => _completions(x, completions),
        'activity' => _activity(x),
        _ => _comments(x, comments),
      },
    ]);
  }

  Widget _completions(Task x, List<Op> list) {
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(x.due?.recurring ?? false ? 'Not completed yet. Each time it\'s ticked off shows here.' : 'Not completed yet.', style: ts(c: tk.faint)),
      );
    }
    final sorted = [...list]..sort((a, b) => b.ts.compareTo(a.ts));
    var onTime = 0;
    var counted = 0;
    for (final o in sorted) {
      final occ = Day.tryParse(o.extra['occurrence'] as String?);
      if (occ == null) continue;
      counted++;
      if (!Day.of(o.when).isAfter(occ)) onTime++;
    }
    final gaps = <int>[];
    for (var i = 0; i + 1 < sorted.length; i++) {
      gaps.add(Day.of(sorted[i].when).diff(Day.of(sorted[i + 1].when)));
    }
    final avg = gaps.isEmpty ? null : gaps.reduce((a, b) => a + b) / gaps.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 18, runSpacing: 4, children: [
        _info('Completed', '${list.length} time${list.length == 1 ? '' : 's'}'),
        _info('Last', fullWhen(sorted.first.ts)),
        if (counted > 0) _info('On time', '$onTime of $counted'),
        if (avg != null) _info('Every', '${avg.toStringAsFixed(avg < 10 ? 1 : 0)} days on average'),
      ]),
      const SizedBox(height: 8),
      for (final o in sorted.take(500))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Icon(Icons.check_circle, size: 15 * sc, color: tk.ok),
            const SizedBox(width: 8),
            Expanded(child: Text(fullWhen(o.ts), style: ts(tab: true))),
            if (Day.tryParse(o.extra['occurrence'] as String?) case final occ?)
              Text(
                Day.of(o.when).isAfter(occ) ? 'due ${fullDayLabel(occ)} · ${Day.of(o.when).diff(occ)} days late' : 'due ${fullDayLabel(occ)}',
                style: ts(size: 12, c: Day.of(o.when).isAfter(occ) ? tk.warn : tk.faint),
              ),
            if (o.source == 'todoist') ...[const SizedBox(width: 8), Text('Todoist', style: ts(size: 11, c: tk.faint))],
          ]),
        ),
    ]);
  }

  Widget _activity(Task x) {
    final ops = st.history(OpQuery(eid: x.id, limit: 500));
    // Its comments and reminders too.
    final cids = st.raw(T.comment).values.where((c) => (c as Comment).task == x.id).map((c) => c.id).toSet();
    final extra = <Op>[for (final id in cids) ...st.history(OpQuery(eid: id, limit: 100))];
    final all = [...ops, ...extra]..sort((a, b) => b.ts.compareTo(a.ts));
    if (all.isEmpty) return Text('No history yet.', style: ts(c: tk.faint));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final o in all)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(opIcon(o).$1, size: 15 * sc, color: opIcon(o).$2),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '${describeOp(o).$1} ', style: ts(c: tk.sec)),
                TextSpan(text: describeOp(o).$2, style: ts(w: FontWeight.w600)),
                TextSpan(text: describeOp(o).$3, style: ts(c: tk.sec)),
              ])),
            ),
            const SizedBox(width: 8),
            Text(whenText(o.ts), style: ts(size: 12, c: tk.faint, tab: true)),
          ]),
        ),
    ]);
  }

  final commentCtl = TextEditingController();
  final List<Map<String, Object?>> pendingFiles = [];
  bool dragging = false;

  Future<void> _addFiles(List<String> paths) async {
    for (final pth in paths) {
      final f = await attachFile(pth, 'tasks');
      if (f != null) setState(() => pendingFiles.add(f));
    }
  }

  void _post(Task x) {
    final text = commentCtl.text.trim();
    if (text.isEmpty && pendingFiles.isEmpty) return;
    st.batch(() {
      if (pendingFiles.isEmpty) {
        st.create(T.comment, {'task': x.id, 'text': text, 'posted': DateTime.now().millisecondsSinceEpoch});
      } else {
        for (var i = 0; i < pendingFiles.length; i++) {
          st.create(T.comment, {'task': x.id, 'text': i == 0 ? text : '', 'posted': DateTime.now().millisecondsSinceEpoch, 'file': pendingFiles[i]});
        }
      }
    });
    commentCtl.clear();
    setState(() => pendingFiles.clear());
  }

  Widget _comments(Task x, List<Comment> list) {
    final input = DropTarget(
      onDragEntered: (_) => setState(() => dragging = true),
      onDragExited: (_) => setState(() => dragging = false),
      onDragDone: (d) {
        setState(() => dragging = false);
        _addFiles([for (final f in d.files) f.path]);
      },
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: tk.field,
          borderRadius: BorderRadius.circular(lk.rControl),
          border: Border.all(color: dragging ? lk.acc : tk.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: commentCtl,
            minLines: 1,
            maxLines: 6,
            style: ts(),
            cursorColor: lk.acc,
            decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: dragging ? 'Drop to attach' : 'Comment (drop files here to attach)', hintStyle: ts(c: tk.faint)),
          ),
          if (pendingFiles.isNotEmpty)
            Wrap(spacing: 4, children: [
              for (final f in pendingFiles) TagChip(f['name'] as String, tk.sec, onRemove: () => setState(() => pendingFiles.remove(f))),
            ]),
          Row(children: [
            IconBtn(Icons.attach_file, tooltip: 'Attach files', onTap: () async {
              final r = await FilePicker.pickFiles();
              if (r.isNotEmpty) await _addFiles([for (final f in r) if (f.path != null) f.path!]);
            }),
            const Spacer(),
            Btn.primary('Comment', dense: true, onTap: () => _post(x)),
          ]),
        ]),
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final c in list) _comment(c),
      if (!x.deleted) ...[const SizedBox(height: 6), input],
    ]);
  }

  Widget _comment(Comment c) {
    final file = c.file;
    final local = file != null && file['path'] != null ? attachmentPath(file) : null;
    final exists = local != null && File(local).existsSync();
    return Hoverable(
      builder: (h) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(fullWhen(c.posted), style: ts(size: 12, c: tk.faint, tab: true)),
            if (c.todoistId != null) ...[const SizedBox(width: 6), Text('· Todoist', style: ts(size: 12, c: tk.faint))],
            const Spacer(),
            if (h) ...[
              IconBtn(Icons.edit_outlined, size: 14, box: 24, tooltip: 'Edit', onTap: () async {
                final r = await ask(context, 'Edit comment', initial: c.text, confirmLabel: 'Save');
                if (r != null) st.update(c, {'text': r});
              }),
              IconBtn(Icons.delete_outline, size: 14, box: 24, tooltip: 'Delete', color: tk.danger, onTap: () => deleteWithConfirm(context, c)),
            ],
          ]),
          if (c.text.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: SelectableText.rich(markdownSpan(c.text, ts()))),
          if (file != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: exists && isImage(file)
                  ? GestureDetector(
                      onTap: () => openPath(local),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(lk.rControl - 1),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: Image.file(File(local), fit: BoxFit.contain, cacheWidth: 600),
                          ),
                        ),
                      ),
                    )
                  : Btn(
                      '${file['name']}${file['size'] == null ? '' : ' · ${_size(file['size'])}'}',
                      icon: Icons.insert_drive_file_outlined,
                      dense: true,
                      onTap: exists ? () => openPath(local) : (file['url'] != null ? () => openUrl(file['url'] as String) : null),
                      tooltip: exists ? 'Open' : 'Not downloaded: opens Todoist\'s copy',
                    ),
            ),
        ]),
      ),
    );
  }

  String _size(Object? n) {
    final b = (n as num?)?.toInt() ?? 0;
    if (b < 1024) return '$b B';
    if (b < 1 << 20) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  }

  Future<void> _more(BuildContext anchor, Task x) async {
    final r = await menuAt(anchor, [
      ('Duplicate', Icons.copy_outlined, 'dup'),
      if (x.parent != null) ('Make it a top-level task', Icons.vertical_align_top, 'unparent'),
      ('Copy as text', Icons.content_copy, 'copy'),
      ('-', null, '-'),
      if (x.deleted) ('Restore', Icons.restore, 'restore') else ('Delete', Icons.delete_outline, 'delete'),
    ]);
    if (!mounted) return;
    switch (r) {
      case 'dup':
        final id = duplicateTask(x);
        _go(id);
      case 'unparent':
        st.moveTask(x, project: x.project, section: x.section, parent: null);
      case 'copy':
        await copyText('${x.title}${x.notes.isEmpty ? '' : '\n${x.notes}'}');
      case 'restore':
        st.restore(x);
      case 'delete':
        await deleteWithConfirm(context, x);
    }
  }
}

/// A copy of a task and its sub-tasks. Returns the copy's id.
String duplicateTask(Task x) => st.batch(() {
      String copy(Task t, String? parent) {
        final id = st.create(T.task, {
          for (final e in t.f.entries)
            if (!const {'created', 'updated', 'deleted', 'deletedAt', 'todoistId', 'done', 'doneAt', 'lastDone'}.contains(e.key)) e.key: e.value,
          'parent': parent,
          'order': t.order + 0.5,
        });
        for (final r in st.remindersOf(t.id)) {
          st.create(T.reminder, {...r.f, 'task': id}..remove('created'));
        }
        for (final c in st.childrenOf(t.id, withDone: false)) {
          copy(c, id);
        }
        return id;
      }

      return copy(x, x.parent);
    });

/// A task in its own window over the app. Sub-tasks and the tasks above
/// open in the same window.
Future<void> showTaskPopup(BuildContext context, String id) => showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => _TaskPopup(id: id),
    );

class _TaskPopup extends StatefulWidget {
  const _TaskPopup({required this.id});
  final String id;
  @override
  State<_TaskPopup> createState() => _TaskPopupState();
}

class _TaskPopupState extends State<_TaskPopup> {
  late String id = widget.id;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: tk.panel,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: (size.width * 0.8).clamp(360.0, 980.0),
        height: size.height * 0.86,
        child: ListenableBuilder(
          listenable: st,
          builder: (context, _) => st.task(id) == null
              ? const SizedBox()
              : TaskDetail(key: ValueKey('p$id'), id: id, popup: true, wide: true, onOpen: (n) => setState(() => id = n), onClose: () => Navigator.of(context).maybePop()),
        ),
      ),
    );
  }
}

/// Opens a task in its own window, closing the side panel.
void openTaskWindow(BuildContext context, String id) {
  Nav.I.closeTask();
  showTaskPopup(context, id);
}

String? _lastTapId;
DateTime _lastTapAt = DateTime(0);

/// A click on a task: opens it in the side panel, or closes the panel if it's
/// already showing it. A double-click opens it in its own window.
void tapTask(BuildContext context, String id) {
  final now = DateTime.now();
  if (_lastTapId == id && now.difference(_lastTapAt) < const Duration(milliseconds: 380)) {
    _lastTapId = null;
    Nav.I.closeTask();
    showTaskPopup(context, id);
    return;
  }
  _lastTapId = id;
  _lastTapAt = now;
  if (Nav.I.task == id) {
    Nav.I.closeTask();
  } else {
    Nav.I.openTask(id);
  }
}

/// Moves the selection up or down the visible list.
void moveSelection(int by) {
  final nav = Nav.I;
  final list = nav.visibleTasks;
  if (list.isEmpty) return;
  final i = nav.task == null ? -1 : list.indexOf(nav.task!);
  final n = (i + by).clamp(0, list.length - 1);
  nav.openTask(list[n], wide: nav.taskWide);
}
