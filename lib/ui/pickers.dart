import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/dates.dart';
import '../core/model.dart';
import '../core/quickadd.dart';
import 'common.dart';
import 'widgets.dart';

/// The result of the date picker: a new date, or "no date".
class DuePick {
  DuePick(this.due);
  final Due? due;
}

/// A month of days to click (Monday-first unless set otherwise).
class MiniCalendar extends StatefulWidget {
  const MiniCalendar({super.key, this.selected, required this.onPick, this.counts});
  final Day? selected;
  final ValueChanged<Day> onPick;

  /// How many tasks fall on a day (shown as a dot).
  final int Function(Day d)? counts;
  @override
  State<MiniCalendar> createState() => _MiniCalendarState();
}

class _MiniCalendarState extends State<MiniCalendar> {
  late Day month = Day((widget.selected ?? Day.today()).y, (widget.selected ?? Day.today()).m, 1);

  @override
  Widget build(BuildContext context) {
    final today = Day.today();
    final first = weekStartOf(month, cfg.weekStart);
    final rows = ((month.diff(first) + daysInMonth(month.y, month.m)) / 7).ceil();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Text('${monthLong[month.m - 1]} ${month.y}', style: ts(w: FontWeight.w600)),
            const Spacer(),
            IconBtn(Icons.chevron_left, size: 18, box: 26, tooltip: 'Previous month', onTap: () => setState(() => month = month.addMonths(-1))),
            IconBtn(Icons.circle_outlined, size: 10, box: 26, tooltip: 'This month', onTap: () => setState(() => month = Day(today.y, today.m, 1))),
            IconBtn(Icons.chevron_right, size: 18, box: 26, tooltip: 'Next month', onTap: () => setState(() => month = month.addMonths(1))),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(child: Center(child: Text(weekdayShort[(cfg.weekStart - 1 + i) % 7].substring(0, 2), style: ts(size: 11, c: tk.faint)))),
          ]),
          for (var r = 0; r < rows; r++)
            Row(children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: Builder(builder: (_) {
                    final d = first.add(r * 7 + c);
                    final inMonth = d.m == month.m;
                    final sel = d == widget.selected;
                    final isToday = d == today;
                    final n = widget.counts?.call(d) ?? 0;
                    return Hoverable(
                      builder: (h) => GestureDetector(
                        onTap: () => widget.onPick(d),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: Container(
                            height: 30,
                            margin: const EdgeInsets.all(1),
                            decoration: BoxDecoration(
                              color: sel ? lk.acc : (h ? tk.raised2 : null),
                              borderRadius: BorderRadius.circular(lk.rControl),
                              border: isToday && !sel ? Border.all(color: lk.acc.withValues(alpha: 0.7)) : null,
                            ),
                            child: Stack(alignment: Alignment.center, children: [
                              Text('${d.d}',
                                  style: ts(size: 12, tab: true, w: isToday ? FontWeight.w700 : null, c: sel ? lk.onAcc : (inMonth ? (d.isBefore(today) ? tk.faint : tk.text) : tk.faint.withValues(alpha: 0.5)))),
                              if (n > 0) Positioned(bottom: 3, child: Dot(sel ? lk.onAcc : tk.sec, size: 3)),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
            ]),
        ],
      ),
    );
  }
}

/// The date picker: type a date or pick one, with time and repeat.
Future<DuePick?> pickDue(BuildContext anchor, Due? current, {bool allowTime = true, bool allowRepeat = true, String title = 'Due date'}) {
  return popupAt<DuePick>(anchor, (c) => _DuePicker(current: current, allowTime: allowTime, allowRepeat: allowRepeat), width: 300);
}

class _DuePicker extends StatefulWidget {
  const _DuePicker({required this.current, required this.allowTime, required this.allowRepeat});
  final Due? current;
  final bool allowTime, allowRepeat;
  @override
  State<_DuePicker> createState() => _DuePickerState();
}

class _DuePickerState extends State<_DuePicker> {
  final ctl = TextEditingController();
  ParsedDue? typed;
  late Day? day = widget.current?.date;
  late String? time = widget.current?.time;
  late Rule? rule = widget.current?.rule;
  late String? ruleText = widget.current?.text;
  final timeCtl = TextEditingController();

  void _done(Due? d) => Navigator.pop(context, DuePick(d));

  Due _make(Day d) => Due(date: d, time: time, rule: rule, text: rule == null ? null : (ruleText ?? rule!.describe()));

  @override
  void initState() {
    super.initState();
    timeCtl.text = time ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final today = Day.today();
    Widget quick(IconData icon, String label, Day? d, Color color) => MenuRow(
          label,
          icon: icon,
          iconColor: color,
          trailing: Text(d == null ? '' : weekdayShort[d.weekday - 1] + (d.diff(today) > 6 ? ' ${d.d} ${monthShort[d.m - 1]}' : ''), style: ts(c: tk.faint, size: 12)),
          onTap: () => _done(d == null ? null : _make(d)),
        );
    final weekend = parseDue('weekend')!.date!;
    final nextWeek = parseDue('next week', opts: cfg.dateOpts)!.date!;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Field(
              controller: ctl,
              autofocus: !isPhone, // On the phone the keyboard only opens when you tap it.
              hint: 'Type a date: fri 5pm, every mon, jan 5…',
              onChanged: (v) => setState(() => typed = parseDue(v, opts: cfg.dateOpts)),
              onSubmitted: (_) {
                final tp = typed;
                if (tp == null) return;
                if (tp.clear) return _done(null);
                _done(Due.fromParsed(tp));
              },
            ),
          ),
          if (ctl.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Text(
                typed == null
                    ? 'Not a date Docket understands yet'
                    : typed!.clear
                        ? 'No date (Enter)'
                        : '${fullDayLabel(typed!.date!)}${typed!.time == null ? '' : ' at ${timeLabel(typed!.time!, h24: cfg.h24)}'}${typed!.rule == null ? '' : ' · ${typed!.rule!.describe()}'} (Enter)',
                style: ts(size: 12, c: typed == null ? tk.warn : lk.acc),
              ),
            ),
          quick(Icons.today, 'Today', today, tk.ok),
          quick(Icons.wb_sunny_outlined, 'Tomorrow', today.add(1), const Color(0xFFF2994A)),
          quick(Icons.weekend_outlined, 'This weekend', weekend, const Color(0xFF4A8CF2)),
          quick(Icons.arrow_forward, 'Next week', nextWeek, const Color(0xFFA78BFA)),
          if (widget.current != null) quick(Icons.block, 'No date', null, tk.faint),
          const MenuLine(),
          MiniCalendar(
            selected: day,
            counts: (d) => st.openTasks.where((t) => t.due?.date == d).length,
            onPick: (d) => _done(_make(d)),
          ),
          const MenuLine(),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
            child: Column(children: [
              if (widget.allowTime)
                Row(children: [
                  Icon(Icons.schedule, size: 16 * sc, color: tk.sec),
                  const SizedBox(width: 8),
                  Text('Time', style: ts(c: tk.sec)),
                  const Spacer(),
                  SizedBox(
                    width: 110,
                    child: Field(
                      controller: timeCtl,
                      hint: cfg.h24 ? '17:30' : '5:30pm',
                      onChanged: (v) {
                        final p = parseDue(v.trim().isEmpty ? '' : 'today $v');
                        setState(() => time = v.trim().isEmpty ? null : p?.time);
                      },
                      onSubmitted: (_) {
                        if (day != null) _done(_make(day!));
                      },
                    ),
                  ),
                ]),
              if (widget.allowRepeat) ...[
                const SizedBox(height: 6),
                Row(children: [
                  Icon(Icons.repeat, size: 16 * sc, color: tk.sec),
                  const SizedBox(width: 8),
                  Text('Repeat', style: ts(c: tk.sec)),
                  const Spacer(),
                  Builder(
                    builder: (bctx) => Btn(rule == null ? 'Doesn\'t repeat' : (ruleText ?? rule!.describe()), dense: true, onTap: () async {
                      final base = day ?? today;
                      final options = <(String, String)>[
                        ('every day', 'Every day'),
                        ('every workday', 'Every workday (Mon–Fri)'),
                        ('every ${weekdayLong[base.weekday - 1].toLowerCase()}', 'Every week on ${weekdayLong[base.weekday - 1]}'),
                        ('every 2 weeks on ${weekdayLong[base.weekday - 1].toLowerCase()}', 'Every 2 weeks on ${weekdayLong[base.weekday - 1]}'),
                        ('every ${ordinal(base.d)}', 'Every month on the ${ordinal(base.d)}'),
                        ('every ${base.d} ${monthShort[base.m - 1].toLowerCase()}', 'Every year on ${base.d} ${monthShort[base.m - 1]}'),
                        ('', 'Doesn\'t repeat'),
                      ];
                      final pick = await menuAt(bctx, [for (final o in options) (o.$2, null, o.$1.isEmpty ? '-none' : o.$1)], width: 260);
                      if (pick == null) return;
                      setState(() {
                        if (pick == '-none') {
                          rule = null;
                          ruleText = null;
                        } else {
                          final pr = parseDue(pick, opts: cfg.dateOpts);
                          rule = pr?.rule;
                          ruleText = pick;
                          day = pr?.date ?? day;
                        }
                      });
                    }),
                  ),
                ]),
              ],
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Btn('Cancel', dense: true, onTap: () => Navigator.pop(context)),
                const SizedBox(width: 8),
                Btn.primary('Save', dense: true, onTap: () => _done((day ?? (time != null || rule != null ? today : null)) == null ? null : _make(day ?? today))),
              ]),
            ]),
          ),
        ],
      ),
    );
  }
}

/// A plain day (deadlines, contract dates).
Future<(bool, Day?)?> pickDay(BuildContext anchor, Day? current, {bool allowClear = true}) async {
  final r = await popupAt<(bool, Day?)>(
    anchor,
    (c) => _DayPicker(current: current, allowClear: allowClear),
    width: 290,
  );
  return r;
}

class _DayPicker extends StatefulWidget {
  const _DayPicker({required this.current, required this.allowClear});
  final Day? current;
  final bool allowClear;
  @override
  State<_DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<_DayPicker> {
  final ctl = TextEditingController();
  Day? typed;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Field(
              controller: ctl,
              autofocus: !isPhone, // On the phone the keyboard only opens when you tap it.
              hint: 'Type a date: 31 dec, next month…',
              onChanged: (v) => setState(() => typed = parseDue(v, opts: cfg.dateOpts)?.date),
              onSubmitted: (_) {
                if (typed != null) Navigator.pop(context, (true, typed));
              },
            ),
          ),
          if (ctl.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Text(typed == null ? 'Not a date Docket understands yet' : '${fullDayLabel(typed!)} (Enter)', style: ts(size: 12, c: typed == null ? tk.warn : lk.acc)),
            ),
          MiniCalendar(selected: widget.current, onPick: (d) => Navigator.pop(context, (true, d))),
          if (widget.allowClear && widget.current != null) ...[
            const MenuLine(),
            MenuRow('No date', icon: Icons.block, onTap: () => Navigator.pop(context, (true, null))),
          ],
          const SizedBox(height: 6),
        ],
      ),
      );
}

Future<int?> pickPriority(BuildContext anchor, int current) => popupAt<int>(
      anchor,
      (c) => Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 4),
        for (var p = 1; p <= 4; p++)
          MenuRow(p == 4 ? 'Priority 4 (none)' : 'Priority $p',
              icon: p == 4 ? Icons.flag_outlined : Icons.flag, iconColor: priColor(p), selected: p == current, onTap: () => Navigator.pop(c, p)),
        const SizedBox(height: 4),
      ]),
      width: 200,
    );

/// Project (and section) picker. Returns (projectId, sectionId).
Future<(String, String?)?> pickProject(BuildContext anchor, {String? project, String? section}) =>
    popupAt<(String, String?)>(anchor, (c) => _ProjectPicker(project: project, section: section), width: 300);

class _ProjectPicker extends StatefulWidget {
  const _ProjectPicker({this.project, this.section});
  final String? project, section;
  @override
  State<_ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends State<_ProjectPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    void add(Project pr, int depth) {
      if (q.isEmpty || pr.name.toLowerCase().contains(q)) {
        rows.add(Padding(
          padding: EdgeInsets.only(left: depth * 14.0),
          child: MenuRow(pr.name,
              icon: pr.inbox ? Icons.inbox_outlined : Icons.tag,
              iconColor: recColor(pr.color),
              selected: widget.project == pr.id && widget.section == null,
              onTap: () => Navigator.pop(context, (pr.id, null))),
        ));
        for (final s in st.sectionsOf(pr.id)) {
          rows.add(Padding(
            padding: EdgeInsets.only(left: depth * 14.0 + 22),
            child: MenuRow(s.name,
                icon: Icons.segment, selected: widget.section == s.id, onTap: () => Navigator.pop(context, (pr.id, s.id))),
          ));
        }
      }
      for (final ch in st.childProjects(pr.id)) {
        add(ch, depth + 1);
      }
    }

    add(st.inbox, 0);
    for (final pr in st.childProjects(null)) {
      add(pr, 0);
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Field(hint: 'Find a project', autofocus: !isPhone, icon: Icons.search, onChanged: (v) => setState(() => q = v.toLowerCase().trim())),
      ),
      Flexible(child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 6), children: rows)),
    ]);
  }
}

/// Labels picker (tick several; type to make a new one).
Future<List<String>?> pickLabels(BuildContext anchor, List<String> current) =>
    popupAt<List<String>>(anchor, (c) => _LabelPicker(current: current), width: 280);

class _LabelPicker extends StatefulWidget {
  const _LabelPicker({required this.current});
  final List<String> current;
  @override
  State<_LabelPicker> createState() => _LabelPickerState();
}

class _LabelPickerState extends State<_LabelPicker> {
  late final sel = [...widget.current];
  String q = '';
  @override
  Widget build(BuildContext context) {
    final all = st.labels.toList()..sort((a, b) => a.order.compareTo(b.order));
    final shown = all.where((l) => q.isEmpty || l.name.toLowerCase().contains(q)).toList();
    final exact = all.any((l) => l.name.toLowerCase() == q);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: Field(
          hint: 'Find or make a label',
          autofocus: !isPhone, // On the phone the keyboard only opens when you tap it.
          icon: Icons.label_outline,
          onChanged: (v) => setState(() => q = v.toLowerCase().trim()),
          onSubmitted: (v) {
            final name = v.trim().replaceAll(' ', '_');
            if (name.isNotEmpty && !exact) sel.add(name);
            Navigator.pop(context, sel);
          },
        ),
      ),
      Flexible(
        child: ListView(shrinkWrap: true, children: [
          for (final l in shown)
            MenuRow(l.name,
                icon: sel.contains(l.name) ? Icons.check_box : Icons.check_box_outline_blank,
                iconColor: sel.contains(l.name) ? lk.acc : recColor(l.color),
                onTap: () => setState(() => sel.contains(l.name) ? sel.remove(l.name) : sel.add(l.name))),
          if (q.isNotEmpty && !exact)
            MenuRow('Make "${q.replaceAll(' ', '_')}"', icon: Icons.add, onTap: () {
              sel.add(q.replaceAll(' ', '_'));
              Navigator.pop(context, sel);
            }),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(8),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', dense: true, onTap: () => Navigator.pop(context)),
          const SizedBox(width: 8),
          Btn.primary('Done', dense: true, onTap: () => Navigator.pop(context, sel)),
        ]),
      ),
    ]);
  }
}

/// Duration picker. Returns minutes, or -1 for none.
Future<int?> pickDuration(BuildContext anchor, int? current) => popupAt<int>(
      anchor,
      (c) {
        final ctl = TextEditingController(text: current == null ? '' : '$current');
        return Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 4),
          for (final m in [15, 30, 45, 60, 90, 120, 180, 240])
            MenuRow(durationLabel(m), icon: Icons.timelapse, selected: current == m, onTap: () => Navigator.pop(c, m)),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Field(
              controller: ctl,
              hint: 'Minutes',
              onSubmitted: (v) {
                final n = int.tryParse(v.trim());
                if (n != null && n > 0) Navigator.pop(c, n);
              },
            ),
          ),
          if (current != null) MenuRow('No duration', icon: Icons.block, onTap: () => Navigator.pop(c, -1)),
          const SizedBox(height: 4),
        ]);
      },
      width: 220,
    );

/// Todoist's colours (projects, labels, filters).
Future<String?> pickColorName(BuildContext anchor, String current) => popupAt<String>(
      anchor,
      (c) => Padding(
        padding: const EdgeInsets.all(10),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in todoistColors.values)
            Tooltip(
              message: colorNames[e] ?? e,
              child: GestureDetector(
                onTap: () => Navigator.pop(c, e),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: recColor(e),
                      shape: BoxShape.circle,
                      border: Border.all(color: e == current ? tk.text : Colors.transparent, width: 2),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
      width: 210,
    );

/// Reminders for a task: add "x minutes before" or a date and time.
Future<Object?> pickReminder(BuildContext anchor, Task? t) => popupAt<Object>(
      anchor,
      (c) {
        final ctl = TextEditingController();
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 4), child: Text('Before the due time', style: ts(c: tk.sec, size: 12))),
          for (final m in [0, 5, 10, 15, 30, 60, 120, 1440])
            MenuRow(m == 0 ? 'At the due time' : '${durationLabel(m)} before',
                icon: Icons.notifications_none, onTap: (t?.due?.time == null && t != null) ? null : () => Navigator.pop(c, m)),
          if (t != null && t.due?.time == null)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('Give the task a time to use these.', style: ts(c: tk.faint, size: 12))),
          const MenuLine(),
          Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 4), child: Text('At a date and time', style: ts(c: tk.sec, size: 12))),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Field(
              controller: ctl,
              hint: 'tomorrow 9am, fri 17:00…',
              onSubmitted: (v) {
                final p = parseDue(v, opts: cfg.dateOpts);
                if (p?.date != null) Navigator.pop(c, '${p!.date}T${p.time ?? '09:00'}');
              },
            ),
          ),
        ]);
      },
      width: 260,
    );

KeyEventResult ignoreKeys(FocusNode n, KeyEvent e) => KeyEventResult.ignored;
