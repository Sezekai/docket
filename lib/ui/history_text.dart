import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/quickadd.dart';
import '../core/store.dart';
import 'common.dart' show plainMarkdown;
import 'widgets.dart' show tk, lk;

/// Icons and colours for kinds of change.
(IconData, Color) opIcon(Op op) => switch (op.kind) {
      'create' => (Icons.add_circle_outline, Color.lerp(tk.ok, tk.sec, 0.3)!),
      'complete' => (Icons.check_circle, tk.ok),
      'uncomplete' => (Icons.radio_button_unchecked, tk.warn),
      'delete' => (Icons.delete_outline, tk.danger),
      'restore' => (Icons.restore, lk.acc),
      'move' => (Icons.drive_file_move_outline, tk.sec),
      'archive' => (Icons.archive_outlined, tk.sec),
      'unarchive' => (Icons.unarchive_outlined, tk.sec),
      'paid' => (Icons.payments_outlined, tk.ok),
      _ => (Icons.edit_outlined, tk.sec),
    };

String typeWord(String type) => switch (type) {
      T.task => 'task',
      T.project => 'project',
      T.section => 'section',
      T.label => 'label',
      T.filter => 'filter',
      T.comment => 'comment',
      T.reminder => 'reminder',
      T.contract => 'payment or contract',
      _ => type,
    };

const _fieldNames = {
  'title': 'name',
  'name': 'name',
  'notes': 'description',
  'due': 'date',
  'deadline': 'deadline',
  'priority': 'priority',
  'labels': 'labels',
  'project': 'project',
  'section': 'section',
  'parent': 'parent task',
  'duration': 'duration',
  'location': 'location',
  'order': 'position',
  'color': 'colour',
  'favorite': 'favourite',
  'archived': 'archived',
  'query': 'filter query',
  'text': 'text',
  'file': 'attachment',
  'view': 'layout',
  'collapsed': 'collapsed',
  'amount': 'amount',
  'next': 'next date',
  'end': 'end date',
  'freq': 'how often',
  'provider': 'provider',
  'account': 'account',
  'autoRenew': 'auto-renew',
  'notice': 'notice period',
  'remind': 'reminder days',
  'kind': 'kind',
  'currency': 'currency',
  'category': 'category',
  'files': 'documents',
  'minutes': 'minutes before',
  'at': 'time',
};

/// A field's value in words.
String valueText(String field, Object? v) {
  if (v == null || (v is String && v.isEmpty) || (v is List && v.isEmpty)) return 'none';
  switch (field) {
    case 'due':
      final d = Due.fromJson(v);
      if (d == null) return 'none';
      return '${fullDayLabel(d.date)}${d.time == null ? '' : ' ${d.time}'}${d.recurring ? ' (${d.text ?? d.rule!.describe()})' : ''}';
    case 'deadline':
    case 'next':
    case 'end':
      final d = Day.tryParse(v as String);
      return d == null ? '$v' : fullDayLabel(d);
    case 'priority':
      return v == 4 ? 'none' : 'P$v';
    case 'labels':
      return (v as List).map((e) => '@$e').join(' ');
    case 'project':
      return Store.I.project(v as String)?.name ?? 'a project';
    case 'section':
      return Store.I.section(v as String)?.name ?? 'a section';
    case 'parent':
      return Store.I.task(v as String)?.title ?? 'a task';
    case 'duration':
      return durationLabel((v as num).toInt());
    case 'location':
      return (v as Map)['name'] as String? ?? 'a place';
    case 'color':
      return colorNames[v] ?? '$v';
    case 'file':
      return (v as Map)['name'] as String? ?? 'a file';
    case 'files':
      return '${(v as List).length} documents';
    case 'notes':
    case 'text':
      final s = '$v'.replaceAll('\n', ' ');
      return s.length > 60 ? '"${s.substring(0, 60)}…"' : '"$s"';
    case 'favorite':
    case 'archived':
    case 'autoRenew':
    case 'collapsed':
      return v == true ? 'yes' : 'no';
  }
  return '$v';
}

/// One line of history in words: (lead, the thing's name, the rest).
(String, String, String) describeOp(Op op) {
  final what = typeWord(op.type);
  final name = op.title.isEmpty ? 'a $what' : plainMarkdown(op.title);
  final where = op.type == T.task ? _placeOf(op) : '';
  switch (op.kind) {
    case 'create':
      if (op.type == T.comment) return ('Commented on', plainMarkdown(_commentTask(op)), op.title.isEmpty ? '' : ': "${_short(plainMarkdown(op.title))}"');
      return ('Added the $what', name, where);
    case 'complete':
      final rec = op.extra['recurring'] == true;
      final occ = Day.tryParse(op.extra['occurrence'] as String?);
      final reason = op.extra['reason'] == 'parent completed' ? ' (with its parent)' : '';
      return ('Completed', name, '${rec && occ != null ? ' (the one due ${fullDayLabel(occ)})' : ''}$reason$where');
    case 'uncomplete':
      final reason = op.extra['reason'] == 'parent repeats' ? ' (its parent repeated)' : op.extra['reason'] == 'sub-task reopened' ? ' (a sub-task was reopened)' : '';
      return ('Reopened', name, reason);
    case 'delete':
      return ('Deleted the $what', name, '');
    case 'restore':
      return ('Restored the $what', name, '');
    case 'archive':
      return ('Archived', name, '');
    case 'unarchive':
      return ('Unarchived', name, '');
    case 'paid':
      return ('Paid', name, op.extra['amount'] == null ? '' : ' · ${op.extra['amount']}');
    case 'move':
      final to = op.set['project'] != null ? ' to ${valueText('project', op.set['project'])}' : (op.set['section'] != null ? ' to ${valueText('section', op.set['section'])}' : '');
      if (op.set.keys.every((k) => k == 'order')) return ('Reordered', name, '');
      return ('Moved', name, to);
  }
  // Updates: say what changed.
  final changes = <String>[];
  for (final k in op.set.keys) {
    if (k == 'updated' || k == 'order' || k == 'todoistId' || k == 'lastDone') continue;
    final f = _fieldNames[k] ?? k;
    if (op.old.isEmpty && op.source == 'todoist') {
      changes.add(f);
    } else {
      changes.add('$f from ${valueText(k, op.old[k])} to ${valueText(k, op.set[k])}');
    }
  }
  if (changes.isEmpty) {
    if (op.source == 'todoist' && op.extra['todoist'] is Map) return ('Changed the $what', name, ' (in Todoist)');
    return ('Changed the $what', name, op.set.keys.contains('order') ? ': position' : '');
  }
  return ('Changed', name, ': ${changes.join('; ')}');
}

String _short(String s) => s.length > 80 ? '${s.substring(0, 80)}…' : s;

String _placeOf(Op op) {
  final t = Store.I.task(op.eid);
  if (t == null) return '';
  return ' in ${Store.I.placeOf(t)}';
}

String _commentTask(Op op) {
  final c = Store.I.get(T.comment, op.eid) as Comment?;
  final t = Store.I.task(c?.task);
  if (t != null) return t.title;
  final p = Store.I.project(c?.project);
  return p?.name ?? 'a task';
}

/// The task (or other thing) a history line should open.
String? taskFor(Op op) {
  if (op.type == T.task) return op.eid;
  if (op.type == T.comment) return (Store.I.get(T.comment, op.eid) as Comment?)?.task;
  if (op.type == T.reminder) return (Store.I.get(T.reminder, op.eid) as Reminder?)?.task;
  return null;
}
