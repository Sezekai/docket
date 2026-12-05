import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import 'csvx.dart';
import 'dates.dart';
import 'jobs.dart';
import 'model.dart';
import 'paths.dart';
import 'store.dart';

const backupVersion = 1;

/// A full Docket backup: every change ever made (so the history comes too)
/// and every attachment. Importing one merges it: nothing is duplicated.
Future<String> exportBackup(Store store, String path, Job job) async {
  final tmpDir = await Directory.systemTemp.createTemp('docket-export');
  try {
    job.progress(0, total: 1000, detail: 'Writing the change history');
    final total = store.historyCount();
    final opsFile = File(p.join(tmpDir.path, 'ops.jsonl'));
    final sink = opsFile.openWrite();
    var n = 0;
    for (final op in store.allOps()) {
      sink.writeln(jsonEncode(op.toJson()));
      n++;
      if (n % 2000 == 0) {
        job.progress((400 * n / (total == 0 ? 1 : total)).round(), total: 1000, detail: 'Writing the change history: $n of $total');
        await Future<void>.delayed(Duration.zero);
        if (!await job.checkpoint()) break;
      }
    }
    await sink.close();
    final manifest = {
      'app': 'Docket',
      'version': backupVersion,
      'exported': DateTime.now().toIso8601String(),
      'device': store.device,
      'changes': n,
      'tasks': store.tasks.length,
      'projects': store.projects.length,
    };
    File(p.join(tmpDir.path, 'docket-backup.json')).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));

    // Attachments.
    final files = <(File, String)>[];
    final root = Directory(AppPaths.I.attachments);
    if (root.existsSync()) {
      for (final f in root.listSync(recursive: true).whereType<File>()) {
        if (f.path.endsWith('.part')) continue;
        files.add((f, p.relative(f.path, from: root.path)));
      }
    }
    final totalBytes = files.fold<int>(0, (s, f) => s + f.$1.lengthSync());
    final enc = ZipFileEncoder();
    final part = '$path.part';
    enc.create(part);
    await enc.addFile(File(p.join(tmpDir.path, 'docket-backup.json')), 'docket-backup.json');
    await enc.addFile(opsFile, 'ops.jsonl');
    var done = 0;
    for (var i = 0; i < files.length; i++) {
      if (!await job.checkpoint()) break;
      final (f, rel) = files[i];
      job.progress(400 + (590 * (totalBytes == 0 ? i / files.length : done / totalBytes)).round(),
          total: 1000, detail: 'Attachment ${i + 1} of ${files.length} · ${humanSize(done)} of ${humanSize(totalBytes)}');
      await enc.addFile(f, 'attachments/${rel.replaceAll('\\', '/')}');
      done += f.lengthSync();
    }
    await enc.close();
    final dest = uniquePath(path);
    await File(part).rename(dest);
    return dest;
  } finally {
    try {
      tmpDir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// Merges a backup into this Docket. Returns a summary.
Future<String> importBackup(Store store, String path, Job job) async {
  job.progress(0, total: 1000, detail: 'Opening ${p.basename(path)}');
  final input = InputFileStream(path);
  final zip = ZipDecoder().decodeStream(input);
  try {
    final manifest = zip.findFile('docket-backup.json');
    final ops = zip.findFile('ops.jsonl');
    if (manifest == null || ops == null) throw Exception('That file isn\'t a Docket backup.');
    final lines = const LineSplitter().convert(utf8.decode(ops.content));
    var added = 0;
    for (var start = 0; start < lines.length; start += 1000) {
      if (!await job.checkpoint()) break;
      job.progress((700 * start / (lines.isEmpty ? 1 : lines.length)).round(), total: 1000,
          detail: 'Merging changes: $start of ${lines.length}');
      store.batch(() {
        for (final l in lines.skip(start).take(1000)) {
          if (l.trim().isEmpty) continue;
          if (store.apply(Op.fromJson(jsonDecode(l) as Map), notify: false)) added++;
        }
      }, undoable: false);
      await Future<void>.delayed(Duration.zero);
    }
    final atts = zip.files.where((f) => f.isFile && f.name.startsWith('attachments/')).toList();
    var copied = 0;
    if (atts.isNotEmpty && AppPaths.I.ensureAttachments()) {
      for (var i = 0; i < atts.length; i++) {
        if (!await job.checkpoint()) break;
        job.progress(700 + (290 * i / atts.length).round(), total: 1000, detail: 'Attachment ${i + 1} of ${atts.length}');
        final rel = atts[i].name.substring('attachments/'.length);
        final dest = File(p.join(AppPaths.I.attachments, rel));
        if (dest.existsSync()) continue;
        dest.parent.createSync(recursive: true);
        await writeFileSafely(dest.path, atts[i].content);
        copied++;
      }
    }
    store.changed();
    return '$added new changes merged${copied > 0 ? ', $copied attachments added' : ''}';
  } finally {
    await input.close();
  }
}

String _dueText(Task t) {
  final d = t.due;
  if (d == null) return '';
  return [d.date.toString(), if (d.time != null) d.time!].join(' ');
}

/// Every task (open and completed) as a spreadsheet-friendly CSV.
String tasksCsv(Store store, {String? project, bool withDone = true}) {
  final rows = <List<Object?>>[
    ['Project', 'Section', 'Task', 'Description', 'Priority', 'Labels', 'Due', 'Repeats', 'Deadline', 'Duration (min)',
      'Completed', 'Completed at', 'Created', 'Parent task', 'ID'],
  ];
  final list = store.tasks.where((t) => (project == null || t.project == project) && (withDone || !t.done)).toList()
    ..sort((a, b) => store.placeOf(a).compareTo(store.placeOf(b)) != 0 ? store.placeOf(a).compareTo(store.placeOf(b)) : a.order.compareTo(b.order));
  String when(int? ms) => ms == null || ms == 0 ? '' : DateTime.fromMillisecondsSinceEpoch(ms).toIso8601String().substring(0, 16).replaceAll('T', ' ');
  for (final t in list) {
    rows.add([
      store.project(t.project)?.name ?? '',
      store.section(t.section)?.name ?? '',
      t.title,
      t.notes,
      'P${t.priority}',
      t.labels.join(', '),
      _dueText(t),
      t.due?.rule?.describe() ?? '',
      t.deadline?.toString() ?? '',
      t.duration ?? '',
      t.done ? 'Yes' : 'No',
      when(t.doneAt),
      when(t.created),
      store.task(t.parent)?.title ?? '',
      t.id,
    ]);
  }
  return toCsv(rows);
}

/// A project in Todoist's template CSV format (so it can go back into Todoist too).
String projectTemplateCsv(Store store, String projectId) {
  final rows = <List<Object?>>[
    ['TYPE', 'CONTENT', 'DESCRIPTION', 'PRIORITY', 'INDENT', 'AUTHOR', 'RESPONSIBLE', 'DATE', 'DATE_LANG', 'TIMEZONE', 'DURATION', 'DURATION_UNIT', 'DEADLINE', 'DEADLINE_LANG'],
  ];
  void addTasks(String? section) {
    void walk(String? parent, int indent) {
      final list = store.tasks.where((t) => t.project == projectId && t.section == section && t.parent == parent && !t.done).toList()
        ..sort((a, b) => a.order.compareTo(b.order));
      for (final t in list) {
        final content = [t.title, ...t.labels.map((l) => '@$l')].join(' ');
        final d = t.due;
        rows.add([
          'task', content, t.notes, 5 - t.priority, indent, '', '',
          d == null ? '' : (d.rule != null ? (d.text ?? d.rule!.describe()) : [d.date.toString(), if (d.time != null) d.time].join(' ')),
          'en', '', t.duration ?? '', t.duration == null ? '' : 'minute', t.deadline?.toString() ?? '', t.deadline == null ? '' : 'en',
        ]);
        walk(t.id, indent + 1);
      }
    }

    walk(null, 1);
  }

  addTasks(null);
  for (final s in store.sectionsOf(projectId)) {
    rows.add(['section', s.name, '', '', '', '', '', '', '', '', '', '', '', '']);
    addTasks(s.id);
  }
  return toCsv(rows);
}

/// Everything as plain JSON records (for other programs).
String everythingJson(Store store) {
  final out = <String, Object?>{
    'app': 'Docket',
    'exported': DateTime.now().toIso8601String(),
    'today': Day.today().toString(),
  };
  for (final type in T.all) {
    out['${type}s'] = [
      for (final r in store.raw(type).values)
        if (!r.deleted) {'id': r.id, ...r.f},
    ];
  }
  return const JsonEncoder.withIndent('  ').convert(out);
}
