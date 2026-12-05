import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'lists.dart';
import 'quick_add.dart';
import 'task_detail.dart';
import 'widgets.dart';

/// Everything with a date: tasks, deadlines, completions and payments, by day, week or month.
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  Day anchor = Day.today();
  String? project;
  final focus = FocusNode();

  String get mode => cfg.calMode;
  void setMode(String m) {
    cfg.calMode = m;
    cfg.save();
  }

  void move(int dir) => setState(() {
        anchor = switch (mode) {
          'day' => anchor.add(dir),
          'week' => anchor.add(7 * dir),
          _ => Day(anchor.y, anchor.m, 1).addMonths(dir),
        };
      });

  String get title {
    if (mode == 'day') return fullDayLabel(anchor);
    if (mode == 'week') {
      final ws = weekStartOf(anchor, cfg.weekStart), we = ws.add(6);
      return ws.m == we.m ? '${ws.d}–${we.d} ${monthLong[ws.m - 1]} ${ws.y}' : '${ws.d} ${monthShort[ws.m - 1]} – ${we.d} ${monthShort[we.m - 1]} ${we.y}';
    }
    return '${monthLong[anchor.m - 1]} ${anchor.y}';
  }

  KeyEventResult _key(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent || typingInField || ctrlDown) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.keyD:
        setMode('day');
      case LogicalKeyboardKey.keyW:
        setMode('week');
      case LogicalKeyboardKey.keyN:
        setMode('month');
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.pageUp:
        move(-1);
      case LogicalKeyboardKey.arrowRight:
      case LogicalKeyboardKey.pageDown:
        move(1);
      case LogicalKeyboardKey.home:
        setState(() => anchor = Day.today());
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: _key,
      child: ListenableBuilder(
        listenable: Listenable.merge([st, Nav.I, cfg]),
        builder: (context, _) {
          bool filter(Task t) => project == null || t.project == project;
          final body = switch (mode) {
            'day' => TimeGrid(days: [anchor], filter: filter),
            'week' => TimeGrid(days: [for (var i = 0; i < 7; i++) weekStartOf(anchor, cfg.weekStart).add(i)], filter: filter),
            _ => MonthGrid(month: anchor, filter: filter, project: project),
          };
          return Row(children: [
            Expanded(
              child: Container(
                color: tk.ground,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  PageHeader('Calendar', title, trailing: [
                    Seg<String>(value: mode, items: const [('day', 'Day'), ('week', 'Week'), ('month', 'Month')], onChanged: setMode),
                    const SizedBox(width: 8),
                    Btn('Today', onTap: () => setState(() => anchor = Day.today())),
                    IconBtn(Icons.chevron_left, tooltip: 'Previous (←)', onTap: () => move(-1)),
                    IconBtn(Icons.chevron_right, tooltip: 'Next (→)', onTap: () => move(1)),
                    const SizedBox(width: 8),
                    Drop<String?>(
                      value: project,
                      icon: Icons.tag,
                      items: [(null, 'All projects'), (st.inbox.id, 'Inbox'), for (final p in st.projects.where((p) => !p.inbox && !p.archived)) (p.id, p.name)],
                      onChanged: (v) => setState(() => project = v),
                    ),
                    const SizedBox(width: 8),
                    Builder(
                      builder: (b) => Btn('Show', icon: Icons.tune, onTap: () => popupAt<void>(b, (c) => StatefulBuilder(
                            builder: (c, set) => Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                FormRow('Completed', Switch(value: cfg.calShowDone, onChanged: (v) {
                                  cfg.calShowDone = v;
                                  cfg.save();
                                  set(() {});
                                })),
                                FormRow('Payments', Switch(value: cfg.calShowPayments, onChanged: (v) {
                                  cfg.calShowPayments = v;
                                  cfg.save();
                                  set(() {});
                                })),
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text('Google Calendar events come in a later update.', style: ts(size: 12, c: tk.faint)),
                                ),
                              ]),
                            ),
                          ), width: 280)),
                    ),
                    const SizedBox(width: 8),
                    Btn.primary('Add task', icon: Icons.add, onTap: () => showQuickAdd(context, day: anchor, project: project)),
                  ]),
                  Expanded(child: body),
                ]),
              ),
            ),
            if (Nav.I.task != null) ...[
              Container(width: 1, color: tk.line),
              SizedBox(width: cfg.detailWidth, child: TaskDetail(key: ValueKey('c${Nav.I.task}'), id: Nav.I.task!)),
            ],
          ]);
        },
      ),
    );
  }
}

/// Completions in a range (including each time a repeating task was done).
Map<Day, List<Op>> completionsBetween(Day from, Day to) {
  final ops = Store.effectiveCompletions(st.history(OpQuery(
      kinds: {'complete', 'uncomplete'}, types: {T.task}, from: from.dt.millisecondsSinceEpoch, to: to.add(1).dt.millisecondsSinceEpoch, limit: 5000, newestFirst: false)));
  final out = <Day, List<Op>>{};
  for (final o in ops) {
    if (o.extra['reason'] != null) continue;
    (out[Day.of(o.when)] ??= []).add(o);
  }
  return out;
}

// ---------------- month ----------------

class MonthGrid extends StatelessWidget {
  const MonthGrid({super.key, this.month, required this.filter, this.project});
  final Day? month;
  final bool Function(Task t) filter;
  final String? project;

  @override
  Widget build(BuildContext context) {
    final m = month ?? Day.today();
    final first = Day(m.y, m.m, 1);
    final start = weekStartOf(first, cfg.weekStart);
    final rows = ((first.diff(start) + daysInMonth(m.y, m.m)) / 7).ceil();
    final end = start.add(rows * 7 - 1);
    final today = Day.today();
    final byDay = <Day, List<Task>>{};
    for (final t in st.openTasks) {
      final d = t.due?.date;
      if (d == null || !filter(t)) continue;
      if (d.isBefore(start) || d.isAfter(end)) continue;
      (byDay[d] ??= []).add(t);
    }
    final deadlines = <Day, List<Task>>{};
    for (final t in st.openTasks) {
      final d = t.deadline;
      if (d == null || !filter(t) || d.isBefore(start) || d.isAfter(end)) continue;
      (deadlines[d] ??= []).add(t);
    }
    final done = cfg.calShowDone ? completionsBetween(start, end) : <Day, List<Op>>{};
    final pays = cfg.calShowPayments && project == null ? contractDates(start, end) : <ContractDate>[];
    return Column(children: [
      Row(children: [
        for (var i = 0; i < 7; i++)
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Center(child: Text(weekdayShort[(cfg.weekStart - 1 + i) % 7], style: ts(size: 12, c: tk.faint))))),
      ]),
      Expanded(
        child: Column(children: [
          for (var r = 0; r < rows; r++)
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var c = 0; c < 7; c++)
                  Expanded(
                    child: Builder(builder: (_) {
                      final d = start.add(r * 7 + c);
                      final tasks = (byDay[d] ?? [])..sort((a, b) => (a.due!.time ?? '99').compareTo(b.due!.time ?? '99'));
                      final items = <Widget>[
                        for (final p in pays.where((x) => x.day == d)) _chip(Icons.receipt_long_outlined, p.label, tk.sec, onTap: () => Nav.I.go(PageId.payments)),
                        for (final t in deadlines[d] ?? const <Task>[]) _chip(Icons.flag_circle_outlined, 'Deadline: ${t.title}', tk.warn, onTap: () => Nav.I.openTask(t.id)),
                        for (final t in tasks) _taskChip(t),
                        for (final o in done[d] ?? const <Op>[]) _chip(Icons.check, plainMarkdown(o.title), tk.faint, strike: true, onTap: st.task(o.eid) == null ? null : () => Nav.I.openTask(o.eid)),
                      ];
                      return DragTarget<List<String>>(
                        onAcceptWithDetails: (x) => moveToDay(x.data, d),
                        builder: (context, cand, _) => GestureDetector(
                          onDoubleTap: () => showQuickAdd(context, day: d, project: project),
                          child: Container(
                            margin: const EdgeInsets.all(1),
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: cand.isNotEmpty ? lk.tint(tk.panel, 0.15) : (d.m == m.m ? tk.panel : tk.ground),
                              borderRadius: BorderRadius.circular(lk.rControl),
                              border: Border.all(color: d == today ? lk.acc : tk.line),
                            ),
                            child: LayoutBuilder(builder: (context, box) {
                              final fit = math.max(0, ((box.maxHeight - 22) / 19).floor());
                              final shown = items.length > fit ? fit - 1 : items.length;
                              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Row(children: [
                                  Text('${d.d}', style: ts(size: 12, w: d == today ? FontWeight.w700 : null, c: d == today ? lk.acc : (d.m == m.m ? tk.text : tk.faint), tab: true)),
                                  const Spacer(),
                                  if (tasks.isNotEmpty) Text('${tasks.length}', style: ts(size: 11, c: tk.faint, tab: true)),
                                ]),
                                const SizedBox(height: 2),
                                ...items.take(math.max(0, shown)),
                                if (items.length > shown && shown >= 0)
                                  GestureDetector(
                                    onTap: () => _dayPopup(context, d, items),
                                    child: Text('+${items.length - math.max(0, shown)} more', style: ts(size: 11, c: lk.acc)),
                                  ),
                              ]);
                            }),
                          ),
                        ),
                      );
                    }),
                  ),
              ]),
            ),
        ]),
      ),
    ]);
  }

  void _dayPopup(BuildContext context, Day d, List<Widget> items) => showDialog<void>(
        context: context,
        barrierColor: Colors.black45,
        builder: (c) => AppDialog(
          title: fullDayLabel(d),
          body: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items)),
          actions: [Btn('Close', onTap: () => Navigator.pop(c))],
        ),
      );

  Widget _taskChip(Task t) => Draggable<List<String>>(
        data: [t.id],
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: Material(color: Colors.transparent, child: _chip(Icons.circle, t.title, tk.text, width: 180)),
        child: _chip(Icons.circle, '${t.due?.time == null ? '' : '${timeLabel(t.due!.time!, h24: cfg.h24)} '}${plainMarkdown(t.title)}', tk.text,
            dot: priColor(t.priority), onTap: () => Nav.I.openTask(t.id), selected: Nav.I.task == t.id),
      );

  static Widget _chip(IconData icon, String text, Color c, {VoidCallback? onTap, bool strike = false, Color? dot, double? width, bool selected = false}) => Hoverable(
        builder: (h) => GestureDetector(
          onTap: onTap,
          child: Container(
            height: 18,
            width: width,
            margin: const EdgeInsets.only(bottom: 1),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: selected ? lk.tint(tk.raised, 0.2) : (h ? tk.raised2 : tk.raised),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Row(children: [
              if (dot != null) Dot(dot, size: 6) else Icon(icon, size: 10, color: c),
              const SizedBox(width: 4),
              Expanded(
                child: Text(text,
                    style: ts(size: 11, c: c).copyWith(decoration: strike ? TextDecoration.lineThrough : null, decorationColor: tk.faint),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ]),
          ),
        ),
      );
}

/// Moves tasks to a day, keeping their time and repeat.
void moveToDay(List<String> ids, Day d, {String? time, bool keepTime = true}) {
  st.batch(() {
    for (final id in ids) {
      final t = st.task(id);
      if (t == null) continue;
      final old = t.due;
      st.update(t, {'due': Due(date: d, time: time ?? (keepTime ? old?.time : null), rule: old?.rule, text: old?.text).toJson()});
    }
  });
}

// ---------------- day and week ----------------

class TimeGrid extends StatefulWidget {
  const TimeGrid({super.key, required this.days, required this.filter});
  final List<Day> days;
  final bool Function(Task t) filter;
  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<TimeGrid> {
  static const hourH = 48.0;
  late final scroll = ScrollController(initialScrollOffset: hourH * 7 - 12);

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final today = Day.today();
    final from = days.first, to = days.last;
    final timed = <Day, List<Task>>{}, allDay = <Day, List<Task>>{}, deadlines = <Day, List<Task>>{};
    for (final t in st.openTasks) {
      if (!widget.filter(t)) continue;
      final d = t.due;
      if (d != null && !d.date.isBefore(from) && !d.date.isAfter(to)) {
        (d.time == null ? allDay : timed)[d.date] = [...((d.time == null ? allDay : timed)[d.date] ?? []), t];
      }
      final dl = t.deadline;
      if (dl != null && !dl.isBefore(from) && !dl.isAfter(to)) (deadlines[dl] ??= []).add(t);
    }
    final done = cfg.calShowDone ? completionsBetween(from, to) : <Day, List<Op>>{};
    final pays = cfg.calShowPayments ? contractDates(from, to) : <ContractDate>[];
    // Overdue tasks show on today's all-day row.
    if (!today.isBefore(from) && !today.isAfter(to)) {
      for (final t in st.openTasks.where((t) => widget.filter(t) && t.due != null && t.due!.date.isBefore(today))) {
        (allDay[today] ??= []).add(t);
      }
    }
    return Column(children: [
      // Day names and the all-day row.
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(width: 52),
        for (final d in days)
          Expanded(
            child: DragTarget<List<String>>(
              onAcceptWithDetails: (x) => moveToDay(x.data, d, keepTime: false),
              builder: (context, cand, _) => Container(
                constraints: const BoxConstraints(minHeight: 54, maxHeight: 170),
                margin: const EdgeInsets.symmetric(horizontal: 1),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: cand.isNotEmpty ? lk.tint(tk.panel, 0.15) : tk.panel,
                  borderRadius: BorderRadius.circular(lk.rControl),
                  border: Border.all(color: d == today ? lk.acc : tk.line),
                ),
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${weekdayShort[d.weekday - 1]} ${d.d}', style: ts(size: 12, w: FontWeight.w700, c: d == today ? lk.acc : tk.text, tab: true)),
                    for (final p in pays.where((x) => x.day == d)) MonthGrid._chip(Icons.receipt_long_outlined, p.label, tk.sec, onTap: () => Nav.I.go(PageId.payments)),
                    for (final t in deadlines[d] ?? const <Task>[]) MonthGrid._chip(Icons.flag_circle_outlined, 'Deadline: ${t.title}', tk.warn, onTap: () => Nav.I.openTask(t.id)),
                    for (final t in allDay[d] ?? const <Task>[])
                      Draggable<List<String>>(
                        data: [t.id],
                        dragAnchorStrategy: pointerDragAnchorStrategy,
                        feedback: Material(color: Colors.transparent, child: MonthGrid._chip(Icons.circle, t.title, tk.text, width: 160)),
                        child: MonthGrid._chip(Icons.circle, plainMarkdown(t.title), t.due!.date.isBefore(today) ? tk.danger : tk.text, dot: priColor(t.priority), onTap: () => Nav.I.openTask(t.id), selected: Nav.I.task == t.id),
                      ),
                    for (final o in (done[d] ?? const <Op>[]).where((o) => Day.of(o.when) == d && (st.task(o.eid)?.due?.time == null)))
                      MonthGrid._chip(Icons.check, plainMarkdown(o.title), tk.faint, strike: true, onTap: st.task(o.eid) == null ? null : () => Nav.I.openTask(o.eid)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 4),
      Expanded(
        child: SingleChildScrollView(
          controller: scroll,
          child: SizedBox(
            height: hourH * 24,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 52,
                child: Stack(children: [
                  for (var h = 1; h < 24; h++)
                    Positioned(
                      top: h * hourH - 7,
                      right: 6,
                      child: Text(timeLabel('${h.toString().padLeft(2, '0')}:00', h24: cfg.h24), style: ts(size: 11, c: tk.faint, tab: true)),
                    ),
                ]),
              ),
              for (final d in days) Expanded(child: _dayColumn(d, timed[d] ?? const [], done[d] ?? const [])),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _dayColumn(Day d, List<Task> tasks, List<Op> done) {
    final now = DateTime.now();
    final today = Day.today();
    final key = GlobalKey();
    // Overlapping blocks share the width.
    final blocks = <(Task, double, double)>[];
    for (final t in tasks) {
      final tm = t.due!.time!;
      final start = int.parse(tm.substring(0, 2)) * 60 + int.parse(tm.substring(3, 5));
      final len = (t.duration ?? 30).clamp(15, 24 * 60).toDouble();
      blocks.add((t, start.toDouble(), len));
    }
    blocks.sort((a, b) => a.$2.compareTo(b.$2));
    final cols = <int>[];
    final colEnds = <double>[];
    for (final b in blocks) {
      var c = colEnds.indexWhere((e) => e <= b.$2);
      if (c < 0) {
        c = colEnds.length;
        colEnds.add(0);
      }
      colEnds[c] = b.$2 + b.$3;
      cols.add(c);
    }
    final nCols = math.max(1, colEnds.length);
    String timeAt(double y) {
      final mins = ((y / hourH * 60) / 15).round() * 15;
      final m = mins.clamp(0, 23 * 60 + 45);
      return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
    }

    return DragTarget<List<String>>(
      onAcceptWithDetails: (x) {
        final box = key.currentContext?.findRenderObject() as RenderBox?;
        if (box == null) return;
        final local = box.globalToLocal(x.offset);
        moveToDay(x.data, d, time: timeAt(local.dy));
      },
      builder: (context, cand, _) => GestureDetector(
        onDoubleTapDown: (e) => showQuickAdd(context, day: d, time: timeAt(e.localPosition.dy)),
        onDoubleTap: () {},
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          return Container(
            key: key,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: cand.isNotEmpty ? lk.tint(tk.ground, 0.06) : null,
              border: Border(left: BorderSide(color: tk.line)),
            ),
            child: Stack(children: [
              for (var h = 0; h < 24; h++) Positioned(top: h * hourH, left: 0, right: 0, child: Container(height: 1, color: tk.line.withValues(alpha: 0.5))),
              for (final o in done.where((o) => st.task(o.eid)?.due?.time != null || true))
                if (Day.of(o.when) == d)
                  Positioned(
                    top: (o.when.hour * 60 + o.when.minute) / 60 * hourH,
                    right: 2,
                    child: Tooltip(message: 'Completed ${o.title}', child: Icon(Icons.check_circle, size: 12, color: tk.ok.withValues(alpha: 0.7))),
                  ),
              for (var i = 0; i < blocks.length; i++)
                Positioned(
                  top: blocks[i].$2 / 60 * hourH,
                  height: math.max(18, blocks[i].$3 / 60 * hourH - 2),
                  left: cols[i] * (w / nCols) + 2,
                  width: w / nCols - 6,
                  child: _block(blocks[i].$1),
                ),
              if (d == today)
                Positioned(
                  top: (now.hour * 60 + now.minute) / 60 * hourH,
                  left: 0,
                  right: 0,
                  child: Container(height: 2, color: tk.danger),
                ),
            ]),
          );
        }),
      ),
    );
  }

  Widget _block(Task t) {
    final sel = Nav.I.task == t.id;
    final pr = st.project(t.project);
    final c = pr == null || pr.inbox ? lk.acc : recColor(pr.color);
    final body = GestureDetector(
      onTap: () => Nav.I.openTask(t.id),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: Color.lerp(tk.raised, c, 0.22),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: sel ? lk.outline : c.withValues(alpha: 0.6), width: sel ? lk.outlineWidth : 1),
          ),
          child: Text(
            '${timeLabel(t.due!.time!, h24: cfg.h24)} ${plainMarkdown(t.title)}',
            style: ts(size: 11.5, w: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
            maxLines: 3,
          ),
        ),
      ),
    );
    return Draggable<List<String>>(
      data: [t.id],
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(color: Colors.transparent, child: SizedBox(width: 150, height: 30, child: body)),
      childWhenDragging: Opacity(opacity: 0.3, child: body),
      child: body,
    );
  }
}
