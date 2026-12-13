import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/filterq.dart';
import '../core/model.dart';
import '../core/settings.dart';
import '../core/store.dart';
import 'common.dart';

/// One heading and its tasks in a list (a section, a day, a priority…).
class Group {
  Group(this.key, this.title, {this.sub, this.color, this.project, this.section, this.day, this.priority, this.label, this.canAdd = true, this.overdue = false});
  final String key;
  final String title;
  String? sub;
  final Color? color;
  final List<Task> tasks = [];

  /// What a task added under this heading gets.
  final String? project, section, label;
  final Day? day;
  final int? priority;
  final bool canAdd;
  final bool overdue;
}

/// What a list can do and how it groups by default.
class ListInfo {
  ListInfo({required this.groups, this.project, this.error, this.nested = false, this.defaultDay});
  final List<Group> groups;
  final Project? project;
  final String? error;

  /// Sub-tasks shown under their parents (project lists, sorted by hand).
  final bool nested;
  final Day? defaultDay;
}

int _sortCmp(Task a, Task b, String sort, Store s) {
  switch (sort) {
    case 'date':
      final da = a.due, db = b.due;
      if (da == null && db == null) return a.order.compareTo(b.order);
      if (da == null) return 1;
      if (db == null) return -1;
      final c = da.date.compareTo(db.date);
      if (c != 0) return c;
      if (da.time == null && db.time != null) return 1;
      if (db.time == null && da.time != null) return -1;
      return (da.time ?? '').compareTo(db.time ?? '');
    case 'priority':
      final c = a.priority.compareTo(b.priority);
      return c != 0 ? c : _sortCmp(a, b, 'date', s);
    case 'name':
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    case 'added':
      return a.created.compareTo(b.created);
    case 'done':
      return (b.doneAt ?? 0).compareTo(a.doneAt ?? 0);
  }
  // Manual: project order, then the task's own order.
  final pa = s.project(a.project), pb = s.project(b.project);
  if (a.project != b.project) {
    if (pa?.inbox ?? false) return -1;
    if (pb?.inbox ?? false) return 1;
    return (pa?.order ?? 0).compareTo(pb?.order ?? 0);
  }
  final sa = s.section(a.section)?.order ?? -1, sb = s.section(b.section)?.order ?? -1;
  if (sa != sb) return sa.compareTo(sb);
  return a.order.compareTo(b.order);
}

void sortTasks(List<Task> l, ViewPrefs v, Store s, {String? fallback}) {
  final sort = v.sort == 'manual' && fallback != null ? fallback : v.sort;
  l.sort((a, b) => _sortCmp(a, b, sort, s));
  if (v.desc) {
    final r = l.reversed.toList();
    l
      ..clear()
      ..addAll(r);
  }
}

bool _overdue(Task t, Day today, DateTime now) {
  final d = t.due;
  if (d == null) return false;
  return d.time != null ? d.at.isBefore(now) : d.date.isBefore(today);
}

/// Builds the headings and tasks for a list.
ListInfo buildList(String key, ViewPrefs v, {String search = ''}) {
  final s = Store.I;
  final now = DateTime.now();
  final today = Day.of(now);
  final pool = v.showDone ? s.tasks.where((t) {
    final p = s.project(t.project);
    return p == null || (!p.deleted && !p.archived);
  }).toList() : s.openTasks.toList();

  List<Group> regroup(List<Task> tasks, {required Group Function() single, String? fallbackSort}) {
    final g = v.group;
    if (g == 'project') {
      final by = <String, Group>{};
      for (final t in tasks) {
        final pr = s.project(t.project);
        by.putIfAbsent(t.project, () => Group('p${t.project}', pr?.name ?? 'Inbox', color: pr == null ? null : recColor(pr.color), project: t.project)).tasks.add(t);
      }
      final out = by.values.toList()
        ..sort((a, b) {
          final pa = s.project(a.project), pb = s.project(b.project);
          if (pa?.inbox ?? false) return -1;
          if (pb?.inbox ?? false) return 1;
          return (pa?.order ?? 0).compareTo(pb?.order ?? 0);
        });
      for (final x in out) {
        sortTasks(x.tasks, v, s, fallback: fallbackSort);
      }
      return out;
    }
    if (g == 'priority') {
      final out = [for (var p = 1; p <= 4; p++) Group('pri$p', p == 4 ? 'No priority' : 'Priority $p', color: priColor(p), priority: p)];
      for (final t in tasks) {
        out[t.priority - 1].tasks.add(t);
      }
      for (final x in out) {
        sortTasks(x.tasks, v, s, fallback: fallbackSort);
      }
      return out.where((x) => x.tasks.isNotEmpty).toList();
    }
    if (g == 'date') {
      final by = <String, Group>{};
      final overdue = Group('overdue', 'Overdue', overdue: true, canAdd: false);
      final none = Group('nodate', 'No date');
      for (final t in tasks) {
        final d = t.due;
        if (d == null) {
          none.tasks.add(t);
        } else if (!t.done && d.date.isBefore(today)) {
          overdue.tasks.add(t);
        } else {
          by.putIfAbsent(d.date.toString(), () => Group('d${d.date}', '${fullDayLabel(d.date)}', sub: dayLabel(d.date), day: d.date)).tasks.add(t);
        }
      }
      final days = by.values.toList()..sort((a, b) => a.day!.compareTo(b.day!));
      final out = [overdue, ...days, none];
      for (final x in out) {
        sortTasks(x.tasks, v, s, fallback: 'date');
      }
      return out.where((x) => x.tasks.isNotEmpty).toList();
    }
    if (g == 'label') {
      final by = <String, Group>{};
      final none = Group('nolabel', 'No label');
      for (final t in tasks) {
        if (t.labels.isEmpty) none.tasks.add(t);
        for (final l in t.labels) {
          final lab = s.labelNamed(l);
          by.putIfAbsent(l, () => Group('l$l', '@$l', color: lab == null ? null : recColor(lab.color), label: l)).tasks.add(t);
        }
      }
      final out = [...(by.values.toList()..sort((a, b) => a.title.compareTo(b.title))), none];
      for (final x in out) {
        sortTasks(x.tasks, v, s, fallback: fallbackSort);
      }
      return out.where((x) => x.tasks.isNotEmpty).toList();
    }
    final one = single();
    one.tasks.addAll(tasks);
    sortTasks(one.tasks, v, s, fallback: fallbackSort);
    return [one];
  }

  if (key == 'today') {
    final mine = pool.where((t) {
      if (t.done) return t.doneAt != null && Day.of(DateTime.fromMillisecondsSinceEpoch(t.doneAt!)) == today;
      return t.due != null && t.due!.date.compareTo(today) <= 0;
    }).toList();
    if (v.group == 'default') {
      final overdue = Group('overdue', 'Overdue', overdue: true, canAdd: false);
      final tg = Group('today', fullDayLabel(today), sub: 'Today', day: today);
      for (final t in mine) {
        if (!t.done && t.due!.date.isBefore(today)) {
          overdue.tasks.add(t);
        } else {
          tg.tasks.add(t);
        }
      }
      sortTasks(overdue.tasks, v, s, fallback: 'date');
      sortTasks(tg.tasks, v, s, fallback: 'date');
      return ListInfo(groups: [if (overdue.tasks.isNotEmpty) overdue, tg], defaultDay: today);
    }
    return ListInfo(groups: regroup(mine, single: () => Group('today', 'Today', day: today), fallbackSort: 'date'), defaultDay: today);
  }

  // Everything still to do: no date first, then overdue, then each day that
  // has something on it (days with nothing are left out).
  if (key == 'all') {
    if (v.group == 'default') {
      final none = Group('nodate', 'No date');
      final overdue = Group('overdue', 'Overdue', overdue: true, canAdd: false);
      final by = <Day, Group>{};
      for (final t in pool) {
        final d = t.due;
        if (d == null) {
          none.tasks.add(t);
        } else if (!t.done && d.date.isBefore(today)) {
          overdue.tasks.add(t);
        } else {
          by.putIfAbsent(d.date, () => Group('d${d.date}', fullDayLabel(d.date), sub: dayLabel(d.date), day: d.date)).tasks.add(t);
        }
      }
      final days = by.values.toList()..sort((a, b) => a.day!.compareTo(b.day!));
      sortTasks(none.tasks, v, s);
      sortTasks(overdue.tasks, v, s, fallback: 'date');
      for (final g in days) {
        sortTasks(g.tasks, v, s, fallback: 'date');
      }
      return ListInfo(groups: [if (none.tasks.isNotEmpty) none, if (overdue.tasks.isNotEmpty) overdue, ...days]);
    }
    return ListInfo(groups: regroup(pool, single: () => Group('all', ''), fallbackSort: 'date'));
  }

  // One section of a project.
  if (key.startsWith('section:')) {
    final sec = s.section(key.substring(8));
    if (sec == null) return ListInfo(groups: [], error: 'That section doesn\'t exist any more.');
    final pr = s.project(sec.project);
    final mine = pool.where((t) => t.section == sec.id).toList();
    final nested = v.group == 'default' && v.sort == 'manual';
    final top = nested ? mine.where((t) => t.parent == null || !mine.any((x) => x.id == t.parent)).toList() : mine;
    if (v.group == 'default') {
      final g = Group('s${sec.id}', '', project: sec.project, section: sec.id)..tasks.addAll(top);
      sortTasks(g.tasks, v, s);
      return ListInfo(groups: [g], project: pr, nested: nested);
    }
    return ListInfo(groups: regroup(top, single: () => Group('all', '', project: sec.project, section: sec.id)), project: pr);
  }

  if (key == 'inbox' || key.startsWith('project:')) {
    final pid = key == 'inbox' ? s.inbox.id : key.substring(8);
    final pr = s.project(pid);
    if (pr == null) return ListInfo(groups: [], error: 'That project doesn\'t exist any more.');
    final mine = pool.where((t) => t.project == pid || (v.showDone && t.project == pid)).toList();
    final nested = v.group == 'default' && v.sort == 'manual';
    final top = nested ? mine.where((t) => t.parent == null || !mine.any((x) => x.id == t.parent)).toList() : mine;
    if (v.group == 'default') {
      final groups = <Group>[Group('nosec', '', project: pid)];
      for (final sec in s.sectionsOf(pid)) {
        groups.add(Group('s${sec.id}', sec.name, project: pid, section: sec.id));
      }
      for (final t in top) {
        final g = groups.firstWhere((g) => g.section == t.section, orElse: () => groups.first);
        g.tasks.add(t);
      }
      for (final g in groups) {
        sortTasks(g.tasks, v, s);
      }
      return ListInfo(groups: groups, project: pr, nested: nested);
    }
    return ListInfo(groups: regroup(top, single: () => Group('all', '', project: pid)), project: pr);
  }

  if (key.startsWith('label:')) {
    final name = key.substring(6);
    final mine = pool.where((t) => t.labels.any((l) => l.toLowerCase() == name.toLowerCase())).toList();
    return ListInfo(groups: regroup(mine, single: () => Group('all', '', label: name), fallbackSort: 'date'));
  }

  if (key.startsWith('filter:')) {
    final f = s.get(T.filter, key.substring(7)) as Filter?;
    if (f == null) return ListInfo(groups: [], error: 'That filter doesn\'t exist any more.');
    try {
      final q = FilterQuery.parse(f.query);
      final res = q.run(s, now: now, includeDone: v.showDone);
      if (v.group != 'default' || res.length == 1) {
        final all = <Task>{for (final r in res) ...r.$2}.toList();
        return ListInfo(groups: regroup(all, single: () => Group('all', ''), fallbackSort: 'date'));
      }
      return ListInfo(groups: [
        for (final (label, tasks) in res)
          Group('q$label', label, canAdd: false)..tasks.addAll(tasks..sort((a, b) => _sortCmp(a, b, v.sort == 'manual' ? 'date' : v.sort, s))),
      ]);
    } on FormatException catch (e) {
      return ListInfo(groups: [], error: 'The filter "${f.query}" has a problem: ${e.message}');
    }
  }

  if (key.startsWith('search:') || key == 'search') {
    final q = (key.length > 7 ? key.substring(7) : search).toLowerCase().trim();
    final hits = s.tasks.where((t) {
      if (q.isEmpty) return false;
      if (t.title.toLowerCase().contains(q) || t.notes.toLowerCase().contains(q)) return true;
      return false;
    }).toList();
    final commentHits = s.comments.where((c) => c.task != null && c.text.toLowerCase().contains(q)).map((c) => c.task!).toSet();
    for (final id in commentHits) {
      final t = s.task(id);
      if (t != null && !t.deleted && !hits.contains(t)) hits.add(t);
    }
    final open = hits.where((t) => !t.done).toList();
    final done = hits.where((t) => t.done).toList()..sort((a, b) => (b.doneAt ?? 0).compareTo(a.doneAt ?? 0));
    sortTasks(open, v, s, fallback: 'date');
    return ListInfo(groups: [
      Group('open', 'Open', canAdd: false)..tasks.addAll(open),
      if (done.isNotEmpty) Group('done', 'Completed', canAdd: false)..tasks.addAll(done.take(200)),
    ]);
  }

  if (key == 'completed') {
    final done = s.tasks.where((t) => t.done).toList()..sort((a, b) => (b.doneAt ?? 0).compareTo(a.doneAt ?? 0));
    final by = <String, Group>{};
    for (final t in done.take(1500)) {
      final d = Day.of(DateTime.fromMillisecondsSinceEpoch(t.doneAt ?? t.updated));
      by.putIfAbsent(d.toString(), () => Group('c$d', fullDayLabel(d), sub: dayLabel(d), canAdd: false)).tasks.add(t);
    }
    return ListInfo(groups: by.values.toList());
  }
  return ListInfo(groups: [], error: 'Unknown list');
}

/// Overdue and today's open tasks: the count on the Tasks rail item.
int todayBadge() {
  final today = Day.today();
  return Store.I.openTasks.where((t) => t.due != null && t.due!.date.compareTo(today) <= 0).length;
}

/// Open tasks in a list, for the sidebar's counts.
int countFor(String key) {
  final s = Store.I;
  if (key == 'inbox') return s.openTasks.where((t) => t.project == s.inbox.id && t.parent == null).length;
  if (key == 'today') return todayBadge();
  if (key == 'all') return s.openTasks.length;
  if (key.startsWith('section:')) {
    final id = key.substring(8);
    return s.openTasks.where((t) => t.section == id && t.parent == null).length;
  }
  if (key.startsWith('project:')) {
    final id = key.substring(8);
    return s.openTasks.where((t) => t.project == id && t.parent == null).length;
  }
  if (key.startsWith('label:')) {
    final n = key.substring(6).toLowerCase();
    return s.openTasks.where((t) => t.labels.any((l) => l.toLowerCase() == n)).length;
  }
  return 0;
}

/// A payment, renewal, notice date or expiry within the next week.
bool paymentsAttention() {
  final today = Day.today();
  for (final c in Store.I.contracts) {
    if (c.archived) continue;
    for (final d in [c.next, c.end, c.noticeBy]) {
      if (d != null && !d.isBefore(today) && d.diff(today) <= 7) return true;
    }
  }
  return false;
}

/// Everything dated in the payments section, for the calendar.
class ContractDate {
  ContractDate(this.c, this.day, this.what);
  final Contract c;
  final Day day;

  /// 'next' (payment or renewal), 'end' (ends or expires), 'notice' (last day to give notice).
  final String what;

  String get label => switch (what) {
        'next' => c.kind == 'payment' ? 'Pay ${c.name}${c.amount == null ? '' : ' · ${money(c.amount!, c.currency)}'}' : '${c.name} renews',
        'end' => c.kind == 'expiry' ? '${c.name} expires' : '${c.name} ends',
        _ => 'Last day to cancel ${c.name}',
      };
}

/// Contract dates between [from] and [to] (inclusive), with repeating payments projected forward.
List<ContractDate> contractDates(Day from, Day to) {
  final out = <ContractDate>[];
  for (final c in Store.I.contracts) {
    if (c.archived) continue;
    var n = c.next;
    var guard = 0;
    while (n != null && !n.isAfter(to) && guard++ < 500) {
      if (!n.isBefore(from)) out.add(ContractDate(c, n, 'next'));
      final nx = c.after(n);
      if (nx == null || (c.end != null && nx.isAfter(c.end!))) break;
      n = nx;
    }
    final e = c.end;
    if (e != null && !e.isBefore(from) && !e.isAfter(to)) out.add(ContractDate(c, e, 'end'));
    final nb = c.noticeBy;
    if (nb != null && !nb.isBefore(from) && !nb.isAfter(to)) out.add(ContractDate(c, nb, 'notice'));
  }
  return out;
}

bool isOverdue(Task t) => _overdue(t, Day.today(), DateTime.now());
