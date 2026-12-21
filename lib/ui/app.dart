// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:window_manager/window_manager.dart';

import '../core/jobs.dart';
import '../core/log.dart';
import '../core/model.dart';
import '../core/platform.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../core/sync_service.dart';
import 'calendar_page.dart';
import 'common.dart';
import 'update_ui.dart' show UpdateChip;
import 'contracts_page.dart';
import 'history_page.dart';
import 'look.dart';
import 'lists.dart';
import 'look_page.dart';
import 'quick_add.dart';
import 'settings_page.dart';
import 'stats_page.dart';
import 'tasks_page.dart';
import 'widgets.dart';

enum PageId { tasks, calendar, payments, history, stats, look, settings }

/// Where the app is: which screen, which list, which task is open.
class Nav extends ChangeNotifier {
  Nav._();
  static final Nav I = Nav._();

  PageId page = PageId.tasks;

  /// The list shown on the Tasks screen: 'inbox', 'today', 'upcoming',
  /// 'project:<id>', 'label:<name>', 'filter:<id>', 'search:<text>', 'completed'.
  String list = 'today';

  /// The task open in the side panel.
  String? task;

  /// The side panel takes the whole page.
  bool taskWide = false;

  /// Tasks ticked for a bulk action.
  final Set<String> ticked = {};
  String? lastTicked;

  bool railHidden = false;
  bool panelsHidden = false;
  bool logOpen = false;
  bool keysOpen = false;
  DateTime _keysAt = DateTime(0);
  bool fullScreen = false;
  final FocusNode searchFocus = FocusNode();
  String search = '';

  /// Keys for the screen that's open (the calendar's D W N ← →), set by that screen.
  bool Function(LogicalKeyboardKey k)? pageKeys;

  /// The task list currently shown (for ↑ ↓ and range ticking), set by the list.
  List<String> visibleTasks = [];

  final List<(PageId, String, String?)> _back = [];
  final List<(PageId, String, String?)> _forward = [];
  (PageId, String, String?) get _here => (page, list, task);

  void _remember() {
    if (_back.isNotEmpty && _back.last == _here) return;
    _back.add(_here);
    if (_back.length > 100) _back.removeAt(0);
    _forward.clear();
  }

  void _restore((PageId, String, String?) s) {
    page = s.$1;
    list = s.$2;
    task = s.$3;
    notifyListeners();
  }

  void back() {
    if (_back.isEmpty) return;
    _forward.add(_here);
    _restore(_back.removeLast());
  }

  void forward() {
    if (_forward.isEmpty) return;
    _back.add(_here);
    _restore(_forward.removeLast());
  }

  /// On the phone, pages open on top of each other instead (set by the phone app).
  void Function(String id)? phoneTask;
  void Function(String key)? phoneList;
  void Function(PageId p)? phonePage;

  void go(PageId p) {
    if (phonePage != null) return phonePage!(p);
    if (p == page) return;
    _remember();
    page = p;
    if (p != PageId.tasks && p != PageId.calendar && p != PageId.history) task = null;
    notifyListeners();
  }

  void openList(String key) {
    if (phoneList != null) return phoneList!(key);
    _remember();
    page = PageId.tasks;
    list = key;
    ticked.clear();
    notifyListeners();
  }

  void openTask(String? id, {bool wide = false}) {
    if (phoneTask != null && id != null) return phoneTask!(id);
    if (task != id) _remember();
    task = id;
    taskWide = wide && id != null;
    notifyListeners();
  }

  void closeTask() {
    if (task == null) return;
    _remember();
    task = null;
    taskWide = false;
    notifyListeners();
  }

  void tick(String id, {bool range = false}) {
    if (range && lastTicked != null) {
      final a = visibleTasks.indexOf(lastTicked!), b = visibleTasks.indexOf(id);
      if (a >= 0 && b >= 0) {
        for (var i = a < b ? a : b; i <= (a < b ? b : a); i++) {
          ticked.add(visibleTasks[i]);
        }
        notifyListeners();
        return;
      }
    }
    if (!ticked.remove(id)) ticked.add(id);
    lastTicked = id;
    notifyListeners();
  }

  void clearTicks() {
    ticked.clear();
    notifyListeners();
  }

  void toggle(String what) {
    switch (what) {
      case 'rail':
        railHidden = !railHidden;
        Settings.I.railHidden = railHidden;
        Settings.I.save();
      case 'panels':
        panelsHidden = !panelsHidden;
      case 'log':
        logOpen = !logOpen;
      case 'keys':
        final now = DateTime.now();
        if (now.difference(_keysAt) < const Duration(milliseconds: 150)) return;
        _keysAt = now;
        keysOpen = !keysOpen;
    }
    notifyListeners();
  }

  Future<void> toggleFullScreen() async {
    fullScreen = !fullScreen;
    try {
      if (isDesktop) await windowManager.setFullScreen(fullScreen);
    } catch (_) {}
    notifyListeners();
  }

  void changed() => notifyListeners();

  String get screenName => switch (page) {
        PageId.tasks => listTitle(list),
        PageId.calendar => 'Calendar',
        PageId.payments => 'Payments & contracts',
        PageId.history => 'History',
        PageId.stats => 'Productivity',
        PageId.look => 'Appearance',
        PageId.settings => 'Settings',
      };
}

/// A list's name for headings and the title bar.
String listTitle(String key) {
  if (key == 'inbox') return 'Inbox';
  if (key == 'today') return 'Today';
  if (key == 'upcoming') return 'Upcoming';
  if (key == 'all') return 'All tasks';
  if (key.startsWith('section:')) {
    final sec = Store.I.section(key.substring(8));
    return sec == null ? 'Section' : '${Store.I.project(sec.project)?.name ?? ''} / ${sec.name}';
  }
  if (key == 'completed') return 'Completed';
  if (key.startsWith('project:')) return Store.I.project(key.substring(8))?.name ?? 'Project';
  if (key.startsWith('label:')) return '@${key.substring(6)}';
  if (key.startsWith('filter:')) return (Store.I.get(T.filter, key.substring(7)) as Filter?)?.name ?? 'Filter';
  if (key.startsWith('search:')) return 'Search: ${key.substring(7)}';
  return key;
}

final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

class DocketApp extends StatelessWidget {
  const DocketApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Look.I,
      builder: (_, _) => MaterialApp(
        navigatorKey: navKey,
        debugShowCheckedModeBanner: false,
        title: 'Docket',
        theme: Look.I.themeData(),
        builder: (context, child) => ListenableBuilder(
          listenable: Nav.I,
          builder: (_, _) => Stack(
            children: [
              Positioned.fill(child: child ?? const SizedBox()),
              if (Nav.I.keysOpen) const KeysPopup(),
            ],
          ),
        ),
        home: const Shell(),
      ),
    );
  }
}

bool get typingInField {
  final f = FocusManager.instance.primaryFocus;
  final ctx = f?.context;
  if (ctx == null) return false;
  return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final FocusNode _focus = FocusNode(debugLabel: 'shell');
  bool _gPressed = false;

  @override
  void initState() {
    super.initState();
    Nav.I.railHidden = Settings.I.railHidden;
    AppLog.I.addListener(_onLog);
    HardwareKeyboard.instance.addHandler(_globalKey);
  }

  /// Keys that work everywhere, over dialogs too.
  bool _globalKey(KeyEvent e) {
    if (e is! KeyDownEvent) return Nav.I.keysOpen;
    final k = e.logicalKey;
    final kb = HardwareKeyboard.instance;
    if (Nav.I.keysOpen) {
      if (k == LogicalKeyboardKey.keyK || k == LogicalKeyboardKey.escape) Nav.I.toggle('keys');
      return true;
    }
    if (k == LogicalKeyboardKey.keyW && kb.isControlPressed && isDesktop) {
      windowManager.close();
      return true;
    }
    if (k == LogicalKeyboardKey.keyK && !typingInField && !kb.isControlPressed && !kb.isAltPressed && !kb.isMetaPressed) {
      Nav.I.toggle('keys');
      return true;
    }
    // A dialog or pop-up is open: its own keys (Enter, Esc) come first.
    if (navKey.currentState?.canPop() ?? false) return false;
    if (kb.isAltPressed || kb.isMetaPressed) return false;
    return _onKey(e);
  }

  int _seenErrors = 0;
  void _onLog() {
    if (AppLog.I.errorCount > _seenErrors) {
      _seenErrors = AppLog.I.errorCount;
      if (!Nav.I.logOpen) {
        Nav.I.logOpen = true;
        Nav.I.changed();
      }
    }
  }

  @override
  void dispose() {
    AppLog.I.removeListener(_onLog);
    HardwareKeyboard.instance.removeHandler(_globalKey);
    super.dispose();
  }

  void _undo() {
    final what = Store.I.undo();
    if (what == null) {
      toast('Nothing to undo', ToastKind.info);
    } else {
      toast(what);
    }
  }

  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final k = e.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final nav = Nav.I;
    if (k == LogicalKeyboardKey.escape) {
      if (nav.keysOpen) {
        nav.toggle('keys');
      } else if (typingInField) {
        // The box gets the Esc first (a task editor closes on it); then it lets go of the keyboard.
        WidgetsBinding.instance.addPostFrameCallback((_) => FocusManager.instance.primaryFocus?.unfocus());
        return false;
      } else if (nav.ticked.isNotEmpty) {
        nav.clearTicks();
      } else if (nav.task != null) {
        nav.closeTask();
      } else if (nav.panelsHidden) {
        nav.toggle('panels');
      } else if (nav.fullScreen) {
        nav.toggleFullScreen();
      } else if (nav.logOpen) {
        nav.toggle('log');
      } else {
        return false;
      }
      return true;
    }
    if (k == LogicalKeyboardKey.f11) {
      nav.toggleFullScreen();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyF) {
      _focusSearch();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyZ && !typingInField) {
      _undo();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyA && !typingInField && nav.page == PageId.tasks) {
      nav.ticked.addAll(nav.visibleTasks);
      nav.changed();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyD && !typingInField && nav.task != null) {
      return taskKeys(context, k);
    }
    if (typingInField || ctrl) return false;
    if (nav.pageKeys != null && nav.pageKeys!(k)) return true;
    // "G then a letter" goes to a list, as in Todoist.
    if (_gPressed) {
      _gPressed = false;
      switch (k) {
        case LogicalKeyboardKey.keyI:
          nav.openList('inbox');
        case LogicalKeyboardKey.keyT:
          nav.openList('today');
        case LogicalKeyboardKey.keyU:
          nav.openList('upcoming');
        case LogicalKeyboardKey.keyC:
          nav.go(PageId.calendar);
        case LogicalKeyboardKey.keyP:
          nav.go(PageId.payments);
        case LogicalKeyboardKey.keyH:
          nav.go(PageId.history);
        case LogicalKeyboardKey.keyS:
          nav.go(PageId.stats);
        default:
          return false;
      }
      return true;
    }
    switch (k) {
      case LogicalKeyboardKey.keyG:
        _gPressed = true;
        Future<void>.delayed(const Duration(seconds: 2), () => _gPressed = false);
      case LogicalKeyboardKey.keyQ:
        showQuickAdd(context);
      case LogicalKeyboardKey.slash:
        _focusSearch();
      case LogicalKeyboardKey.keyF:
        nav.toggleFullScreen();
      case LogicalKeyboardKey.keyH:
        nav.toggle('panels');
      case LogicalKeyboardKey.keyL:
        nav.toggle('log');
      case LogicalKeyboardKey.keyM:
        nav.toggle('rail');
      case LogicalKeyboardKey.keyS:
        nav.go(PageId.settings);
      default:
        if (nav.page == PageId.tasks || (nav.task != null && nav.page != PageId.payments)) {
          return taskKeys(context, k);
        }
        return false;
    }
    return true;
  }

  void _focusSearch() {
    final nav = Nav.I;
    if (nav.page != PageId.tasks) nav.go(PageId.tasks);
    if (nav.railHidden) nav.toggle('rail');
    WidgetsBinding.instance.addPostFrameCallback((_) => nav.searchFocus.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      child: Listener(
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) Nav.I.back();
          if (e.buttons & kForwardMouseButton != 0) Nav.I.forward();
        },
        child: ListenableBuilder(
          listenable: Nav.I,
          builder: (context, _) {
            final nav = Nav.I;
            return Scaffold(
              backgroundColor: tk.ground,
              body: Stack(
                children: [
                  Column(
                    children: [
                      if (!nav.fullScreen) const TitleBar(),
                      Expanded(
                        child: Row(
                          children: [
                            if (!nav.railHidden && !nav.panelsHidden) ...[const Rail(), Container(width: 1, color: tk.line)],
                            Expanded(child: _content(nav)),
                          ],
                        ),
                      ),
                      if (!nav.panelsHidden) const StatusBar(),
                    ],
                  ),
                  if (nav.logOpen) const Positioned(left: 0, right: 0, bottom: 36, child: LogDrawer()),
                  const ToastLayer(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _content(Nav nav) => switch (nav.page) {
        PageId.tasks => const TasksPage(),
        PageId.calendar => const CalendarPage(),
        PageId.payments => const ContractsPage(),
        PageId.history => const HistoryPage(),
        PageId.stats => const StatsPage(),
        PageId.look => const LookPage(),
        PageId.settings => const SettingsPage(),
      };
}

// ---------------- title bar ----------------

class TitleBar extends StatelessWidget {
  const TitleBar({super.key});
  @override
  Widget build(BuildContext context) {
    final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final bar = Container(
      height: 32,
      decoration: BoxDecoration(color: tk.ground, border: Border(bottom: BorderSide(color: tk.line))),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Text('Docket', style: ts(size: 12, w: FontWeight.w600)),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([Nav.I, Store.I]),
              builder: (_, _) => Text('  ·  ${Nav.I.screenName}', style: ts(size: 12, c: tk.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          const StatusPills(),
          if (desktop) const WindowButtons(),
        ],
      ),
    );
    if (!desktop) return bar;
    return GestureDetector(
      onDoubleTap: () async {
        if (await windowManager.isMaximized()) {
          windowManager.unmaximize();
        } else {
          windowManager.maximize();
        }
      },
      child: DragToMoveArea(child: bar),
    );
  }
}

class WindowButtons extends StatefulWidget {
  const WindowButtons({super.key});
  @override
  State<WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<WindowButtons> with WindowListener {
  bool maxed = false;
  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((v) => mounted ? setState(() => maxed = v) : null);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => maxed = true);
  @override
  void onWindowUnmaximize() => setState(() => maxed = false);

  Widget _b(IconData icon, VoidCallback onTap, {bool close = false}) => Hoverable(
        builder: (h) => GestureDetector(
          onTap: onTap,
          child: Container(
            width: 46,
            height: 31,
            color: h ? (close ? const Color(0xFFE81123) : tk.raised2) : Colors.transparent,
            child: Icon(icon, size: 18 * sc, color: h && close ? Colors.white : tk.sec),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(
        children: [
          _b(Icons.remove, () => windowManager.minimize()),
          _b(maxed ? Icons.filter_none : Icons.crop_square, () => maxed ? windowManager.unmaximize() : windowManager.maximize()),
          _b(Icons.close, () => windowManager.close(), close: true),
        ],
      );
}

class StatusPills extends StatelessWidget {
  const StatusPills({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Jobs.I,
      builder: (_, _) {
        final j = Jobs.I.current;
        if (j == null) return const SizedBox();
        final f = j.fraction;
        final count = Jobs.I.queue.length;
        return GestureDetector(
          onTap: () => Nav.I.toggle('log'),
          child: Container(
            height: 22,
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: lk.tint(tk.raised, 0.2), borderRadius: BorderRadius.circular(11)),
            child: Row(
              children: [
                Icon(Icons.circle, size: 7 * sc, color: j.stalled ? tk.warn : lk.acc),
                const SizedBox(width: 6),
                Text(
                  '${j.name}${f != null ? ' · ${(f * 100).floor()}%' : ''}${count > 0 ? ' · $count more queued' : ''}',
                  style: ts(size: 11.5, w: FontWeight.w600, tab: true),
                ),
                const SizedBox(width: 8),
                SizedBox(width: 40, child: Progress(value: f, height: 4)),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------- rail ----------------

class Rail extends StatelessWidget {
  const Rail({super.key});
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: Listenable.merge([Nav.I, Store.I]), builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final nav = Nav.I;
    // Icon and name side by side; a count or a dot on the right.
    Widget item(IconData icon, String label, bool active, VoidCallback onTap, {int? badge, bool dot = false}) => Hoverable(
          builder: (h) => GestureDetector(
            onTap: onTap,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                height: 36 * sc,
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active ? tk.raised : (h ? tk.raised.withValues(alpha: 0.5) : null),
                  borderRadius: BorderRadius.circular(lk.rControl + 2),
                ),
                child: Row(children: [
                  Icon(icon, size: 20 * sc, color: active ? lk.acc : tk.sec),
                  const SizedBox(width: 12),
                  Expanded(child: Text(label, style: ts(size: 14, c: active ? tk.text : tk.sec, w: active ? FontWeight.w600 : null), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (badge != null && badge > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: lk.acc, borderRadius: BorderRadius.circular(9)),
                      child: Text('$badge', style: ts(size: 11, w: FontWeight.w700, c: lk.onAcc, tab: true)),
                    ),
                  if (dot) Dot(lk.acc, size: 7 * sc),
                ]),
              ),
            ),
          ),
        );
    final todayCount = todayBadge();
    return Container(
      width: 176 * sc,
      color: tk.rail,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 14),
            child: Row(children: [
              DocketLogo(size: 34 * sc),
              const SizedBox(width: 10),
              Text('Docket', style: ts(size: 16, w: FontWeight.w700)),
            ]),
          ),
          item(Icons.check_circle_outline, 'Tasks', nav.page == PageId.tasks, () => nav.go(PageId.tasks), badge: todayCount),
          item(Icons.calendar_month_outlined, 'Calendar', nav.page == PageId.calendar, () => nav.go(PageId.calendar)),
          item(Icons.receipt_long_outlined, 'Payments', nav.page == PageId.payments, () => nav.go(PageId.payments), dot: paymentsAttention()),
          item(Icons.history, 'History', nav.page == PageId.history, () => nav.go(PageId.history)),
          item(Icons.insights_outlined, 'Progress', nav.page == PageId.stats, () => nav.go(PageId.stats)),
          const Spacer(),
          Container(height: 1, color: tk.line, margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6)),
          item(Icons.palette_outlined, 'Look', nav.page == PageId.look, () => nav.go(PageId.look)),
          item(Icons.settings_outlined, 'Settings', nav.page == PageId.settings, () => nav.go(PageId.settings)),
          item(Icons.keyboard_outlined, 'Keys', nav.keysOpen, () => nav.toggle('keys')),
          ListenableBuilder(listenable: AppLog.I, builder: (_, _) => item(Icons.notes, 'Log', nav.logOpen, () => nav.toggle('log'))),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ---------------- status bar ----------------

/// Sync state in the status bar; while syncing, a bar with %, time taken and time left.
class SyncChip extends StatelessWidget {
  const SyncChip({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SyncService.I,
        builder: (_, _) {
          final sv = SyncService.I;
          if (!sv.connected) return const SizedBox.shrink();
          if (sv.running) return const SizedBox(width: 360, child: SyncProgress(compact: true));
          final bad = sv.prefs.lastError != null;
          return Tooltip(
            message: bad ? sv.prefs.lastError! : (sv.prefs.lastResult.isEmpty ? 'Google Drive' : sv.prefs.lastResult),
            child: GestureDetector(
              onTap: () => sv.syncNow(manual: true),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(bad ? Icons.sync_problem : Icons.cloud_done_outlined, size: 15 * sc, color: bad ? tk.danger : tk.faint),
                const SizedBox(width: 6),
                Text(sv.status(), style: ts(c: bad ? tk.danger : tk.faint)),
              ]),
            ),
          );
        },
      );
}

/// Sync progress: bar, %, elapsed and time left.
class SyncProgress extends StatefulWidget {
  const SyncProgress({super.key, this.compact = false});
  final bool compact;
  @override
  State<SyncProgress> createState() => _SyncProgressState();
}

class _SyncProgressState extends State<SyncProgress> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sv = SyncService.I;
    final f = sv.fraction;
    final left = sv.timeLeft;
    final times = '${formatDuration(sv.elapsed)} gone${left == null ? '' : ' · ${formatDuration(left)} left'}';
    return Row(children: [
      Icon(Icons.sync, size: 15 * sc, color: lk.acc),
      const SizedBox(width: 6),
      if (!widget.compact) ...[Flexible(child: Text(sv.detail, style: ts(size: 12, c: tk.sec), overflow: TextOverflow.ellipsis)), const SizedBox(width: 8)],
      Expanded(child: Progress(value: f)),
      const SizedBox(width: 8),
      Text(f == null ? '…' : '${(f * 100).floor()}%', style: ts(tab: true, w: FontWeight.w600)),
      const SizedBox(width: 8),
      Text(times, style: ts(size: 12, c: tk.faint, tab: true)),
    ]);
  }
}

class StatusBar extends StatelessWidget {
  const StatusBar({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Jobs.I,
      builder: (_, _) {
        final j = Jobs.I.current;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Nav.I.toggle('log'),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: tk.panel, border: Border(top: BorderSide(color: tk.line))),
              child: j == null ? _idle() : _running(j),
            ),
          ),
        );
      },
    );
  }

  Widget _idle() => Row(
        children: [
          Text('Ready', style: ts(w: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              Jobs.I.lastResult.isEmpty ? 'Nothing running' : Jobs.I.lastResult,
              style: ts(c: Jobs.I.lastFailed ? tk.danger : tk.sec),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const UpdateChip(),
          const SyncChip(),
          const SizedBox(width: 14),
          ListenableBuilder(
            listenable: Store.I,
            builder: (_, _) {
              final open = Store.I.openTasks.length;
              return Text('$open open tasks', style: ts(c: tk.faint, tab: true));
            },
          ),
          const SizedBox(width: 10),
          Btn.ghost('Log', icon: Icons.notes, dense: true, onTap: () => Nav.I.toggle('log')),
        ],
      );

  Widget _running(Job j) {
    final f = j.fraction;
    final left = j.timeLeft;
    final queued = Jobs.I.queue.length;
    final stall = j.stalled;
    final stallFor = DateTime.now().difference(j.lastProgress).inSeconds;
    return Row(
      children: [
        Text(j.name, style: ts(w: FontWeight.w600)),
        const SizedBox(width: 8),
        Flexible(
          flex: 4,
          child: Text('${j.detail}${queued > 0 ? ' · $queued more queued' : ''}', style: ts(c: tk.sec, tab: true), overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 12),
        SizedBox(width: 180, child: Progress(value: f)),
        const SizedBox(width: 8),
        SizedBox(width: 38, child: Text(f == null ? '' : '${(f * 100).floor()}%', style: ts(tab: true, w: FontWeight.w600))),
        Flexible(
          flex: 3,
          child: Text(
            j.paused
                ? 'Paused · ${formatDuration(j.elapsed)} elapsed'
                : stall
                    ? 'No progress for $stallFor s · the log shows what is running · ${formatDuration(j.elapsed)} elapsed'
                    : '${formatDuration(j.elapsed)} elapsed · ${f == null ? 'size not known yet' : left == null ? 'working out time left…' : humanLeft(left)}',
            style: ts(c: stall ? tk.warn : tk.sec, tab: true),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        if (j.canPause) Btn.ghost(j.paused ? 'Resume' : 'Pause', dense: true, onTap: Jobs.I.togglePause),
        Btn.ghost('Stop', dense: true, icon: Icons.stop_circle_outlined, onTap: Jobs.I.stop),
        Btn.ghost('Log', dense: true, icon: Icons.notes, onTap: () => Nav.I.toggle('log')),
      ],
    );
  }
}

// ---------------- log drawer ----------------

class LogDrawer extends StatelessWidget {
  const LogDrawer({super.key});
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: tk.panel,
        border: Border(top: BorderSide(color: tk.line2)),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 12)],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 4),
            child: Row(
              children: [
                Text('Log', style: ts(w: FontWeight.w600)),
                const SizedBox(width: 8),
                Expanded(child: Text(AppLog.I.logDir ?? '', style: ts(c: tk.faint, size: 11.5, mono: true), overflow: TextOverflow.ellipsis)),
                Btn.ghost('Copy', dense: true, onTap: () {
                  Clipboard.setData(ClipboardData(text: AppLog.I.lines.join('\n')));
                  toast('Log copied');
                }),
                Btn.ghost('Clear', dense: true, onTap: AppLog.I.clear),
                Btn.ghost('Close', dense: true, onTap: () => Nav.I.toggle('log')),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: AppLog.I,
              builder: (_, _) {
                final lines = AppLog.I.lines;
                return Container(
                  color: tk.field,
                  child: ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    itemCount: lines.length,
                    itemBuilder: (_, i) {
                      final l = lines[lines.length - 1 - i];
                      return SelectableText(l,
                          style: ts(mono: true, size: 11.5, c: l.contains('ERROR') ? tk.danger : l.contains('WARN') ? tk.warn : tk.sec));
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- keyboard shortcuts popup ----------------

const keyGroups = <(String, List<(String, String)>)>[
  (
    'Anywhere',
    [
      ('K', 'Keyboard shortcuts'),
      ('Q', 'Quick add a task'),
      ('/', 'Search tasks'),
      ('Ctrl+F', 'Search tasks'),
      ('Ctrl+Z', 'Undo the last change'),
      ('G then I T U', 'Go to Inbox, Today, Upcoming'),
      ('G then C P H S', 'Calendar, Payments, History, Progress'),
      ('F, F11', 'Full screen'),
      ('H', 'Hide panels'),
      ('M', 'Show or hide the side menu'),
      ('L', 'Open or close the log'),
      ('S', 'Settings'),
      ('Ctrl+W', 'Close Docket'),
      ('Mouse ◀ ▶', 'Back / forward'),
      ('Esc', 'Close, innermost first'),
    ],
  ),
  (
    'Task lists',
    [
      ('↑ ↓', 'Select the previous / next task'),
      ('Enter', 'Open the selected task'),
      ('E', 'Complete the selected task'),
      ('1 2 3 4', 'Set priority'),
      ('T', 'Due today'),
      ('Y', 'Due tomorrow'),
      ('Delete', 'Delete (can be restored)'),
      ('Ctrl+D', 'Duplicate'),
      ('Click', 'Open a task'),
      ('Ctrl+click', 'Tick'),
      ('Shift+click', 'Tick a range'),
      ('Ctrl+A', 'Tick everything shown'),
      ('Drag', 'Reorder, or drop on a section, column or day'),
    ],
  ),
  (
    'Quick add',
    [
      ('tomorrow 5pm', 'Due date and time'),
      ('every mon', 'Repeats (every! counts from completion)'),
      ('#Project', 'Project'),
      ('/Section', 'Section'),
      ('@label', 'Label'),
      ('p1 … p4', 'Priority'),
      ('{dec 31}', 'Deadline'),
      ('for 30m', 'Duration'),
      ('!30m  !5pm', 'Reminder before / at a time'),
      ('Enter', 'Add'),
      ('Shift+Enter', 'Add and keep the box open'),
    ],
  ),
  (
    'Calendar',
    [
      ('D W N', 'Day, week or month'),
      ('← →', 'Previous / next'),
      ('Home', 'Today'),
      ('Double-click', 'Add a task at that time'),
      ('Drag', 'Move to another day or time'),
    ],
  ),
  ('Dialogs', [('Enter', 'Confirm'), ('Esc', 'Cancel')]),
];

class KeysPopup extends StatelessWidget {
  const KeysPopup({super.key});
  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Material(
        type: MaterialType.transparency,
        child: GestureDetector(
          onTap: () => Nav.I.toggle('keys'),
          child: Container(
            color: Colors.black54,
            alignment: Alignment.center,
            child: GestureDetector(
              onTap: () {},
              child: LayoutBuilder(
                builder: (context, c) {
                  final maxW = c.maxWidth - 48;
                  final maxH = c.maxHeight - 48;
                  final cols = (maxW / 340).floor().clamp(1, 4);
                  return ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: cols * 340.0 + 42, maxHeight: maxH),
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: tk.panel,
                        borderRadius: BorderRadius.circular(lk.rPanel),
                        border: Border.all(color: tk.line2),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Text('Keyboard shortcuts', style: ts(size: 15, w: FontWeight.w700)),
                            const SizedBox(width: 10),
                            Text('K or Esc closes', style: ts(size: 12, c: tk.faint)),
                          ]),
                          const SizedBox(height: 14),
                          Flexible(
                            child: SingleChildScrollView(
                              child: Wrap(
                                runSpacing: 16,
                                children: [
                                  for (final g in keyGroups)
                                    Container(
                                      width: 340,
                                      padding: const EdgeInsets.only(right: 16),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(g.$1, style: ts(size: 12, c: tk.sec, w: FontWeight.w600)),
                                          const SizedBox(height: 6),
                                          for (final k in g.$2)
                                            Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 2),
                                              child: Row(children: [
                                                SizedBox(
                                                  width: 128,
                                                  child: Align(
                                                    alignment: Alignment.centerLeft,
                                                    child: Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                      decoration: BoxDecoration(
                                                          color: tk.raised, borderRadius: BorderRadius.circular(4), border: Border.all(color: tk.line2)),
                                                      child: Text(k.$1, style: ts(mono: true, size: 11.5)),
                                                    ),
                                                  ),
                                                ),
                                                Expanded(child: Text(k.$2, style: ts(c: tk.sec))),
                                              ]),
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
