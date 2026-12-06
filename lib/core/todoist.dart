import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'csvx.dart';
import 'dates.dart';
import 'jobs.dart';
import 'log.dart';
import 'model.dart';
import 'paths.dart';
import 'store.dart';

/// What an import brought in.
class ImportReport {
  int projects = 0, sections = 0, labels = 0, filters = 0, tasks = 0, completed = 0, comments = 0, reminders = 0;
  int history = 0, files = 0, updated = 0, skipped = 0;
  final List<String> notes = [];

  String summary() {
    final parts = <String>[
      if (tasks > 0) '$tasks tasks',
      if (completed > 0) '$completed completed tasks',
      if (projects > 0) '$projects projects',
      if (sections > 0) '$sections sections',
      if (labels > 0) '$labels labels',
      if (filters > 0) '$filters filters',
      if (comments > 0) '$comments comments',
      if (reminders > 0) '$reminders reminders',
      if (files > 0) '$files attachments',
      if (history > 0) '$history history entries',
      if (updated > 0) '$updated updated',
    ];
    return parts.isEmpty ? 'nothing new' : parts.join(', ');
  }
}

String tdId(Object? id) => 'td:$id';

/// Imports from Todoist: everything its API gives (open and completed tasks,
/// projects, sections, labels, filters, comments, attachments, reminders and
/// the activity log), and later the data-export ZIP for older history.
class TodoistImporter {
  TodoistImporter(this.store, {this.token, String? base}) : _base = base ?? 'https://api.todoist.com/api/v1';
  final Store store;
  final String? token;
  final ImportReport report = ImportReport();
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);

  /// Todoist id → Docket id for projects (Todoist's Inbox becomes Docket's).
  final Map<String, String> _proj = {};

  final String _base;

  // ---------------- HTTP ----------------

  Future<Object?> _get(String path, [Map<String, String>? q]) async {
    final uri = Uri.parse('$_base$path').replace(queryParameters: q);
    return _send(() => _http.getUrl(uri));
  }

  Future<Object?> _post(String path, Map<String, String> form) async {
    final body = form.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');
    return _send(() => _http.postUrl(Uri.parse('$_base$path')), body: body);
  }

  Future<Object?> _send(Future<HttpClientRequest> Function() open, {String? body}) async {
    for (var attempt = 0;; attempt++) {
      final req = await open();
      // Every header goes on before any of the body is written.
      req.headers.set('Authorization', 'Bearer $token');
      if (body != null) {
        req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
        req.write(body);
      }
      final res = await req.close().timeout(const Duration(seconds: 60));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode == 429 && attempt < 5) {
        final wait = int.tryParse(res.headers.value('retry-after') ?? '') ?? 30;
        AppLog.I.info('Todoist asked to slow down; waiting $wait s');
        await Future<void>.delayed(Duration(seconds: wait.clamp(1, 120)));
        continue;
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw Exception('Todoist didn\'t accept the API token. Copy it again from Todoist: Settings → Integrations → Developer.');
      }
      if (res.statusCode >= 500 && attempt < 3) {
        await Future<void>.delayed(Duration(seconds: 3 * (attempt + 1)));
        continue;
      }
      if (res.statusCode >= 400) {
        throw Exception('Todoist answered ${res.statusCode}: ${text.length > 200 ? text.substring(0, 200) : text}');
      }
      return text.isEmpty ? null : jsonDecode(text);
    }
  }

  // ---------------- the API import ----------------

  /// Everything from the API. Progress goes to [job] (out of 1000).
  Future<ImportReport> importApi(Job job) async {
    void prog(double f, String what) => job.progress((f * 1000).round(), total: 1000, detail: what);

    prog(0.01, 'Reading your projects, tasks and labels');
    final sync = await _post('/sync', {
      'sync_token': '*',
      'resource_types': jsonEncode(['all']),
    }) as Map;
    final user = sync['user'] as Map? ?? {};
    store.setMeta('todoist.user', jsonEncode({'email': user['email'], 'full_name': user['full_name'], 'joined_at': user['joined_at']}));
    if (!await job.checkpoint()) return report;

    // Archived projects aren't in the sync.
    prog(0.05, 'Reading archived projects');
    final archived = <Map>[];
    String? cursor;
    do {
      final r = await _get('/projects/archived', {'limit': '200', 'cursor': ?cursor}) as Map;
      archived.addAll((r['results'] as List? ?? const []).cast<Map>());
      cursor = r['next_cursor'] as String?;
    } while (cursor != null && await job.checkpoint());

    prog(0.08, 'Saving projects, sections, labels and filters');
    store.batch(() {
      _projects([...(sync['projects'] as List? ?? const []).cast<Map>(), ...archived]);
      _sections((sync['sections'] as List? ?? const []).cast<Map>());
      _labels((sync['labels'] as List? ?? const []).cast<Map>());
      _filters((sync['filters'] as List? ?? const []).cast<Map>());
      _items((sync['items'] as List? ?? const []).cast<Map>());
      _reminders([...(sync['reminders'] as List? ?? const []).cast<Map>(), ...(sync['reminders_location'] as List? ?? const []).cast<Map>()]);
    }, undoable: false);
    final notes = [
      ...(sync['notes'] as List? ?? const []).cast<Map>(),
      ...(sync['project_notes'] as List? ?? const []).cast<Map>(),
    ];

    // Completed tasks, three months at a time, back to when the account began.
    final joined = DateTime.tryParse(user['joined_at'] as String? ?? '')?.toLocal() ?? DateTime(2007, 1, 1);
    final windows = <(DateTime, DateTime)>[];
    var until = DateTime.now().add(const Duration(days: 1));
    while (until.isAfter(joined)) {
      final since = DateTime(until.year, until.month - 3, until.day);
      windows.add((since.isBefore(joined) ? joined.subtract(const Duration(days: 1)) : since, until));
      until = since;
    }
    final completed = <Map>[];
    for (var i = 0; i < windows.length; i++) {
      if (!await job.checkpoint()) return report;
      final (a, b) = windows[i];
      prog(0.12 + 0.4 * i / windows.length, 'Completed tasks: ${monthShort[a.month - 1]} ${a.year} to ${monthShort[b.month - 1]} ${b.year} (${completed.length} so far)');
      String? cur;
      do {
        final r = await _get('/tasks/completed/by_completion_date', {
          'since': a.toUtc().toIso8601String(),
          'until': b.toUtc().toIso8601String(),
          'limit': '200',
          'cursor': ?cur,
        }) as Map;
        completed.addAll((r['items'] as List? ?? const []).cast<Map>());
        cur = r['next_cursor'] as String?;
      } while (cur != null);
    }
    prog(0.52, 'Saving ${completed.length} completed tasks');
    // Completed tasks in projects Todoist no longer has go in one placeholder project.
    store.batch(() => _items(completed, completedList: true), undoable: false);

    // Comments on completed tasks aren't in the sync: fetched one task at a time.
    final withNotes = completed.where((c) => ((c['note_count'] as num?) ?? 0) > 0).toList();
    for (var i = 0; i < withNotes.length; i++) {
      if (!await job.checkpoint()) return report;
      prog(0.55 + 0.1 * i / (withNotes.isEmpty ? 1 : withNotes.length), 'Comments on completed tasks: ${i + 1} of ${withNotes.length}');
      String? cur;
      do {
        final r = await _get('/comments', {'task_id': '${withNotes[i]['id']}', 'limit': '200', 'cursor': ?cur}) as Map;
        notes.addAll((r['results'] as List? ?? const []).cast<Map>());
        cur = r['next_cursor'] as String?;
      } while (cur != null);
    }
    store.batch(() => _notes(notes), undoable: false);

    // The activity log (Todoist keeps 7 days of it on the free plan).
    prog(0.66, 'Reading the activity log');
    final acts = <Map>[];
    String? acur;
    do {
      if (!await job.checkpoint()) return report;
      final r = await _get('/activities', {'limit': '100', 'cursor': ?acur}) as Map;
      acts.addAll((r['results'] as List? ?? const []).cast<Map>());
      acur = r['next_cursor'] as String?;
      prog(0.66 + (acts.length / (acts.length + 400)) * 0.1, 'Activity log: ${acts.length} entries so far');
    } while (acur != null);
    store.batch(() => _activities(acts), undoable: false);
    store.batch(_synthesiseCompletions, undoable: false);

    // Attachments.
    await _downloadFiles(job, 0.78, 0.99);
    store.setMeta('todoist.lastImport', DateTime.now().toIso8601String());
    prog(0.99, 'Finishing');
    return report;
  }

  // ---------------- records ----------------

  String _color(Object? c) {
    if (c is String && c.startsWith('#')) return c;
    return todoistColors[c] ?? '#808080';
  }

  int? _ms(Object? iso) {
    if (iso is! String || iso.isEmpty) return null;
    return DateTime.tryParse(iso)?.millisecondsSinceEpoch;
  }

  /// Makes or updates a record from Todoist. Returns true if it was new.
  bool _upsert(String type, String id, Map<String, Object?> fields, {int? created}) {
    fields.removeWhere((k, v) => v == null && k != 'section' && k != 'parent');
    final existing = store.get(type, id);
    if (existing == null) {
      if (created != null) fields['created'] = created;
      store.create(type, fields, id: id, source: 'todoist', ts: created);
      return true;
    }
    final before = existing.f.length;
    store.update(existing, fields, source: 'todoist');
    if (existing.f.length != before) report.updated++;
    return false;
  }

  String projectId(Object? tdProject) {
    final k = '$tdProject';
    final mapped = _proj[k];
    if (mapped != null) return mapped;
    final existing = store.project(tdId(k));
    if (existing != null) return existing.id;
    // A project Todoist no longer has (deleted): its completed tasks still need a home.
    final id = tdId(k);
    _upsert(T.project, id, {'name': 'Deleted Todoist project', 'color': '#808080', 'archived': true, 'order': 9999.0, 'todoistId': k});
    _proj[k] = id;
    return id;
  }

  void _projects(List<Map> list) {
    for (final pr in list) {
      if (pr['is_deleted'] == true) continue;
      final tid = '${pr['id']}';
      if (pr['inbox_project'] == true) {
        _proj[tid] = store.inbox.id;
        store.update(store.inbox, {'todoistId': tid}, source: 'todoist');
        continue;
      }
      _proj[tid] = tdId(tid);
    }
    for (final pr in list) {
      if (pr['is_deleted'] == true || pr['inbox_project'] == true) continue;
      final tid = '${pr['id']}';
      final isNew = _upsert(T.project, tdId(tid), {
        'name': pr['name'],
        'color': _color(pr['color']),
        'parent': pr['parent_id'] == null ? null : _proj['${pr['parent_id']}'] ?? tdId(pr['parent_id']),
        'order': (pr['child_order'] as num?)?.toDouble() ?? 0,
        'favorite': pr['is_favorite'] == true,
        'archived': pr['is_archived'] == true,
        'collapsed': pr['is_collapsed'] == true,
        'view': pr['view_style'] ?? 'list',
        'notes': (pr['description'] as String?)?.isEmpty ?? true ? null : pr['description'],
        'todoistId': tid,
      }, created: _ms(pr['created_at']));
      if (isNew) report.projects++;
    }
  }

  void _sections(List<Map> list) {
    for (final s in list) {
      if (s['is_deleted'] == true) continue;
      if (_upsert(T.section, tdId(s['id']), {
        'name': s['name'],
        'project': projectId(s['project_id']),
        'order': ((s['section_order'] ?? s['order']) as num?)?.toDouble() ?? 0,
        'collapsed': s['is_collapsed'] == true,
        'archived': s['is_archived'] == true,
        'todoistId': '${s['id']}',
      }, created: _ms(s['added_at']))) {
        report.sections++;
      }
    }
  }

  void _labels(List<Map> list) {
    for (final l in list) {
      if (l['is_deleted'] == true) continue;
      // A label with the same name made in Docket is the same label.
      final same = store.labelNamed(l['name'] as String? ?? '');
      final id = same != null && same.todoistId == null ? same.id : tdId(l['id']);
      if (_upsert(T.label, id, {
        'name': l['name'],
        'color': _color(l['color']),
        'order': (l['item_order'] as num?)?.toDouble() ?? 0,
        'favorite': l['is_favorite'] == true,
        'todoistId': '${l['id']}',
      })) {
        report.labels++;
      }
    }
  }

  void _filters(List<Map> list) {
    for (final f in list) {
      if (f['is_deleted'] == true) continue;
      if (_upsert(T.filter, tdId(f['id']), {
        'name': f['name'],
        'query': f['query'],
        'color': _color(f['color']),
        'order': (f['item_order'] as num?)?.toDouble() ?? 0,
        'favorite': f['is_favorite'] == true,
        'todoistId': '${f['id']}',
      })) {
        report.filters++;
      }
    }
  }

  /// Todoist's due → Docket's, reading its repeat words with Docket's own reader.
  Map<String, Object?>? dueFrom(Object? d) {
    if (d is! Map) return null;
    final raw = d['date'] as String?;
    if (raw == null || raw.length < 10) return null;
    var day = Day.tryParse(raw)!;
    String? time;
    if (raw.length > 10) {
      var t = DateTime.tryParse(raw);
      if (t != null) {
        if (raw.endsWith('Z')) t = t.toLocal();
        day = Day.of(t);
        time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      }
    }
    Rule? rule;
    final text = d['string'] as String?;
    if (d['is_recurring'] == true && text != null) {
      final pd = parseDue(text);
      rule = pd?.rule;
      if (rule == null) {
        report.notes.add('Couldn\'t read the repeat "$text"; that task keeps its date but won\'t repeat until it\'s set again.');
      } else {
        rule.start = null;
      }
    }
    return Due(date: day, time: time, rule: rule, text: d['is_recurring'] == true ? text : null).toJson();
  }

  void _items(List<Map> list, {bool completedList = false}) {
    // Parents first, so sub-tasks find them.
    for (final it in list) {
      if (it['is_deleted'] == true) continue;
      final rawId = it['id'] ?? it['task_id'];
      if (rawId == null) continue;
      final id = tdId(rawId);
      final done = completedList || it['checked'] == true;
      final dur = it['duration'] as Map?;
      final mins = dur == null ? null : ((dur['amount'] as num?)?.toInt() ?? 0) * (dur['unit'] == 'day' ? 1440 : 1);
      final existed = store.task(id) != null;
      _upsert(T.task, id, {
        'title': it['content'],
        'notes': (it['description'] as String?)?.isEmpty ?? true ? null : it['description'],
        'project': projectId(it['project_id']),
        'section': it['section_id'] == null ? null : tdId(it['section_id']),
        'parent': it['parent_id'] == null ? null : tdId(it['parent_id']),
        'order': (it['child_order'] as num?)?.toDouble() ?? 0,
        'priority': 5 - ((it['priority'] as num?)?.toInt() ?? 1).clamp(1, 4),
        'labels': (it['labels'] as List?)?.cast<String>() ?? const <String>[],
        'due': dueFrom(it['due']),
        'deadline': (it['deadline'] as Map?)?['date'],
        'duration': mins,
        'done': done,
        'doneAt': done ? _ms(it['completed_at']) : null,
        'collapsed': it['is_collapsed'] == true,
        'todoistId': '$rawId',
      }, created: _ms(it['added_at']));
      if (!existed) {
        if (done) {
          report.completed++;
        } else {
          report.tasks++;
        }
      }
      for (final l in (it['labels'] as List? ?? const [])) {
        if (store.labelNamed(l as String) == null) {
          store.create(T.label, {'name': l, 'color': '#808080', 'order': store.nextOrder(store.labels)}, source: 'todoist');
          report.labels++;
        }
      }
    }
  }

  final List<(String, Map)> _filesToGet = [];

  void _notes(List<Map> list) {
    for (final n in list) {
      if (n['is_deleted'] == true) continue;
      final id = tdId(n['id']);
      final file = n['file_attachment'] as Map?;
      final isNew = _upsert(T.comment, id, {
        'task': n['item_id'] == null ? null : tdId(n['item_id']),
        'project': n['item_id'] == null && n['project_id'] != null ? projectId(n['project_id']) : null,
        'text': n['content'] ?? '',
        'posted': _ms(n['posted_at']),
        'todoistId': '${n['id']}',
      }, created: _ms(n['posted_at']));
      if (isNew) report.comments++;
      if (file != null && file['file_url'] != null) {
        final c = store.get(T.comment, id)!;
        if (c.f['file'] == null || (c.f['file'] as Map)['path'] == null) _filesToGet.add((id, file));
      }
    }
  }

  void _reminders(List<Map> list) {
    for (final r in list) {
      if (r['is_deleted'] == true) continue;
      final type = r['type'] as String? ?? 'relative';
      Map<String, Object?> f;
      if (type == 'location') {
        f = {
          'kind': 'location',
          'location': {
            'name': r['name'],
            'lat': double.tryParse('${r['loc_lat']}'),
            'lng': double.tryParse('${r['loc_long']}'),
            'radius': r['radius'],
            'trigger': r['loc_trigger'] == 'on_leave' ? 'leave' : 'enter',
          },
        };
      } else if (type == 'absolute') {
        final at = DateTime.tryParse((r['due'] as Map?)?['date'] as String? ?? '');
        if (at == null) continue;
        final l = (r['due']?['date'] as String).endsWith('Z') ? at.toLocal() : at;
        f = {'kind': 'at', 'at': '${Day.of(l)}T${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}'};
      } else {
        f = {'kind': 'before', 'minutes': (r['minute_offset'] as num?)?.toInt() ?? 0};
      }
      f['task'] = tdId(r['item_id']);
      f['todoistId'] = '${r['id']}';
      if (_upsert(T.reminder, tdId(r['id']), f)) report.reminders++;
    }
  }

  // ---------------- history ----------------

  static const _kinds = {
    'added': 'create',
    'updated': 'update',
    'completed': 'complete',
    'uncompleted': 'uncomplete',
    'deleted': 'delete',
    'archived': 'archive',
    'unarchived': 'unarchive',
    'moved': 'move',
  };
  static const _types = {'item': T.task, 'note': T.comment, 'project': T.project, 'section': T.section};

  final Set<String> _actCompletions = {};

  /// Todoist activity → history lines. Additions and completions of tasks
  /// Docket already has are covered by those tasks' own dates, so they're
  /// only kept when they add something (a repeating task's past completions).
  void _activities(List<Map> list) {
    for (final a in list) {
      final kind = _kinds[a['event_type']];
      final type = _types[a['object_type']];
      final ts = _ms(a['event_date']);
      if (kind == null || type == null || ts == null) continue;
      final eid = tdId(a['object_id']);
      final extra = (a['extra_data'] as Map?)?.cast<String, Object?>() ?? {};
      final rec = store.get(type, eid);
      if (kind == 'create' && rec != null) continue;
      if (kind == 'complete' && type == T.task) {
        final t = rec as Task?;
        if (t != null && t.done && !(t.due?.recurring ?? false) && t.doneAt != null && (t.doneAt! - ts).abs() < 120000) continue;
        _actCompletions.add('$eid@${ts ~/ 60000}');
      }
      final opId = 'td-act-${a['id'] ?? sha1.convert(utf8.encode('$kind$type$eid$ts')).toString()}';
      if (store.hasOp(opId)) continue;
      store.addHistory(store.makeHistoryOp(
        id: opId,
        kind: kind,
        type: type,
        eid: eid,
        ts: ts,
        title: (extra['content'] ?? extra['name'] ?? rec?.title ?? '') as String,
        extra: {
          if (kind == 'complete') 'occurrence': extra['due_date'] ?? extra['last_due_date'],
          if (rec is Task && (rec.due?.recurring ?? false)) 'recurring': true,
          'todoist': extra,
        }..removeWhere((k, v) => v == null),
      ));
      report.history++;
    }
  }

  /// History lines for when each completed task was completed (and added),
  /// for tasks the activity log no longer covers.
  void _synthesiseCompletions() {
    for (final t in store.allTasks.where((t) => t.todoistId != null && t.done && t.doneAt != null).toList()) {
      final key = '${t.id}@${t.doneAt! ~/ 60000}';
      if (_actCompletions.contains(key)) continue;
      final id = 'td-done-${t.todoistId}-${t.doneAt}';
      if (store.hasOp(id)) continue;
      store.addHistory(store.makeHistoryOp(id: id, kind: 'complete', type: T.task, eid: t.id, ts: t.doneAt!, title: t.title));
      report.history++;
    }
  }

  // ---------------- attachments ----------------

  Future<void> _downloadFiles(Job job, double from, double to) async {
    if (_filesToGet.isEmpty) return;
    if (!AppPaths.I.ensureAttachments()) {
      report.notes.add('The attachments folder ${AppPaths.I.attachments} can\'t be reached, so ${_filesToGet.length} attachments weren\'t downloaded. Run the import again once it\'s back.');
      return;
    }
    final totalBytes = _filesToGet.fold<int>(0, (s, f) => s + ((f.$2['file_size'] as num?)?.toInt() ?? 0));
    var got = 0;
    final started = DateTime.now();
    for (var i = 0; i < _filesToGet.length; i++) {
      if (!await job.checkpoint()) return;
      final (cid, file) = _filesToGet[i];
      final name = safeFileName(file['file_name'] as String? ?? 'attachment');
      final secs = DateTime.now().difference(started).inMilliseconds / 1000;
      final speed = secs > 0 ? got / secs : 0;
      job.progress((1000 * (from + (to - from) * (totalBytes > 0 ? got / totalBytes : i / _filesToGet.length))).round(),
          total: 1000,
          detail: 'Attachment ${i + 1} of ${_filesToGet.length}: $name · ${humanSize(got)} of ${humanSize(totalBytes)}'
              '${speed > 0 ? ' · ${humanSize(speed)}/s' : ''}');
      try {
        final rel = p.join('todoist', '${cid.replaceAll(':', '-')}-$name');
        final dest = p.join(AppPaths.I.attachments, rel);
        if (!File(dest).existsSync()) {
          final req = await _http.getUrl(Uri.parse(file['file_url'] as String));
          req.headers.set('Authorization', 'Bearer $token');
          final res = await req.close();
          if (res.statusCode >= 400) throw Exception('answered ${res.statusCode}');
          final tmp = File('$dest.part');
          await tmp.parent.create(recursive: true);
          final sink = tmp.openWrite();
          await for (final chunk in res) {
            sink.add(chunk);
            got += chunk.length;
          }
          await sink.close();
          await tmp.rename(dest);
        } else {
          got += File(dest).lengthSync();
        }
        final c = store.get(T.comment, cid)!;
        store.update(c, {
          'file': {
            'name': file['file_name'],
            'path': rel,
            'size': file['file_size'],
            'mime': file['file_type'],
            'url': file['file_url'],
          },
        }, source: 'todoist');
        report.files++;
      } catch (e) {
        final c = store.get(T.comment, cid)!;
        // Keep the link, so it can still be opened from Todoist.
        store.update(c, {
          'file': {'name': file['file_name'], 'size': file['file_size'], 'mime': file['file_type'], 'url': file['file_url']},
        }, source: 'todoist');
        AppLog.I.warn('Couldn\'t download the attachment $name: $e');
      }
    }
  }

  // ---------------- the data-export ZIP ----------------

  /// Adds what's in Todoist's account-data export: mostly older history.
  /// Things Docket already has (matched by their Todoist ids) aren't duplicated.
  Future<ImportReport> importExportZip(String path, Job job) async {
    job.progress(0, total: 1000, detail: 'Opening ${p.basename(path)}');
    final bytes = await File(path).readAsBytes();
    final files = <(String, List<int>)>[];
    void collect(Archive a, String prefix) {
      for (final f in a.files) {
        if (!f.isFile) continue;
        final name = '$prefix${f.name}';
        final data = f.content;
        if (name.toLowerCase().endsWith('.zip')) {
          try {
            collect(ZipDecoder().decodeBytes(data), '$name/');
          } catch (_) {}
        } else {
          files.add((name, data));
        }
      }
    }

    collect(ZipDecoder().decodeBytes(bytes), '');
    AppLog.I.info('Todoist export: ${files.length} files inside');
    final items = <Map>[], projects = <Map>[], sections = <Map>[], labels = <Map>[], filters = <Map>[], notes = <Map>[], acts = <Map>[];
    final csvs = <(String, String)>[];
    for (var i = 0; i < files.length; i++) {
      if (!await job.checkpoint()) return report;
      final (name, data) = files[i];
      job.progress((600 * i / files.length).round(), total: 1000, detail: 'Reading ${p.basename(name)} (${i + 1} of ${files.length})');
      final lower = name.toLowerCase();
      if (lower.endsWith('.csv')) {
        csvs.add((name, utf8.decode(data, allowMalformed: true)));
        continue;
      }
      if (!lower.endsWith('.json')) continue;
      Object? j;
      try {
        j = jsonDecode(utf8.decode(data, allowMalformed: true));
      } catch (_) {
        continue;
      }
      void walk(Object? x, [String key = '']) {
        if (x is List) {
          for (final e in x) {
            if (e is Map) {
              _classify(e, key, items, projects, sections, labels, filters, notes, acts);
            } else {
              walk(e, key);
            }
          }
        } else if (x is Map) {
          if (_classify(x, key, items, projects, sections, labels, filters, notes, acts)) return;
          for (final e in x.entries) {
            walk(e.value, '${e.key}');
          }
        }
      }

      walk(j, p.basenameWithoutExtension(lower));
    }
    job.progress(650, total: 1000, detail: 'Adding what\'s new');
    store.batch(() {
      // Projects are only added when Docket doesn't have them (the API import is newer).
      for (final pr in projects) {
        if (pr['inbox_project'] == true) _proj['${pr['id']}'] = store.inbox.id;
      }
      _projects(projects.where((pr) => store.project(tdId(pr['id'])) == null).toList());
      _sections(sections.where((s) => store.section(tdId(s['id'])) == null).toList());
      _labels(labels.where((l) => store.labelNamed('${l['name']}') == null).toList());
      _filters(filters.where((f) => store.get(T.filter, tdId(f['id'])) == null).toList());
      _items(items.where((it) => store.task(tdId(it['id'])) == null).toList());
      _notes(notes.where((n) => store.get(T.comment, tdId(n['id'])) == null).toList());
    }, undoable: false);
    job.progress(800, total: 1000, detail: 'Adding ${acts.length} history entries');
    store.batch(() => _activities(acts), undoable: false);
    store.batch(_synthesiseCompletions, undoable: false);
    // CSV project exports: only for projects Docket doesn't have at all.
    for (final (name, text) in csvs) {
      final pname = p.basenameWithoutExtension(name).replaceAll(RegExp(r'\s*\[\d+\]$'), '').trim();
      if (store.projects.any((x) => x.name.toLowerCase() == pname.toLowerCase())) {
        report.skipped++;
        continue;
      }
      final n = importTodoistCsv(store, text, projectName: pname);
      report.tasks += n;
    }
    await _downloadFiles(job, 0.9, 0.99);
    store.setMeta('todoist.exportImported', DateTime.now().toIso8601String());
    return report;
  }

  bool _classify(Map e, String key, List<Map> items, List<Map> projects, List<Map> sections, List<Map> labels, List<Map> filters,
      List<Map> notes, List<Map> acts) {
    if (e.containsKey('event_type') && e.containsKey('event_date')) {
      acts.add(e);
      return true;
    }
    if (e.containsKey('content') && (e.containsKey('item_id') || e.containsKey('posted_at'))) {
      notes.add(e);
      return true;
    }
    if (e.containsKey('content') && e.containsKey('project_id') && e.containsKey('id')) {
      items.add(e);
      return true;
    }
    if (e.containsKey('query') && e.containsKey('name')) {
      filters.add(e);
      return true;
    }
    if (e.containsKey('section_order') || (key.contains('section') && e.containsKey('project_id') && e.containsKey('name'))) {
      sections.add(e);
      return true;
    }
    if (e.containsKey('name') && (e.containsKey('view_style') || e.containsKey('inbox_project') || key.contains('project'))) {
      projects.add(e);
      return true;
    }
    if (e.containsKey('name') && e.containsKey('item_order') && key.contains('label')) {
      labels.add(e);
      return true;
    }
    return false;
  }

  void close() => _http.close(force: true);
}

/// Imports a Todoist project CSV (export or template) into a project.
/// Returns how many tasks were added.
int importTodoistCsv(Store store, String text, {String? projectId, String? projectName}) {
  final rows = parseCsv(text);
  if (rows.isEmpty) return 0;
  final head = rows.first.map((h) => h.trim().toUpperCase()).toList();
  int col(String n) => head.indexOf(n);
  final cType = col('TYPE'), cContent = col('CONTENT'), cDesc = col('DESCRIPTION'), cPri = col('PRIORITY'), cIndent = col('INDENT');
  final cDate = col('DATE'), cDur = col('DURATION'), cDurU = col('DURATION_UNIT'), cDeadline = col('DEADLINE');
  if (cContent < 0) return 0;
  var added = 0;
  store.batch(() {
    final pid = projectId ?? store.create(T.project, {'name': projectName ?? 'Imported', 'color': '#808080', 'order': store.nextOrder(store.projects)});
    String? section;
    final parents = <int, String>{};
    for (final r in rows.skip(1)) {
      String v(int c) => c >= 0 && c < r.length ? r[c].trim() : '';
      final type = v(cType).toLowerCase();
      final content = v(cContent);
      if (content.isEmpty) continue;
      if (type == 'section') {
        section = store.create(T.section, {'name': content, 'project': pid, 'order': store.nextOrder(store.sectionsOf(pid))});
        parents.clear();
        continue;
      }
      if (type == 'note') {
        final last = parents.isEmpty ? null : parents[parents.keys.reduce((a, b) => a > b ? a : b)];
        if (last != null) store.create(T.comment, {'task': last, 'text': content});
        continue;
      }
      if (type.isNotEmpty && type != 'task') continue;
      final indent = int.tryParse(v(cIndent)) ?? 1;
      final pri = int.tryParse(v(cPri)) ?? 1;
      // Labels are written into the content as @name in Todoist CSVs.
      final labels = RegExp(r'(?<=^|\s)@(\S+)').allMatches(content).map((m) => m.group(1)!).toList();
      final title = content.replaceAll(RegExp(r'(?<=^|\s)@\S+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
      final due = v(cDate).isEmpty ? null : parseDue(v(cDate));
      final dur = int.tryParse(v(cDur));
      final id = store.addTask(
        title: title,
        project: pid,
        section: section,
        parent: indent > 1 ? parents[indent - 1] : null,
        notes: v(cDesc),
        priority: 5 - pri.clamp(1, 4),
        labels: labels,
        due: due == null ? null : Due.fromParsed(due),
        deadline: Day.tryParse(v(cDeadline)),
        duration: dur == null ? null : (v(cDurU).toLowerCase() == 'day' ? dur * 1440 : dur),
      );
      parents[indent] = id;
      parents.removeWhere((k, _) => k > indent);
      added++;
    }
  });
  return added;
}
