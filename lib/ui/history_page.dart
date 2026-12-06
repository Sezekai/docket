import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'history_text.dart';
import 'task_detail.dart';
import 'widgets.dart';

/// Everything that was ever added, changed, completed, moved or deleted.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String kind = 'all';
  String type = 'all';
  String range = 'all';
  String? project;
  String text = '';
  int limit = 300;
  Timer? _deb;
  String? selectedOp;

  static const kinds = {
    'all': ('Everything', <String>{}),
    'added': ('Added', {'create'}),
    'completed': ('Completed', {'complete'}),
    'changed': ('Changed', {'update', 'move'}),
    'deleted': ('Deleted', {'delete'}),
    'restored': ('Restored', {'restore', 'uncomplete'}),
    'archived': ('Archived', {'archive', 'unarchive'}),
  };

  (int?, int?) get _range {
    final today = Day.today();
    int ms(Day d) => d.dt.millisecondsSinceEpoch;
    return switch (range) {
      'today' => (ms(today), null),
      'yesterday' => (ms(today.add(-1)), ms(today)),
      '7' => (ms(today.add(-6)), null),
      '30' => (ms(today.add(-29)), null),
      'year' => (ms(Day(today.y, 1, 1)), null),
      _ => (null, null),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([st, Nav.I]),
      builder: (context, _) {
        final (from, to) = _range;
        final ops = st.history(OpQuery(
          kinds: kinds[kind]!.$2,
          types: type == 'all' ? null : {type},
          project: project,
          text: text.isEmpty ? null : text,
          from: from,
          to: to,
          limit: limit,
        ));
        final total = st.historyCount();
        final items = <Widget>[];
        Day? last;
        for (final o in ops) {
          final d = Day.of(o.when);
          if (d != last) {
            items.add(Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
              child: Text('${fullDayLabel(d)} · ${dayLabel(d)}', style: ts(w: FontWeight.w700)),
            ));
            last = d;
          }
          items.add(_line(o));
        }
        if (ops.length >= limit) {
          items.add(Padding(
            padding: const EdgeInsets.all(12),
            child: Center(child: Btn('Show more', onTap: () => setState(() => limit += 300))),
          ));
        }
        final openTask = Nav.I.task;
        return Row(children: [
          Expanded(
            child: Container(
              color: tk.ground,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                PageHeader('History', '$total changes recorded, including what came from Todoist. Click one to see the task.'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final e in kinds.entries) Pill(e.value.$1, active: kind == e.key, onTap: () => setState(() => kind = e.key)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(children: [
                    Expanded(
                      child: Field(
                        hint: 'Search the history',
                        icon: Icons.search,
                        onChanged: (v) {
                          _deb?.cancel();
                          _deb = Timer(const Duration(milliseconds: 250), () => setState(() => text = v.trim()));
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Drop<String>(
                      value: type,
                      prefix: 'What: ',
                      items: const [('all', 'Everything'), (T.task, 'Tasks'), (T.project, 'Projects'), (T.section, 'Sections'), (T.comment, 'Comments'), (T.label, 'Labels'), (T.filter, 'Filters'), (T.reminder, 'Reminders'), (T.contract, 'Payments')],
                      onChanged: (v) => setState(() => type = v),
                    ),
                    const SizedBox(width: 8),
                    Drop<String?>(
                      value: project,
                      prefix: 'Project: ',
                      items: [(null, 'All'), (st.inbox.id, 'Inbox'), for (final p in st.allProjects.where((p) => !p.inbox)) (p.id, '${p.name}${p.deleted ? ' (deleted)' : ''}')],
                      onChanged: (v) => setState(() => project = v),
                    ),
                    const SizedBox(width: 8),
                    Drop<String>(
                      value: range,
                      prefix: 'When: ',
                      items: const [('all', 'Any time'), ('today', 'Today'), ('yesterday', 'Yesterday'), ('7', 'Last 7 days'), ('30', 'Last 30 days'), ('year', 'This year')],
                      onChanged: (v) => setState(() => range = v),
                    ),
                  ]),
                ),
                Expanded(
                  child: ops.isEmpty
                      ? EmptyState(icon: Icons.history, text: total == 0 ? 'Nothing has happened yet. Everything you do will be listed here.' : 'Nothing matches.')
                      : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: items),
                ),
              ]),
            ),
          ),
          if (openTask != null) ...[
            Container(width: 1, color: tk.line),
            SizedBox(width: cfg.detailWidth, child: TaskDetail(key: ValueKey('h$openTask'), id: openTask)),
          ],
        ]);
      },
    );
  }

  Widget _line(Op o) {
    final (icon, color) = opIcon(o);
    final (lead, name, rest) = describeOp(o);
    final tid = taskFor(o);
    final sel = selectedOp == o.id;
    final rec = st.get(o.type, o.eid);
    return Hoverable(
      builder: (h) => GestureDetector(
        onTap: () {
          setState(() => selectedOp = o.id);
          if (tid != null && st.task(tid) != null) {
            Nav.I.openTask(tid);
          } else if (o.type == T.project && rec != null && !rec.deleted) {
            Nav.I.openList('project:${o.eid}');
          } else if (o.type == T.contract) {
            Nav.I.go(PageId.payments);
          }
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: sel ? lk.tint(tk.ground, 0.12) : (h ? tk.panel : null),
              borderRadius: BorderRadius.circular(lk.rControl),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 48, child: Text(_time(o.ts), style: ts(c: tk.faint, size: 12, tab: true))),
              Icon(icon, size: 16 * sc, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '$lead ', style: ts(c: tk.sec)),
                  TextSpan(text: name, style: ts(w: FontWeight.w600)),
                  TextSpan(text: rest, style: ts(c: tk.sec)),
                ])),
              ),
              if (o.source == 'todoist') ...[const SizedBox(width: 8), TagChip('Todoist', tk.faint)],
              if (o.extra['undo'] == true) ...[const SizedBox(width: 8), TagChip('Undo', tk.faint)],
              if (rec != null && rec.deleted && (o.kind == 'delete')) ...[
                const SizedBox(width: 8),
                Btn('Restore', dense: true, icon: Icons.restore, onTap: () {
                  st.restore(rec);
                  toast('"${rec.title}" restored');
                }),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  String _time(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return timeLabel('${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}', h24: cfg.h24);
  }
}
