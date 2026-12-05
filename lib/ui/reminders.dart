import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';

import '../core/dates.dart';
import '../core/log.dart';
import '../core/model.dart';
import 'app.dart';
import 'common.dart';
import 'lists.dart';

/// One reminder that's due to pop up.
class Due1 {
  Due1(this.key, this.at, this.title, this.body, {this.task, this.contract});
  final String key;
  final DateTime at;
  final String title, body;
  final String? task, contract;
}

/// Checks every 20 seconds for reminders that are due and shows them as
/// Windows notifications (and in the window). Each one shows once; ones
/// missed while Docket was closed show if they're less than a day old.
class Reminders {
  Reminders._();
  static final Reminders I = Reminders._();

  Timer? _t;
  final Set<String> _fired = {};
  bool _ready = false;

  Future<void> start() async {
    try {
      final raw = st.meta('reminders.fired');
      if (raw != null) _fired.addAll((jsonDecode(raw) as List).cast<String>());
    } catch (_) {}
    if (Platform.isWindows) {
      try {
        await localNotifier.setup(appName: 'Docket', shortcutPolicy: ShortcutPolicy.requireCreate);
        _ready = true;
      } catch (e) {
        AppLog.I.warn('Windows notifications couldn\'t be set up: $e');
      }
    }
    _t = Timer.periodic(const Duration(seconds: 20), (_) => check());
    check();
  }

  void stop() => _t?.cancel();

  /// Everything that should pop up between [from] and [to].
  List<Due1> dueBetween(DateTime from, DateTime to) {
    final out = <Due1>[];
    for (final t in st.openTasks) {
      final d = t.due;
      final rems = st.remindersOf(t.id);
      final stamp = d == null ? '' : '${d.date}${d.time ?? ''}';
      for (final r in rems) {
        DateTime? at;
        if (r.kind == 'before' && d?.time != null) at = d!.at.subtract(Duration(minutes: r.minutes));
        if (r.kind == 'at' && r.at != null) at = DateTime.tryParse(r.at!);
        if (at == null) continue;
        out.add(Due1('r:${r.id}@$stamp', at, plainMarkdown(t.title), _body(t), task: t.id));
      }
      if (rems.isEmpty && d?.time != null && cfg.autoReminder >= 0) {
        out.add(Due1('a:${t.id}@$stamp', d!.at.subtract(Duration(minutes: cfg.autoReminder)), plainMarkdown(t.title), _body(t), task: t.id));
      }
    }
    final today = Day.of(from);
    for (final cd in contractDates(today, today.add(70))) {
      for (final days in cd.c.remind) {
        final when = cd.day.add(-days);
        final at = DateTime(when.y, when.m, when.d, 9);
        out.add(Due1('c:${cd.c.id}:${cd.what}:${cd.day}:$days', at, cd.label,
            days == 0 ? 'Today' : (days == 1 ? 'Tomorrow · ${fullDayLabel(cd.day)}' : 'In $days days · ${fullDayLabel(cd.day)}'),
            contract: cd.c.id));
      }
    }
    return out.where((x) => !x.at.isBefore(from) && !x.at.isAfter(to)).toList()..sort((a, b) => a.at.compareTo(b.at));
  }

  String _body(Task t) {
    final d = t.due;
    final parts = <String>[
      if (d != null) dueText(d),
      st.placeOf(t),
      if (t.notes.isNotEmpty) plainMarkdown(t.notes.split('\n').first),
    ];
    return parts.join(' · ');
  }

  void check() {
    if (!cfg.notifications) return;
    final now = DateTime.now();
    final list = dueBetween(now.subtract(const Duration(hours: 24)), now);
    var changed = false;
    for (final r in list) {
      if (_fired.contains(r.key)) continue;
      _fired.add(r.key);
      changed = true;
      _show(r);
    }
    if (changed) {
      // Only the last 2000 are kept; older ones can't come round again anyway.
      final keep = _fired.toList();
      if (keep.length > 2000) _fired.removeAll(keep.take(keep.length - 2000));
      st.setMeta('reminders.fired', jsonEncode(_fired.toList()));
    }
  }

  void _open(Due1 r) async {
    try {
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
    if (r.task != null) {
      Nav.I.go(PageId.tasks);
      Nav.I.openTask(r.task);
    } else {
      Nav.I.go(PageId.payments);
    }
  }

  void _show(Due1 r) {
    AppLog.I.info('Reminder: ${r.title}');
    toastAction('Reminder: ${r.title}', 'Open', () => _open(r));
    if (!_ready) return;
    try {
      final n = LocalNotification(title: r.title, body: r.body);
      n.onClick = () => _open(r);
      n.show();
    } catch (e) {
      AppLog.I.warn('A reminder couldn\'t be shown: $e');
    }
  }
}
