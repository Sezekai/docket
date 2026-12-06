import 'dates.dart';
import 'model.dart';
import 'store.dart';

/// Todoist's filter language: "(today | overdue) & #Work & !@waiting, p1".
/// A comma makes separate lists, each shown under its own heading.
class FilterQuery {
  FilterQuery._(this.parts);
  final List<(String, _Node)> parts;

  /// Reads a query; throws [FormatException] with a plain explanation.
  static FilterQuery parse(String q) {
    final pieces = _splitTop(q, ',');
    final parts = <(String, _Node)>[];
    for (final piece in pieces) {
      final t = piece.trim();
      if (t.isEmpty) continue;
      final p = _Parser(t);
      final n = p.parseOr();
      p.skipWs();
      if (!p.done) throw FormatException('Didn\'t understand "${t.substring(p.i)}"');
      parts.add((t, n));
    }
    if (parts.isEmpty) throw const FormatException('The filter is empty');
    return FilterQuery._(parts);
  }

  /// The tasks for each part of the query, in order.
  List<(String, List<Task>)> run(Store s, {DateTime? now, bool includeDone = false}) {
    final ctx = _Ctx(s, now ?? DateTime.now());
    final pool = includeDone ? s.tasks.where((t) => _live(s, t)).toList() : s.openTasks.toList();
    return [for (final (label, n) in parts) (label, pool.where((t) => n.eval(t, ctx)).toList())];
  }

  bool matches(Task t, Store s, {DateTime? now}) {
    final ctx = _Ctx(s, now ?? DateTime.now());
    return parts.any((p) => p.$2.eval(t, ctx));
  }

  static bool _live(Store s, Task t) {
    final p = s.project(t.project);
    return p == null || (!p.deleted && !p.archived);
  }
}

List<String> _splitTop(String s, String sep) {
  final out = <String>[];
  var depth = 0, start = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == '\\') {
      i++;
      continue;
    }
    if (c == '(') depth++;
    if (c == ')') depth--;
    if (c == sep && depth == 0) {
      out.add(s.substring(start, i));
      start = i + 1;
    }
  }
  out.add(s.substring(start));
  return out;
}

class _Ctx {
  _Ctx(this.s, this.now) : today = Day.of(now);
  final Store s;
  final DateTime now;
  final Day today;
  final Map<String, Set<String>> _subCache = {};

  /// A project and every project under it.
  Set<String> withSubs(String id) => _subCache[id] ??= () {
        final out = <String>{id};
        void walk(String pid) {
          for (final p in s.projects.where((p) => p.parent == pid)) {
            if (out.add(p.id)) walk(p.id);
          }
        }

        walk(id);
        return out;
      }();
}

abstract class _Node {
  bool eval(Task t, _Ctx c);
}

class _And extends _Node {
  _And(this.a, this.b);
  final _Node a, b;
  @override
  bool eval(Task t, _Ctx c) => a.eval(t, c) && b.eval(t, c);
}

class _Or extends _Node {
  _Or(this.a, this.b);
  final _Node a, b;
  @override
  bool eval(Task t, _Ctx c) => a.eval(t, c) || b.eval(t, c);
}

class _Not extends _Node {
  _Not(this.a);
  final _Node a;
  @override
  bool eval(Task t, _Ctx c) => !a.eval(t, c);
}

class _Term extends _Node {
  _Term(this.fn);
  final bool Function(Task t, _Ctx c) fn;
  @override
  bool eval(Task t, _Ctx c) => fn(t, c);
}

class _Parser {
  _Parser(this.s);
  final String s;
  int i = 0;
  bool get done => i >= s.length;

  void skipWs() {
    while (i < s.length && s[i] == ' ') {
      i++;
    }
  }

  _Node parseOr() {
    var n = parseAnd();
    skipWs();
    while (!done && s[i] == '|') {
      i++;
      n = _Or(n, parseAnd());
      skipWs();
    }
    return n;
  }

  _Node parseAnd() {
    var n = parseNot();
    skipWs();
    while (!done && s[i] == '&') {
      i++;
      n = _And(n, parseNot());
      skipWs();
    }
    return n;
  }

  _Node parseNot() {
    skipWs();
    if (done) throw const FormatException('Something is missing at the end');
    if (s[i] == '!' && !(s.startsWith('!/', i))) {
      i++;
      return _Not(parseNot());
    }
    if (s.startsWith('!/', i)) {
      i++;
      return _Not(parseNot());
    }
    if (s[i] == '(') {
      i++;
      final n = parseOr();
      skipWs();
      if (done || s[i] != ')') throw const FormatException('A bracket "(" isn\'t closed');
      i++;
      return n;
    }
    final start = i;
    // A backslash keeps the next character as part of a name: #Personal \& Home.
    final buf = StringBuffer();
    while (!done && !'&|)'.contains(s[i])) {
      if (s[i] == '\\' && i + 1 < s.length) {
        buf.write(s[i + 1]);
        i += 2;
        continue;
      }
      buf.write(s[i]);
      i++;
    }
    final term = buf.toString().trim();
    if (term.isEmpty) throw FormatException('Something is missing near "${s.substring(start)}"');
    return _term(term);
  }
}

RegExp _wild(String pattern) =>
    RegExp('^${pattern.split('*').map(RegExp.escape).join('.*')}\$', caseSensitive: false);

/// A date phrase, or a relative one like "-3 days" / "+2 weeks".
Day? _date(String s, _Ctx c) {
  s = s.trim();
  final rel = RegExp(r'^([+-])\s?(\d+)\s?(days?|weeks?|months?|years?)$').firstMatch(s);
  if (rel != null) {
    final k = int.parse(rel.group(2)!) * (rel.group(1) == '-' ? -1 : 1);
    final u = rel.group(3)!;
    if (u.startsWith('d')) return c.today.add(k);
    if (u.startsWith('w')) return c.today.add(7 * k);
    if (u.startsWith('m')) return c.today.addMonths(k);
    return c.today.addMonths(12 * k);
  }
  final p = parseDue(s, now: c.now);
  if (p == null || p.date == null || p.rule != null) return null;
  return p.date;
}

Day? _due(Task t) => t.due?.date;

_Node _term(String raw) {
  final term = raw.trim();
  final l = term.toLowerCase();
  bool dueIs(Task t, Day d) => _due(t) == d;

  switch (l) {
    case 'all':
    case 'view all':
      return _Term((t, c) => true);
    case 'today':
    case 'tod':
      return _Term((t, c) => dueIs(t, c.today));
    case 'tomorrow':
    case 'tom':
      return _Term((t, c) => dueIs(t, c.today.add(1)));
    case 'yesterday':
      return _Term((t, c) => dueIs(t, c.today.add(-1)));
    case 'overdue':
    case 'od':
      return _Term((t, c) {
        final d = t.due;
        if (d == null) return false;
        if (d.time != null) return d.at.isBefore(c.now);
        return d.date.isBefore(c.today);
      });
    case 'no date':
    case 'no due date':
      return _Term((t, c) => t.due == null);
    case 'no time':
      return _Term((t, c) => t.due != null && t.due!.time == null);
    case 'recurring':
      return _Term((t, c) => t.due?.recurring ?? false);
    case 'no deadline':
      return _Term((t, c) => t.deadline == null);
    case 'no labels':
    case 'no label':
      return _Term((t, c) => t.labels.isEmpty);
    case 'no priority':
      return _Term((t, c) => t.priority == 4);
    case 'subtask':
    case 'subtasks':
      return _Term((t, c) => t.parent != null);
    case 'no section':
      return _Term((t, c) => t.section == null);
    case 'has deadline':
    case 'has: deadline':
    case 'deadline':
      return _Term((t, c) => t.deadline != null);
    case 'no description':
      return _Term((t, c) => t.notes.trim().isEmpty);
    case 'has description':
      return _Term((t, c) => t.notes.trim().isNotEmpty);
    case 'shared':
    case 'assigned':
      return _Term((t, c) => false);
    case 'this week':
      return _Term((t, c) {
        final d = _due(t);
        if (d == null) return false;
        final ws = weekStartOf(c.today, c.s.weekStart);
        return !d.isBefore(ws) && d.isBefore(ws.add(7));
      });
    case 'next week':
      return _Term((t, c) {
        final d = _due(t);
        if (d == null) return false;
        final ws = weekStartOf(c.today, c.s.weekStart).add(7);
        return !d.isBefore(ws) && d.isBefore(ws.add(7));
      });
  }
  var m = RegExp(r'^(?:p|priority\s*:?\s*)([1-4])$').firstMatch(l);
  if (m != null) {
    final p = int.parse(m.group(1)!);
    return _Term((t, c) => t.priority == p);
  }
  // "7 days", "next 7 days".
  m = RegExp(r'^(?:next )?(\d+) days?$').firstMatch(l);
  if (m != null) {
    final n = int.parse(m.group(1)!);
    return _Term((t, c) {
      final d = _due(t);
      return d != null && !d.isBefore(c.today) && d.isBefore(c.today.add(n));
    });
  }
  // "due before: …", "date after: …", "created before: …", "deadline: …".
  m = RegExp(r'^(due|date|created|added|deadline|completed)(?: (before|after))?:\s*(.+)$').firstMatch(l);
  if (m != null) {
    final field = m.group(1)!, cmp = m.group(2), what = m.group(3)!;
    return _Term((t, c) {
      final target = _date(what, c);
      if (target == null) return false;
      Day? v;
      switch (field) {
        case 'due':
        case 'date':
          v = _due(t);
        case 'created':
        case 'added':
          v = t.created == 0 ? null : Day.of(DateTime.fromMillisecondsSinceEpoch(t.created));
        case 'deadline':
          v = t.deadline;
        case 'completed':
          v = t.doneAt == null ? null : Day.of(DateTime.fromMillisecondsSinceEpoch(t.doneAt!));
      }
      if (v == null) return false;
      if (cmp == 'before') return v.isBefore(target);
      if (cmp == 'after') return v.isAfter(target);
      return v == target;
    });
  }
  m = RegExp(r'^search:\s*(.+)$', caseSensitive: false).firstMatch(term);
  if (m != null) {
    final q = m.group(1)!.toLowerCase();
    return _Term((t, c) => t.title.toLowerCase().contains(q) || t.notes.toLowerCase().contains(q));
  }
  // ##Project (with its sub-projects), #Project.
  if (term.startsWith('##')) {
    final re = _wild(term.substring(2).trim());
    return _Term((t, c) {
      for (final p in c.s.projects) {
        if (re.hasMatch(p.name) && c.withSubs(p.id).contains(t.project)) return true;
      }
      return false;
    });
  }
  if (term.startsWith('#')) {
    final re = _wild(term.substring(1).trim());
    return _Term((t, c) => re.hasMatch(c.s.project(t.project)?.name ?? ''));
  }
  if (term.startsWith('/')) {
    final name = term.substring(1).trim();
    if (name == '*') return _Term((t, c) => t.section != null);
    final re = _wild(name);
    return _Term((t, c) => re.hasMatch(c.s.section(t.section)?.name ?? ''));
  }
  if (term.startsWith('@')) {
    final re = _wild(term.substring(1).trim());
    return _Term((t, c) => t.labels.any(re.hasMatch));
  }
  if (l.startsWith('assigned to') || l.startsWith('assigned by') || l.startsWith('added by')) {
    // No shared projects in Docket: everything is yours.
    return _Term((t, c) => l.contains('me'));
  }
  // A plain date: "jan 5", "friday", "next monday".
  final probe = parseDue(term, now: DateTime(2000));
  if (probe != null && probe.rule == null && probe.date != null) {
    return _Term((t, c) {
      final d = _date(term, c);
      return d != null && dueIs(t, d);
    });
  }
  throw FormatException('"$term" isn\'t something a filter understands');
}
