import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/store.dart';
import 'common.dart';
import 'lists.dart';
import 'widgets.dart';

const karmaLevels = [
  (0, 'Beginner'),
  (500, 'Novice'),
  (2500, 'Intermediate'),
  (5000, 'Professional'),
  (7500, 'Expert'),
  (10000, 'Master'),
  (20000, 'Grand Master'),
  (50000, 'Enlightened'),
];

/// How much gets done: goals, streaks, karma and charts.
class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([st, cfg]),
      builder: (context, _) {
        final today = Day.today();
        final ops = Store.effectiveCompletions(st.history(OpQuery(kinds: {'complete', 'uncomplete'}, types: {T.task}, limit: 1000000, newestFirst: false)))
            .where((o) => o.extra['reason'] == null && o.extra['undo'] != true)
            .toList();
        final perDay = <Day, int>{};
        final perProject = <String, int>{};
        for (final o in ops) {
          final d = Day.of(o.when);
          perDay[d] = (perDay[d] ?? 0) + 1;
          if (today.diff(d) < 30) {
            final t = st.task(o.eid);
            final pid = t?.project ?? '?';
            perProject[pid] = (perProject[pid] ?? 0) + 1;
          }
        }
        final ws = weekStartOf(today, cfg.weekStart);
        int week(Day start) => [for (var i = 0; i < 7; i++) perDay[start.add(i)] ?? 0].fold(0, (a, b) => a + b);
        final todayN = perDay[today] ?? 0;
        final weekN = week(ws);
        bool counts(Day d) => !cfg.daysOff.contains(d.weekday);

        // Streaks: days (not days off) meeting the daily goal, in a row.
        var streak = 0;
        var d = (perDay[today] ?? 0) >= cfg.dailyGoal ? today : today.add(-1);
        while (true) {
          if (!counts(d)) {
            d = d.add(-1);
            if (today.diff(d) > 3650) break;
            continue;
          }
          if ((perDay[d] ?? 0) >= cfg.dailyGoal) {
            streak++;
            d = d.add(-1);
          } else {
            break;
          }
        }
        var longest = 0, run = 0;
        if (perDay.isNotEmpty) {
          final first = perDay.keys.reduce((a, b) => a.isBefore(b) ? a : b);
          for (var x = first; !x.isAfter(today); x = x.add(1)) {
            if (!counts(x)) continue;
            if ((perDay[x] ?? 0) >= cfg.dailyGoal) {
              run++;
              longest = math.max(longest, run);
            } else {
              run = 0;
            }
          }
        }
        var weekStreak = 0;
        var w = weekN >= cfg.weeklyGoal ? ws : ws.add(-7);
        while (week(w) >= cfg.weeklyGoal) {
          weekStreak++;
          w = w.add(-7);
        }

        // Karma: points for each completion and each goal met; overdue tasks cost a little.
        var karma = ops.length * 5;
        for (final e in perDay.entries) {
          if (e.value >= cfg.dailyGoal) karma += 10;
        }
        final overdueLong = st.openTasks.where((t) => t.due != null && today.diff(t.due!.date) > 4).length;
        karma = math.max(0, karma - overdueLong);
        var level = karmaLevels.first;
        for (final l in karmaLevels) {
          if (karma >= l.$1) level = l;
        }
        final nextLevel = karmaLevels.where((l) => l.$1 > karma).firstOrNull;

        final days14 = [for (var i = 13; i >= 0; i--) today.add(-i)];
        final weeks12 = [for (var i = 11; i >= 0; i--) ws.add(-7 * i)];
        final open = st.openTasks.length;
        final overdue = st.openTasks.where(isOverdue).length;

        return Container(
          color: tk.ground,
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: [
            PageHeader('Progress', 'Goals, streaks and what you\'ve got done'),
            Wrap(spacing: 10, runSpacing: 10, children: [
              _goalTile('Today', todayN, cfg.dailyGoal, 'daily goal'),
              _goalTile('This week', weekN, cfg.weeklyGoal, 'weekly goal'),
              _tile('Streak', '$streak day${streak == 1 ? '' : 's'}', 'longest $longest · $weekStreak week${weekStreak == 1 ? '' : 's'} in a row', Icons.local_fire_department_outlined),
              if (cfg.karma)
                _tile('Karma', '$karma · ${level.$2}', nextLevel == null ? 'top level' : '${nextLevel.$1 - karma} to ${nextLevel.$2}', Icons.auto_awesome_outlined),
              _tile('Completed', '${ops.length}', 'all time', Icons.task_alt),
              _tile('Open', '$open', overdue == 0 ? 'nothing overdue' : '$overdue overdue', Icons.radio_button_unchecked, warn: overdue > 0),
            ]),
            if (cfg.vacation)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Banner1(icon: Icons.beach_access_outlined, lead: 'Holiday mode', text: 'Streaks are paused.', action: Btn('Turn off', dense: true, onTap: () {
                  cfg.vacation = false;
                  cfg.save();
                })),
              ),
            SectionTitle('The last 14 days', sub: 'tasks completed each day; the line is your daily goal'),
            _Bars(values: [for (final d in days14) perDay[d] ?? 0], labels: [for (final d in days14) d == today ? 'Today' : '${weekdayShort[d.weekday - 1].substring(0, 2)} ${d.d}'], goal: cfg.dailyGoal),
            SectionTitle('The last 12 weeks', sub: 'tasks completed each week; the line is your weekly goal'),
            _Bars(values: [for (final s in weeks12) week(s)], labels: [for (final s in weeks12) '${s.d} ${monthShort[s.m - 1]}'], goal: cfg.weeklyGoal),
            SectionTitle('By project, last 30 days'),
            if (perProject.isEmpty) Text('Nothing completed in the last 30 days.', style: ts(c: tk.faint)),
            for (final e in (perProject.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  SizedBox(
                    width: 220,
                    child: Row(children: [
                      Dot(st.project(e.key) == null ? tk.faint : recColor(st.project(e.key)!.color)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(st.project(e.key)?.name ?? 'Deleted tasks', style: ts(), overflow: TextOverflow.ellipsis)),
                    ]),
                  ),
                  Expanded(child: Progress(value: e.value / perProject.values.reduce(math.max), height: 8)),
                  SizedBox(width: 50, child: Text('${e.value}', textAlign: TextAlign.right, style: ts(tab: true))),
                ]),
              ),
            SectionTitle('Goals'),
            FormRow('Daily goal', NumStep(value: cfg.dailyGoal.toDouble(), step: 1, min: 1, max: 100, onChanged: (v) {
              cfg.dailyGoal = v.round();
              cfg.save();
            })),
            FormRow('Weekly goal', NumStep(value: cfg.weeklyGoal.toDouble(), step: 1, min: 1, max: 500, onChanged: (v) {
              cfg.weeklyGoal = v.round();
              cfg.save();
            })),
            FormRow('Days off', Wrap(spacing: 4, children: [
              for (var i = 1; i <= 7; i++)
                Pill(weekdayShort[i - 1], active: cfg.daysOff.contains(i), onTap: () {
                  cfg.daysOff.contains(i) ? cfg.daysOff.remove(i) : cfg.daysOff.add(i);
                  cfg.save();
                }),
            ])),
            FormRow('Holiday mode', Switch(value: cfg.vacation, onChanged: (v) {
              cfg.vacation = v;
              cfg.save();
            })),
            FormRow('Karma', Switch(value: cfg.karma, onChanged: (v) {
              cfg.karma = v;
              cfg.save();
            })),
          ]),
        );
      },
    );
  }

  Widget _tile(String label, String value, String sub, IconData icon, {bool warn = false}) => Container(
        width: 250,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
        child: Row(children: [
          Icon(icon, size: 22, color: warn ? tk.warn : tk.sec),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: ts(size: 12, c: tk.sec)),
              Text(value, style: ts(size: lk.fontSize + 3, w: FontWeight.w700, tab: true)),
              Text(sub, style: ts(size: 12, c: tk.faint)),
            ]),
          ),
        ]),
      );

  Widget _goalTile(String label, int n, int goal, String what) => Container(
        width: 250,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: n >= goal ? tk.ok.withValues(alpha: 0.6) : tk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(label, style: ts(size: 12, c: tk.sec)),
            const Spacer(),
            if (n >= goal) Icon(Icons.check_circle, size: 15, color: tk.ok),
          ]),
          Text('$n of $goal', style: ts(size: lk.fontSize + 3, w: FontWeight.w700, tab: true)),
          const SizedBox(height: 6),
          Progress(value: goal == 0 ? 1 : (n / goal).clamp(0, 1), height: 6),
          const SizedBox(height: 4),
          Text(what, style: ts(size: 12, c: tk.faint)),
        ]),
      );
}

class _Bars extends StatelessWidget {
  const _Bars({required this.values, required this.labels, required this.goal});
  final List<int> values;
  final List<String> labels;
  final int goal;
  @override
  Widget build(BuildContext context) {
    final maxV = math.max(goal, values.fold<int>(0, math.max)).toDouble();
    return Container(
      height: 190,
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
      decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
      child: LayoutBuilder(builder: (context, box) {
        final h = box.maxHeight - 34;
        return Stack(children: [
          Positioned(
            left: 0,
            right: 0,
            top: 16 + h * (1 - goal / (maxV == 0 ? 1 : maxV)),
            child: Container(height: 1, color: tk.ok.withValues(alpha: 0.5)),
          ),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Tooltip(
                  message: '${labels[i]}: ${values[i]}',
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text(values[i] == 0 ? '' : '${values[i]}', style: ts(size: 11, c: tk.sec, tab: true)),
                    const SizedBox(height: 2),
                    Container(
                      height: maxV == 0 ? 0 : h * values[i] / maxV,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        gradient: values[i] >= goal ? lk.gradAt(0) : null,
                        color: values[i] >= goal ? null : tk.line2,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(labels[i], style: ts(size: 10.5, c: tk.faint), maxLines: 1, overflow: TextOverflow.clip),
                  ]),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}
