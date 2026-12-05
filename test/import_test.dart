import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:docket/core/backup.dart';
import 'package:docket/core/jobs.dart';
import 'package:docket/core/paths.dart';
import 'package:docket/core/store.dart';
import 'package:docket/core/todoist.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store s;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('docket');
    AppPaths.I = AppPaths.at(dir.path);
    s = Store.open('${dir.path}/t.db');
  });
  tearDown(() {
    s.close();
    dir.deleteSync(recursive: true);
  });

  Job job() => Job('test', (_) async => null);

  test('Todoist export ZIP adds tasks and history without duplicates', () async {
    final data = {
      'projects': [
        {'id': '1', 'name': 'Inbox', 'inbox_project': true, 'color': 'charcoal'},
        {'id': '2', 'name': 'Bills', 'color': 'red', 'view_style': 'board', 'child_order': 1},
      ],
      'sections': [
        {'id': '7', 'name': 'Monthly', 'project_id': '2', 'section_order': 1},
      ],
      'items': [
        {'id': '10', 'content': 'Pay rent', 'project_id': '2', 'section_id': '7', 'priority': 4, 'labels': ['money'],
          'due': {'date': '2026-12-01', 'is_recurring': true, 'string': 'every 1st'}, 'added_at': '2024-01-01T10:00:00Z'},
        {'id': '11', 'content': 'Old task', 'project_id': '1', 'checked': true, 'completed_at': '2018-05-01T09:00:00Z', 'added_at': '2018-04-01T09:00:00Z'},
      ],
      'activities': [
        {'id': 501, 'event_type': 'completed', 'object_type': 'item', 'object_id': '10', 'event_date': '2017-11-01T09:00:00Z', 'extra_data': {'content': 'Pay rent'}},
        {'id': 502, 'event_type': 'updated', 'object_type': 'item', 'object_id': '10', 'event_date': '2017-10-01T09:00:00Z', 'extra_data': {'content': 'Pay rent'}},
      ],
    };
    final arc = Archive()..add(ArchiveFile.bytes('export/account.json', utf8.encode(jsonEncode(data))));
    final zipPath = '${dir.path}/export.zip';
    File(zipPath).writeAsBytesSync(ZipEncoder().encode(arc));
    final imp = TodoistImporter(s);
    final r = await imp.importExportZip(zipPath, job());
    expect(r.tasks, 1);
    expect(r.completed, 1);
    final rent = s.task('td:10')!;
    expect(rent.priority, 1);
    expect(rent.due!.rule!.monthDays, [1]);
    expect(s.section(rent.section)!.name, 'Monthly');
    expect(s.task('td:11')!.project, s.inbox.id);
    expect(s.project('td:2')!.view, 'board');
    final completions = s.completionsOf('td:10');
    expect(completions.length, 1, reason: 'the old completion of the repeating task is in its history');
    expect(s.history(OpQuery(eid: 'td:11', kinds: {'complete'})).length, 1);
    // Again: nothing new.
    final r2 = await TodoistImporter(s).importExportZip(zipPath, job());
    expect(r2.tasks + r2.completed + r2.history, 0);
  });

  test('Todoist CSV template', () {
    const csv = 'TYPE,CONTENT,DESCRIPTION,PRIORITY,INDENT,AUTHOR,RESPONSIBLE,DATE,DATE_LANG,TIMEZONE\r\n'
        'section,Before,,,,,,,,\r\n'
        'task,Book flights @travel,Cheap ones,4,1,,,next monday,en,\r\n'
        'task,Window seat,,1,2,,,,en,\r\n'
        'note,Remember passport,,,,,,,,\r\n';
    final n = importTodoistCsv(s, csv, projectName: 'Trip');
    expect(n, 2);
    final t = s.tasks.firstWhere((t) => t.title == 'Book flights');
    expect(t.labels, ['travel']);
    expect(t.priority, 1);
    expect(s.tasks.firstWhere((t) => t.title == 'Window seat').parent, t.id);
    expect(s.commentsOf(task: s.tasks.firstWhere((t) => t.title == 'Window seat').id).length, 1);
  });

  test('backup round trip', () async {
    s.addTask(title: 'Keep me');
    File('${AppPaths.I.attachments}/a.txt').writeAsStringSync('hello');
    final out = await exportBackup(s, '${dir.path}/b.docket.zip', job());
    final s2 = Store.open('${dir.path}/t2.db');
    final msg = await importBackup(s2, out, job());
    expect(msg, contains('new changes'));
    expect(s2.tasks.any((t) => t.title == 'Keep me'), isTrue);
    final again = await importBackup(s2, out, job());
    expect(again, startsWith('0 new'));
    expect(tasksCsv(s2), contains('Keep me'));
    s2.close();
  });
}
