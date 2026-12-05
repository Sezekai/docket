import 'dates.dart';
import 'model.dart';
import 'store.dart';

/// A recognised piece of a Quick Add line, for highlighting.
class QaToken {
  QaToken(this.start, this.end, this.kind, this.label);
  final int start, end;

  /// 'date', 'project', 'section', 'label', 'priority', 'deadline', 'duration', 'reminder'.
  final String kind;
  final String label;
}

/// What a Quick Add line means: "Pay rent every 1st #Home @bills p1".
class QuickAdd {
  String title = '';
  String? project;
  String? section;
  final List<String> labels = [];
  int priority = 4;
  ParsedDue? due;
  Day? deadline;
  int? duration;

  /// Reminders: minutes before (int) or a date and time ('YYYY-MM-DDTHH:MM').
  final List<Object> reminders = [];
  final List<QaToken> tokens = [];
}

/// Reads a Quick Add line. [skipDate] keeps a date phrase as plain words
/// (when the person has turned the detected date off).
QuickAdd parseQuickAdd(String text, Store store, {DateTime? now, DateOpts opts = const DateOpts(), bool skipDate = false, String? defaultProject}) {
  final q = QuickAdd();
  final used = List<bool>.filled(text.length, false);
  void mark(int a, int b, String kind, String label) {
    for (var i = a; i < b; i++) {
      used[i] = true;
    }
    q.tokens.add(QaToken(a, b, kind, label));
  }

  bool free(int a, int b) {
    for (var i = a; i < b; i++) {
      if (used[i]) return false;
    }
    return true;
  }

  final lower = text.toLowerCase();
  bool boundaryBefore(int i) => i == 0 || text[i - 1] == ' ';
  bool boundaryAfter(int i) => i >= text.length || text[i] == ' ' || text[i] == ',';

  // #Project: the longest project name that follows.
  final projects = store.projects.where((p) => !p.archived).toList()..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (var i = text.indexOf('#'); i >= 0; i = text.indexOf('#', i + 1)) {
    if (!boundaryBefore(i)) continue;
    for (final pr in projects) {
      final n = pr.name.toLowerCase();
      if (n.isEmpty) continue;
      if (lower.startsWith(n, i + 1) && boundaryAfter(i + 1 + n.length) && free(i, i + 1 + n.length)) {
        q.project = pr.id;
        mark(i, i + 1 + n.length, 'project', pr.name);
        break;
      }
    }
  }
  final pid = q.project ?? defaultProject ?? store.inbox.id;

  // /Section, inside that project.
  final secs = store.sectionsOf(pid)..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (var i = text.indexOf('/'); i >= 0; i = text.indexOf('/', i + 1)) {
    if (!boundaryBefore(i)) continue;
    for (final s in secs) {
      final n = s.name.toLowerCase();
      if (lower.startsWith(n, i + 1) && boundaryAfter(i + 1 + n.length) && free(i, i + 1 + n.length)) {
        q.section = s.id;
        mark(i, i + 1 + n.length, 'section', s.name);
        break;
      }
    }
  }

  // @labels: existing ones by name (they may contain spaces), new ones up to a space.
  final labels = store.labels.toList()..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (var i = text.indexOf('@'); i >= 0; i = text.indexOf('@', i + 1)) {
    if (!boundaryBefore(i) || !free(i, i + 1)) continue;
    var found = false;
    for (final l in labels) {
      final n = l.name.toLowerCase();
      if (lower.startsWith(n, i + 1) && boundaryAfter(i + 1 + n.length)) {
        if (!q.labels.contains(l.name)) q.labels.add(l.name);
        mark(i, i + 1 + n.length, 'label', l.name);
        found = true;
        break;
      }
    }
    if (!found) {
      final m = RegExp(r'@([^\s@#]+)').matchAsPrefix(text, i);
      if (m != null) {
        final name = m.group(1)!.replaceAll(RegExp(r'[,.;]+$'), '');
        if (name.isNotEmpty) {
          if (!q.labels.contains(name)) q.labels.add(name);
          mark(i, i + 1 + name.length, 'label', name);
        }
      }
    }
  }

  // p1–p4.
  for (final m in RegExp(r'(?<=^|\s)[pP]([1-4])(?=$|\s)').allMatches(text)) {
    if (!free(m.start, m.end)) continue;
    q.priority = int.parse(m.group(1)!);
    mark(m.start, m.end, 'priority', 'Priority ${m.group(1)}');
  }

  // {deadline}.
  for (final m in RegExp(r'\{([^}]*)\}').allMatches(text)) {
    final d = parseDue(m.group(1)!, now: now, opts: opts);
    if (d?.date != null) {
      q.deadline = d!.date;
      mark(m.start, m.end, 'deadline', 'Deadline ${dayLabel(d.date!, now: now)}');
    }
  }

  // "for 30 min", "for 1h30m", "for 2 hours".
  for (final m in RegExp(r'(?<=^|\s)for (\d+(?:\.\d+)?)\s?(h|hr|hrs|hours?|m|min|mins|minutes?)(?:\s?(\d+)\s?(m|min|mins|minutes?))?(?=$|\s)', caseSensitive: false)
      .allMatches(text)) {
    if (!free(m.start, m.end)) continue;
    final n = double.parse(m.group(1)!);
    var mins = m.group(2)!.toLowerCase().startsWith('h') ? (n * 60).round() : n.round();
    if (m.group(3) != null) mins += int.parse(m.group(3)!);
    q.duration = mins;
    mark(m.start, m.end, 'duration', durationLabel(mins));
  }

  // Reminders: "!30m" before, "!2h" before, "!5pm" at a time.
  for (final m in RegExp(r'(?<=^|\s)!(\S+)').allMatches(text)) {
    if (!free(m.start, m.end)) continue;
    final v = m.group(1)!.toLowerCase();
    final before = RegExp(r'^(\d+)\s?(m|min|h|hr|d)$').firstMatch(v);
    if (before != null) {
      final k = int.parse(before.group(1)!);
      final mins = before.group(2)!.startsWith('h') ? k * 60 : (before.group(2) == 'd' ? k * 1440 : k);
      q.reminders.add(mins);
      mark(m.start, m.end, 'reminder', 'Reminder ${durationLabel(mins)} before');
      continue;
    }
    final at = parseDue(v, now: now, opts: opts);
    if (at?.date != null && at!.time != null) {
      q.reminders.add('${at.date}T${at.time}');
      mark(m.start, m.end, 'reminder', 'Reminder ${dayLabel(at.date!, now: now)} ${at.time}');
    }
  }

  // The date, from what's left.
  if (!skipDate) {
    final masked = String.fromCharCodes([for (var i = 0; i < text.length; i++) used[i] ? 32 : text.codeUnitAt(i)]);
    final f = findDue(masked, now: now, opts: opts);
    if (f != null) {
      q.due = f.$3;
      final d = f.$3;
      final label = [
        if (d.date != null) dayLabel(d.date!, now: now),
        if (d.time != null) d.time!,
        if (d.rule != null) '(${d.rule!.describe()})',
      ].join(' ');
      mark(f.$1, f.$2, 'date', label);
    }
  }

  final title = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (!used[i]) title.write(text[i]);
  }
  q.title = title.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  q.tokens.sort((a, b) => a.start.compareTo(b.start));
  return q;
}

String durationLabel(int mins) {
  if (mins < 60) return '$mins min';
  final h = mins ~/ 60, m = mins % 60;
  if (mins % 1440 == 0) return '${mins ~/ 1440} d';
  return m == 0 ? '$h h' : '$h h $m min';
}

/// Saves a Quick Add as a task. Returns its id.
String saveQuickAdd(QuickAdd q, Store store, {String notes = '', String? project, String? section, String? parent}) {
  return store.batch(() {
    final id = store.addTask(
      title: q.title,
      project: q.project ?? project,
      section: q.section ?? (q.project == null ? section : null),
      parent: parent,
      notes: notes,
      priority: q.priority,
      labels: q.labels,
      due: q.due == null ? null : Due.fromParsed(q.due!),
      deadline: q.deadline,
      duration: q.duration,
    );
    for (final r in q.reminders) {
      store.create(T.reminder, r is int ? {'task': id, 'kind': 'before', 'minutes': r} : {'task': id, 'kind': 'at', 'at': r});
    }
    return id;
  });
}
