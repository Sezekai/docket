import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../core/sync.dart';
import '../core/sync_service.dart';
import '../core/app_updater.dart';
import 'app.dart';
import 'common.dart';
import 'contracts_page.dart';
import 'history_page.dart';
import 'lists.dart';
import 'look.dart';
import 'look_page.dart';
import 'quick_add.dart';
import 'task_detail.dart';
import 'tasks_page.dart' show TaskSummary;
import 'update_ui.dart';
import 'widgets.dart';

/// The phone app: the same tasks as the PC, laid out for one hand.
class PhoneApp extends StatelessWidget {
  const PhoneApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Look.I,
        builder: (_, _) => MaterialApp(
          navigatorKey: navKey,
          debugShowCheckedModeBanner: false,
          title: 'Docket',
          theme: Look.I.themeData(),
          builder: (context, child) {
            final page = Stack(children: [
              Positioned.fill(child: child ?? const SizedBox()),
              const ToastLayer(),
            ]);
            // Self-test only: a phone's larger text setting (DOCKET_SHOT_TEXTSCALE=1.3).
            final scale = double.tryParse(Platform.environment['DOCKET_SHOT_TEXTSCALE'] ?? '');
            final scaled = scale == null || Platform.isAndroid
                ? page
                : MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: page);
            // Self-test only: pretend the keyboard is open.
            return ValueListenableBuilder<double>(
              valueListenable: fakeKeyboard,
              builder: (context, kb, _) =>
                  kb <= 0 ? scaled : MediaQuery(data: MediaQuery.of(context).copyWith(viewInsets: EdgeInsets.only(bottom: kb)), child: scaled),
            );
          },
          home: const PhoneHome(),
        ),
      );
}

class PhoneHome extends StatefulWidget {
  const PhoneHome({super.key});
  @override
  State<PhoneHome> createState() => PhoneHomeState();
}

class PhoneHomeState extends State<PhoneHome> with WidgetsBindingObserver {
  static PhoneHomeState? live;
  int tab = 0;

  @override
  void initState() {
    super.initState();
    live = this;
    WidgetsBinding.instance.addObserver(this);
    openTaskFromToast = (id) => openPhoneTask(context, id);
    // Links inside shared screens (History, task details) open phone pages.
    Nav.I.phoneTask = (id) => openPhoneTask(navKey.currentContext ?? context, id);
    Nav.I.phoneList = (key) => openPhoneList(navKey.currentContext ?? context, key);
    Nav.I.phonePage = (p) {
      final ctx = navKey.currentContext ?? context;
      switch (p) {
        case PageId.payments:
          Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => Scaffold(backgroundColor: tk.ground, body: const SafeArea(child: ContractsPage()))));
        case PageId.history:
          Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => Scaffold(backgroundColor: tk.ground, body: const SafeArea(child: HistoryPage()))));
        case PageId.settings || PageId.look:
          Navigator.of(ctx).popUntil((r) => r.isFirst);
          go(4);
        default:
          break;
      }
    };
    openSyncSettings = () {
      final nav = navKey.currentContext ?? context;
      Navigator.of(nav).popUntil((r) => r.isFirst);
      go(4);
      openPhoneSyncSettings(navKey.currentContext ?? nav);
    };
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Fetch the PC's changes when Docket comes back to the front, and send
    // this phone's when it goes to the back.
    if (s == AppLifecycleState.resumed) {
      // The background sync may have changed things while Docket was away.
      Store.I.reload();
      SyncService.I.syncNow();
    } else if (s == AppLifecycleState.paused) {
      SyncService.I.syncNow();
    }
  }

  void go(int i) => setState(() => tab = i);

  String get _addList => switch (tab) { 0 => 'today', _ => 'inbox' };

  @override
  Widget build(BuildContext context) {
    final pages = [
      const PhoneList(listKey: 'today', root: true),
      const PhoneUpcoming(),
      const PhoneBrowse(),
      const PhoneSearch(),
      const PhoneSettings(),
    ];
    return Scaffold(
      backgroundColor: tk.ground,
      body: SafeArea(bottom: false, child: IndexedStack(index: tab, children: pages)),
      floatingActionButton: tab >= 3
          ? null
          : FloatingActionButton(
              backgroundColor: lk.acc,
              foregroundColor: onAccent,
              onPressed: () => phoneAdd(context, day: _addList == 'today' ? Day.today() : null),
              child: const Icon(Icons.add, size: 28),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: go,
        backgroundColor: tk.panel,
        indicatorColor: lk.tint(tk.panel, 0.22),
        height: 64,
        destinations: [
          NavigationDestination(icon: const Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today, color: lk.acc), label: 'Today'),
          NavigationDestination(icon: const Icon(Icons.date_range_outlined), selectedIcon: Icon(Icons.date_range, color: lk.acc), label: 'Upcoming'),
          NavigationDestination(icon: const Icon(Icons.menu_open), selectedIcon: Icon(Icons.menu_open, color: lk.acc), label: 'Browse'),
          NavigationDestination(icon: const Icon(Icons.search), selectedIcon: Icon(Icons.search, color: lk.acc), label: 'Search'),
          NavigationDestination(
              icon: ListenableBuilder(
                  listenable: AppUpdater.I, builder: (_, _) => Badge(isLabelVisible: AppUpdater.I.available, backgroundColor: lk.acc, child: const Icon(Icons.settings_outlined))),
              selectedIcon: Icon(Icons.settings, color: lk.acc),
              label: 'Settings'),
        ],
      ),
    );
  }
}

/// Self-test only: how tall a pretend keyboard is (0 = none).
final fakeKeyboard = ValueNotifier<double>(0);

Color get onAccent => lk.light ? Colors.white : Colors.black;

/// Adds a task: the quick-add editor in a sheet over the keyboard.
Future<void> phoneAdd(BuildContext context, {String? project, String? section, Day? day, String? parent, String? label}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (c) => Padding(
      // Above the keyboard when it's open, and above the phone's navigation
      // bar when it's closed, so it never sinks to the very bottom.
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(c).viewInsets.bottom > 0 ? MediaQuery.of(c).viewInsets.bottom : MediaQuery.of(c).viewPadding.bottom),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
        child: Material(
          color: Colors.transparent,
          child: TaskEditor(
            dialog: true,
            project: project,
            section: section,
            day: day,
            parent: parent,
            label: label,
            onClose: () => Navigator.pop(c),
          ),
        ),
      ),
    ),
  );
}

void openPhoneTask(BuildContext context, String id) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PhoneTaskPage(id: id)));
}

void openPhoneList(BuildContext context, String key) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
        backgroundColor: tk.ground,
        body: SafeArea(child: PhoneList(listKey: key)),
        floatingActionButton: FloatingActionButton(
          backgroundColor: lk.acc,
          foregroundColor: onAccent,
          onPressed: () => phoneAdd(
            context,
            project: key.startsWith('project:') ? key.substring(8) : null,
            label: key.startsWith('label:') ? key.substring(6) : null,
            day: key == 'today' ? Day.today() : null,
          ),
          child: const Icon(Icons.add, size: 28),
        ),
      )));
}

/// A page title with a back arrow when it was opened from another page.
class PhoneTitle extends StatelessWidget {
  const PhoneTitle(this.title, {super.key, this.sub, this.actions = const []});
  final String title;
  final String? sub;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(canPop ? 4 : 18, 10, 8, 6),
      child: Row(children: [
        if (canPop) IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop()),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: ts(size: 24, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (sub != null && sub!.isNotEmpty) Text(sub!, style: ts(c: tk.faint)),
          ]),
        ),
        ...actions,
        const HeaderSyncButton(),
      ]),
    );
  }
}

/// Sync state as a small icon; tap to sync now. Shows the % while it runs.
class PhoneSyncButton extends StatelessWidget {
  const PhoneSyncButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SyncService.I,
        builder: (_, _) {
          final sv = SyncService.I;
          if (!sv.connected) return const SizedBox.shrink();
          if (sv.running) {
            final f = sv.fraction;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, value: f, color: lk.acc)),
                const SizedBox(width: 6),
                Text(f == null ? '' : '${(f * 100).floor()}%', style: ts(size: 12, c: tk.sec, tab: true)),
              ]),
            );
          }
          final bad = sv.prefs.lastError != null;
          return IconButton(
            tooltip: bad ? sv.prefs.lastError : sv.status(),
            icon: Icon(bad ? Icons.sync_problem : Icons.cloud_done_outlined, color: bad ? tk.danger : tk.faint),
            onPressed: () => sv.syncNow(manual: true),
          );
        },
      );
}

/// Pull down to sync.
Widget _pull(Widget child) => RefreshIndicator(
      color: lk.acc,
      onRefresh: () => SyncService.I.connected ? SyncService.I.syncNow(manual: true) : Future<void>.value(),
      child: child,
    );

/// One list (Today, Inbox, a project, a label, a filter).
class PhoneList extends StatefulWidget {
  const PhoneList({super.key, required this.listKey, this.root = false});
  final String listKey;
  final bool root;
  @override
  State<PhoneList> createState() => _PhoneListState();
}

class _PhoneListState extends State<PhoneList> {
  /// Headings folded shut (tap a heading to fold or unfold it).
  final Set<String> closed = {};
  String get listKey => widget.listKey;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Store.I, Settings.I]),
        builder: (context, _) {
          final v = Settings.I.view(listKey);
          final info = buildList(listKey, v);
          final count = info.groups.fold<int>(0, (n, g) => n + g.tasks.length);
          final items = <Widget>[];
          for (final g in info.groups) {
            if (g.tasks.isEmpty && info.groups.length > 1) continue;
            final shut = closed.contains(g.key);
            if (info.groups.length > 1 || g.title.isNotEmpty) {
              items.add(PhoneGroupHeader(g, closed: shut, onTap: () => setState(() => shut ? closed.remove(g.key) : closed.add(g.key))));
            }
            if (shut) continue;
            for (final t in g.tasks) {
              items.add(PhoneTaskTile(task: t, showProject: !listKey.startsWith('project:')));
            }
          }
          if (count == 0) items.add(const PhoneEmpty());
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PhoneTitle(listTitle(listKey), sub: '$count task${count == 1 ? '' : 's'}'),
            if (info.error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Text(info.error!, style: ts(c: tk.danger))),
            Expanded(child: _pull(ListView(padding: const EdgeInsets.only(bottom: 96), children: items))),
          ]);
        },
      );
}

class PhoneEmpty extends StatelessWidget {
  const PhoneEmpty({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 80),
        child: Column(children: [
          Icon(Icons.check_circle_outline, size: 48, color: tk.faint),
          const SizedBox(height: 10),
          Text('Nothing here', style: ts(c: tk.faint)),
        ]),
      );
}

class PhoneGroupHeader extends StatelessWidget {
  const PhoneGroupHeader(this.g, {super.key, this.closed = false, this.onTap});
  final Group g;
  final bool closed;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line))),
        child: Row(children: [
          if (onTap != null) ...[Icon(closed ? Icons.chevron_right : Icons.expand_more, size: 20, color: tk.faint), const SizedBox(width: 4)],
          Flexible(child: Text(g.title, style: ts(w: FontWeight.w700, c: g.overdue ? tk.danger : tk.text), overflow: TextOverflow.ellipsis)),
          if (g.sub != null) ...[const SizedBox(width: 6), Flexible(child: Text(g.sub!, style: ts(c: tk.faint), overflow: TextOverflow.ellipsis))],
          const SizedBox(width: 6),
          Text('${g.tasks.length}', style: ts(c: tk.faint, tab: true)),
        ]),
      ),
      );
}

/// A task: tap to open, tap the circle to complete, swipe right to complete.
class PhoneTaskTile extends StatelessWidget {
  const PhoneTaskTile({super.key, required this.task, this.showProject = true});
  final Task task;
  final bool showProject;
  @override
  Widget build(BuildContext context) {
    final t = task;
    return Dismissible(
      key: ValueKey('swipe-${t.id}'),
      direction: t.done ? DismissDirection.none : DismissDirection.startToEnd,
      background: Container(
        color: lk.acc.withValues(alpha: 0.85),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        child: Icon(Icons.check, color: onAccent),
      ),
      confirmDismiss: (_) async {
        toggleDone(t);
        // The list redraws without it (or with the next repeat).
        return false;
      },
      child: InkWell(
        onTap: () => openPhoneTask(context, t.id),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line.withValues(alpha: 0.6)))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 1, right: 12),
              child: TickCircle(done: t.done, priority: t.priority, size: 20, recurring: t.due?.recurring ?? false, onTap: () => toggleDone(t)),
            ),
            Expanded(child: TaskSummary(task: t, compact: true, showProject: showProject, maxLines: 3)),
          ]),
        ),
      ),
    );
  }
}

/// A task's full details, as on the PC.
class PhoneTaskPage extends StatelessWidget {
  const PhoneTaskPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: tk.panel,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: Store.I,
            builder: (context, _) {
              final t = Store.I.task(id);
              if (t == null || t.deleted) {
                return Column(children: [
                  const PhoneTitle('Task'),
                  Padding(padding: const EdgeInsets.all(24), child: Text('This task was deleted.', style: ts(c: tk.faint))),
                ]);
              }
              return TaskDetail(id: id, onClose: () => Navigator.of(context).maybePop());
            },
          ),
        ),
      );
}

/// Upcoming: overdue, then each day with something on it.
class PhoneUpcoming extends StatelessWidget {
  const PhoneUpcoming({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Store.I, Settings.I]),
        builder: (context, _) {
          final today = Day.today();
          final days = Settings.I.upcomingDays;
          final open = Store.I.openTasks.where((t) => t.due != null).toList();
          final overdue = open.where((t) => t.due!.date.isBefore(today)).toList()..sort((a, b) => a.due!.date.compareTo(b.due!.date));
          final items = <Widget>[];
          if (overdue.isNotEmpty) {
            items.add(PhoneGroupHeader(Group('overdue', 'Overdue', overdue: true)..tasks.addAll(overdue)));
            items.addAll(overdue.map((t) => PhoneTaskTile(task: t)));
          }
          final pays = contractDates(today, today.add(days));
          for (var i = 0; i < days; i++) {
            final d = today.add(i);
            final list = open.where((t) => t.due!.date == d).toList()
              ..sort((a, b) {
                final c = (a.due!.time ?? '99').compareTo(b.due!.time ?? '99');
                return c != 0 ? c : a.priority.compareTo(b.priority);
              });
            final dayPays = pays.where((c) => c.day == d).toList();
            if (list.isEmpty && dayPays.isEmpty && i > 1) continue;
            final g = Group('d$d', fullDayLabel(d), sub: dayLabel(d), day: d)..tasks.addAll(list);
            items.add(PhoneGroupHeader(g));
            for (final c in dayPays) {
              items.add(Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 16, 10),
                child: Row(children: [
                  Icon(Icons.receipt_long_outlined, size: 18, color: tk.sec),
                  const SizedBox(width: 12),
                  Expanded(child: Text(c.label, style: ts(c: tk.sec))),
                ]),
              ));
            }
            items.addAll(list.map((t) => PhoneTaskTile(task: t)));
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PhoneTitle('Upcoming', sub: 'Next $days days'),
            Expanded(child: _pull(ListView(padding: const EdgeInsets.only(bottom: 96), children: items))),
          ]);
        },
      );
}

/// Every list, project, label and filter, plus payments and settings.
class PhoneBrowse extends StatelessWidget {
  const PhoneBrowse({super.key});

  Widget _row(BuildContext context, IconData icon, Color color, String name, {int? count, VoidCallback? onTap, int depth = 0}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18.0 + depth * 18, 7, 18, 7),
          child: Row(children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 14),
            Expanded(child: Text(name, style: ts(size: 15), overflow: TextOverflow.ellipsis)),
            if (count != null && count > 0) Text('$count', style: ts(c: tk.faint, tab: true)),
          ]),
        ),
      );

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 4),
        child: Text(t, style: ts(size: 12, w: FontWeight.w700, c: tk.faint)),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final s = Store.I;
          final rows = <Widget>[
            _row(context, Icons.inbox_outlined, const Color(0xFF4C8DFF), 'Inbox', count: countFor('inbox'), onTap: () => openPhoneList(context, 'inbox')),
            _row(context, Icons.view_list_outlined, const Color(0xFF38BDF8), 'All tasks', count: countFor('all'), onTap: () => openPhoneList(context, 'all')),
            _row(context, Icons.check_circle_outline, tk.sec, 'Completed', onTap: () => openPhoneList(context, 'completed')),
            _row(context, Icons.receipt_long_outlined, tk.sec, 'Payments & contracts', onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => Scaffold(backgroundColor: tk.ground, body: const SafeArea(child: ContractsPage()))))),
            _row(context, Icons.history, tk.sec, 'History', onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => Scaffold(backgroundColor: tk.ground, body: const SafeArea(child: HistoryPage()))))),
          ];
          final favs = [
            ...s.projects.where((p) => p.favorite && !p.inbox && !p.archived).map((p) => ('project:${p.id}', p.name, Icons.tag, recColor(p.color))),
            ...s.labels.where((l) => l.favorite).map((l) => ('label:${l.name}', l.name, Icons.label_outline, recColor(l.color))),
            ...s.filters.where((f) => f.favorite).map((f) => ('filter:${f.id}', f.name, Icons.filter_alt_outlined, recColor(f.color))),
          ];
          if (favs.isNotEmpty) {
            rows.add(_head('FAVOURITES'));
            for (final f in favs) {
              rows.add(_row(context, f.$3, f.$4, f.$2, count: countFor(f.$1), onTap: () => openPhoneList(context, f.$1)));
            }
          }
          rows.add(_head('PROJECTS'));
          void addProjects(String? parent, int depth) {
            for (final p in s.childProjects(parent)) {
              rows.add(_row(context, Icons.tag, recColor(p.color), p.name, count: countFor('project:${p.id}'), depth: depth, onTap: () => openPhoneList(context, 'project:${p.id}')));
              addProjects(p.id, depth + 1);
            }
          }

          addProjects(null, 0);
          final labels = s.labels.toList()..sort((a, b) => a.order.compareTo(b.order));
          if (labels.isNotEmpty) {
            rows.add(_head('LABELS'));
            for (final l in labels) {
              rows.add(_row(context, Icons.label_outline, recColor(l.color), l.name, count: countFor('label:${l.name}'), onTap: () => openPhoneList(context, 'label:${l.name}')));
            }
          }
          final filters = s.filters.toList()..sort((a, b) => a.order.compareTo(b.order));
          if (filters.isNotEmpty) {
            rows.add(_head('FILTERS'));
            for (final f in filters) {
              rows.add(_row(context, Icons.filter_alt_outlined, recColor(f.color), f.name, onTap: () => openPhoneList(context, 'filter:${f.id}')));
            }
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const PhoneTitle('Browse'),
            Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 96), children: rows)),
          ]);
        },
      );
}

/// Search every task by its words (or a filter query like "p1 & today").
class PhoneSearch extends StatefulWidget {
  const PhoneSearch({super.key});
  @override
  State<PhoneSearch> createState() => _PhoneSearchState();
}

class _PhoneSearchState extends State<PhoneSearch> {
  final q = TextEditingController();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Store.I,
        builder: (context, _) {
          final text = q.text.trim();
          final info = text.isEmpty ? null : buildList('search:$text', Settings.I.view('search'));
          final tasks = info == null ? <Task>[] : [for (final g in info.groups) ...g.tasks];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const PhoneTitle('Search'),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Field(controller: q, hint: 'Search tasks', icon: Icons.search, onChanged: (_) => setState(() {})),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
                if (text.isNotEmpty && tasks.isEmpty) const PhoneEmpty(),
                for (final t in tasks.take(300)) PhoneTaskTile(task: t),
              ]),
            ),
          ]);
        },
      );
}

/// Phone settings: sync, the look, and where things are.
class PhoneSettings extends StatelessWidget {
  const PhoneSettings({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: tk.ground,
        body: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([SyncService.I, Settings.I, Look.I, AppUpdater.I]),
            builder: (context, _) {
              final sv = SyncService.I;
              final u = AppUpdater.I;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const PhoneTitle('Settings'),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
                    SettingsGroup([
                      SettingsRow(
                        icon: sv.connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                        title: 'Sync with your PC',
                        sub: sv.connected ? (sv.prefs.account ?? 'Connected') : 'Not connected',
                        onTap: () => openPhoneSyncSettings(context),
                      ),
                      SettingsRow(
                        icon: Icons.notifications_outlined,
                        title: 'Reminders',
                        sub: Settings.I.notifications ? 'Notifications on' : 'Notifications off',
                        onTap: () => _openReminders(context),
                      ),
                      SettingsRow(
                        icon: Icons.palette_outlined,
                        title: 'Appearance',
                        sub: '${Look.I.cur.name} · ${Look.I.cur.font} ${Look.I.cur.fontSize.round()}',
                        onTap: () => _openAppearance(context),
                      ),
                      SettingsRow(
                        icon: Icons.info_outline,
                        title: 'About and updates',
                        sub: u.available ? 'Docket ${u.latest!.version} is out' : 'Docket ${u.cfg.current}',
                        badge: u.available,
                        onTap: () => openSettingsPage(context, 'About', (_) => [const SettingsCard([UpdateBox()])]),
                      ),
                    ]),
                  ]),
                ),
              ]);
            },
          ),
        ),
      );

  void _openReminders(BuildContext context) => openSettingsPage(context, 'Reminders', (_) => [
        SettingsCard([
          Row(children: [
            Expanded(child: Text('Notifications on this phone', style: ts())),
            Switch(value: Settings.I.notifications, onChanged: (v) {
              Settings.I.notifications = v;
              Settings.I.save();
              phoneRemindersChanged();
            }),
          ]),
          Text('Reminders and payment alerts show even when Docket is closed.', style: ts(size: 12, c: tk.faint)),
        ]),
      ]);

  void _openAppearance(BuildContext context) => openSettingsPage(context, 'Appearance', (ctx) {
        final cur = Look.I.cur;
        void part(String title, String id) => openSettingsPage(ctx, title, (_) => [LookPage(embedded: true, part: id)]);
        return [
          SettingsGroup([
            SettingsRow(icon: Icons.style_outlined, title: 'Themes', sub: cur.name, onTap: () => part('Themes', 'themes')),
            SettingsRow(icon: Icons.format_color_fill_outlined, title: 'Colours', sub: 'Background, accent, outline', onTap: () => part('Colours', 'colours')),
            SettingsRow(icon: Icons.text_fields, title: 'Font and text size', sub: '${cur.font} · ${cur.fontSize.round()}', onTap: () => part('Font', 'font')),
            SettingsRow(icon: Icons.rounded_corner, title: 'Shape and spacing', sub: 'Corners, heights, buttons', onTap: () => part('Shape', 'shape')),
          ]),
        ];
      });
}

/// Opens Settings › Sync with your PC.
void openPhoneSyncSettings(BuildContext context) => openSettingsPage(context, 'Sync', (_) => const [_PhoneSync()]);

/// One Settings page on the phone, rebuilt whenever what it shows changes.
void openSettingsPage(BuildContext context, String title, List<Widget> Function(BuildContext) children) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (ctx) => Scaffold(
      backgroundColor: tk.ground,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([SyncService.I, Settings.I, Look.I, AppUpdater.I]),
          builder: (ctx, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PhoneTitle(title),
            Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: children(ctx))),
          ]),
        ),
      ),
    ),
  ));
}

/// Settings rows in one rounded box.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup(this.rows, {super.key});
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: tk.line)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: tk.line, indent: 56),
            rows[i],
          ],
        ]),
      );
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({super.key, required this.icon, required this.title, required this.sub, required this.onTap, this.badge = false});
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  final bool badge;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          child: Row(children: [
            Badge(isLabelVisible: badge, smallSize: 9, backgroundColor: lk.acc, child: Icon(icon, size: 24, color: tk.sec)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: ts(size: 16, w: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(sub, style: ts(c: badge ? lk.acc : tk.faint), maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
            Icon(Icons.chevron_right, color: tk.faint),
          ]),
        ),
      );
}

/// A box of settings on a Settings page.
class SettingsCard extends StatelessWidget {
  const SettingsCard(this.children, {super.key, this.title});
  final String? title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: tk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) ...[Text(title!, style: ts(size: 16, w: FontWeight.w700)), const SizedBox(height: 10)],
          ...children,
        ]),
      );
}

class _PhoneSync extends StatefulWidget {
  const _PhoneSync();
  @override
  State<_PhoneSync> createState() => _PhoneSyncState();
}

class _PhoneSyncState extends State<_PhoneSync> {
  bool connecting = false;
  final gid = TextEditingController(text: SyncService.I.prefs.clientId);
  final gsecret = TextEditingController(text: SyncService.I.prefs.clientSecret);

  @override
  Widget build(BuildContext context) {
    final sv = SyncService.I;
    final pr = sv.prefs;
    return SettingsCard([
      Text('Docket keeps this phone and your PC the same through your Google Drive. Only Docket\'s own hidden folder is used.', style: ts(c: tk.sec)),
      const SizedBox(height: 12),
      Row(children: [
        Icon(sv.connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, color: sv.connected ? lk.acc : tk.faint),
        const SizedBox(width: 10),
        Expanded(child: Text(sv.connected ? '${pr.account ?? 'Connected'}\n${sv.status()}' : 'Not connected', style: ts(w: FontWeight.w600))),
      ]),
      if (sv.running) ...[const SizedBox(height: 10), const SyncProgress()],
      if (pr.lastError != null) ...[const SizedBox(height: 8), Text(pr.lastError!, style: ts(c: tk.danger))],
      if (!GoogleClient.builtIn && !sv.connected) ...[
        const SizedBox(height: 10),
        Field(controller: gid, hint: 'Google client ID', mono: true),
        const SizedBox(height: 6),
        Field(controller: gsecret, hint: 'Client secret', mono: true),
      ],
      const SizedBox(height: 12),
      if (sv.connected)
        Wrap(spacing: 8, runSpacing: 8, children: [
          Btn.primary('Sync now', icon: Icons.sync, onTap: sv.running ? null : () => sv.syncNow(manual: true)),
          Btn('Disconnect', onTap: sv.disconnect),
        ])
      else
        Btn.primary(connecting ? 'Finish signing in in the browser…' : 'Connect Google Drive', icon: Icons.cloud_outlined, onTap: connecting ? null : () async {
          if (!GoogleClient.builtIn) {
            pr.clientId = gid.text.trim();
            pr.clientSecret = gsecret.text.trim();
            sv.save();
          }
          setState(() => connecting = true);
          try {
            await sv.connect();
            toast('Connected. Getting your tasks…');
          } catch (e) {
            toast('$e', ToastKind.error);
          } finally {
            if (mounted) setState(() => connecting = false);
          }
        }),
    ]);
  }
}

/// Set by main.dart: the version, and what to do when reminders change.
String Function() phoneVersion = () => 'dev';
void Function() phoneRemindersChanged = () {};

/// Ticks when the day changes so "Today" moves on.
class DayTicker {
  static Timer? _t;
  static void start() {
    _t?.cancel();
    var day = Day.today();
    _t = Timer.periodic(const Duration(minutes: 1), (_) {
      final now = Day.today();
      if (now != day) {
        day = now;
        Store.I.refresh();
      }
    });
  }
}
