import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:docket/core/model.dart';
import 'package:docket/core/store.dart';
import 'package:docket/core/todoist.dart';
import 'package:flutter_test/flutter_test.dart';

/// Makes a small export ZIP in Todoist's real layout (archive/*.json).
String makeZip(Directory dir, {required List<Map> items, List<Map> acts = const [], List<Map> done = const [], List<Map> labels = const []}) {
  final a = Archive();
  void add(String name, Object j) {
    final b = utf8.encode(jsonEncode(j));
    a.addFile(ArchiveFile('archive/$name', b.length, b));
  }

  add('items_0000.json', items);
  add('activities_0000.json', acts);
  add('completion_history_0000.json', done);
  add('labels_0000.json', labels);
  add('projects_0000.json', [
    [
      {'id': 'INBOX', 'name': 'Inbox', 'is_user_inbox': true},
    ],
  ]);
  final path = '${dir.path}/export.zip';
  File(path).writeAsBytesSync(ZipEncoder().encode(a));
  return path;
}

Map item(String id, String title, {bool completed = false, List<String> labels = const []}) => {
      'id': id,
      'content': title,
      'project_id': 'INBOX',
      'is_completed': completed,
      'is_deleted': false,
      'date_added': '2025-01-01T10:00:00Z',
      if (completed) 'date_completed': '2025-02-01T10:00:00Z',
      'labels': labels,
      'priority': 1,
    };

/// Everything about a task that the export must never change.
String snap(Store s, String id) {
  final t = s.task(id)!;
  return jsonEncode({'title': t.title, 'done': t.done, 'deleted': t.deleted, 'due': t.due?.date.toString(), 'priority': t.priority, 'labels': t.labels, 'project': t.project});
}

void main() {
  late Directory dir;
  late Store s;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('docket-export');
    s = Store.open('${dir.path}/d.db');
  });
  tearDown(() {
    s.close();
    dir.deleteSync(recursive: true);
  });

  test('the export never re-adds, re-opens or changes what Docket has', () {
    // As if the API import brought these in, then the user changed things.
    for (final (id, title) in [('A', 'Kept'), ('B', 'Deleted later'), ('C', 'Completed later'), ('D', 'Renamed later')]) {
      s.create(T.task, {'title': title, 'project': s.inbox.id, 'todoistId': id}, id: 'td:$id');
    }
    s.create(T.label, {'name': 'old', 'color': '#808080'});
    s.delete(s.task('td:B')!);
    s.complete(s.task('td:C')!);
    s.update(s.task('td:D')!, {'title': 'New name', 'priority': 1});
    s.delete(s.labelNamed('old')!);
    final before = {for (final id in ['A', 'B', 'C', 'D']) id: snap(s, 'td:$id')};
    final labelsBefore = s.labels.length;

    final zip = makeZip(dir, items: [
      item('A', 'Kept', labels: ['old']),
      item('B', 'Deleted later'),
      item('C', 'Completed later'),
      item('D', 'Old name'),
      item('E', 'Done long ago', completed: true, labels: ['old']),
      item('F', 'Never seen, still open'),
    ], acts: [
      {'id': 1, 'event_type': 'completed', 'event_date': '2024-05-01T09:00:00Z', 'object_type': 'item', 'object_id': 'A', 'extra_data': {'content': 'Kept'}},
      {'id': 2, 'event_type': 'updated', 'event_date': '2024-05-02T09:00:00Z', 'object_type': 'item', 'object_id': 'D', 'extra_data': {'content': 'Old name'}},
    ], done: [
      {'item_id': 'A', 'content': 'Kept', 'completed_at': '2024-04-01T09:00:00Z', 'project_id': 'INBOX'},
      // The same completion as activity 1: listed once.
      {'item_id': 'A', 'content': 'Kept', 'completed_at': '2024-05-01T09:00:30Z', 'project_id': 'INBOX'},
    ], labels: [
      {'id': 'L', 'name': 'old', 'color': 'red'},
    ]);

    final imp = TodoistImporter(s);
    final plan = imp.planExport(zip);
    expect(plan.doneTasks.length, 1);
    expect(plan.openTasks.length, 1);
    expect(plan.history.length, 3);
    final r = imp.applyExport(plan);

    // Nothing the user has changed is different.
    for (final id in ['A', 'B', 'C', 'D']) {
      expect(snap(s, 'td:$id'), before[id], reason: 'task $id');
    }
    // No label came back; the open task Docket never had wasn't added.
    expect(s.labels.length, labelsBefore);
    expect(s.task('td:F'), isNull);
    // Only the old completed task and history were added.
    expect(s.task('td:E')!.done, isTrue);
    expect(s.task('td:E')!.labels, isEmpty);
    expect(r.completed, 1);
    expect(r.history, 3);
    expect(s.openTasks.map((t) => t.id), isNot(contains('td:E')));

    // Adding it again changes nothing.
    final again = TodoistImporter(s).planExport(zip);
    expect(again.history, isEmpty);
    expect(again.doneTasks, isEmpty);
  });

  // With the real export (not in the repo): DOCKET_EXPORT_ZIP=/path/to/Todoist_data.zip
  final real = Platform.environment['DOCKET_EXPORT_ZIP'];
  test('the real export, against a copy of everything it lists', () {
    final raw = ZipDecoder().decodeBytes(File(real!).readAsBytesSync());
    final items = (jsonDecode(utf8.decode(raw.files.firstWhere((f) => f.name.contains('items_')).content)) as List).cast<Map>();
    final inboxId = ((jsonDecode(utf8.decode(raw.files.firstWhere((f) => f.name.contains('projects_')).content)) as List)
            .expand((x) => x is List ? x : [x])
            .cast<Map>()
            .firstWhere((p) => p['is_user_inbox'] == true))['id'];
    // As if the API import had brought in every open task, and the user then
    // deleted, completed and edited some.
    final open = items.where((i) => i['is_completed'] != true).toList();
    for (final i in open) {
      s.create(T.task, {'title': i['content'], 'project': i['project_id'] == inboxId ? s.inbox.id : 'td:${i['project_id']}', 'todoistId': '${i['id']}'}, id: 'td:${i['id']}');
    }
    final ids = [for (final i in open) 'td:${i['id']}'];
    s.delete(s.task(ids[0])!);
    s.complete(s.task(ids[1])!);
    s.update(s.task(ids[2])!, {'title': 'Changed in Docket'});
    final before = {for (final id in ids) id: snap(s, id)};
    final openBefore = s.openTasks.length;
    final imp = TodoistImporter(s);
    final plan = imp.planExport(real);
    // ignore: avoid_print
    print('history ${plan.history.length}, old completed ${plan.doneTasks.length}, open never seen ${plan.openTasks.length}, left alone ${plan.leftAlone}, no project ${plan.noHome}');
    imp.applyExport(plan);
    for (final id in ids) {
      expect(snap(s, id), before[id], reason: id);
    }
    expect(s.openTasks.length, openBefore);
    final left = TodoistImporter(s).planExport(real).history;
    for (final o in left) {
      // ignore: avoid_print
      print('LEFT ${o.id} ${o.kind} ${o.type} ${o.eid} ${o.ts} hasOp=${s.hasOp(o.id)}');
    }
    expect(left, isEmpty);
  }, skip: real == null ? 'set DOCKET_EXPORT_ZIP to run' : false);
}
