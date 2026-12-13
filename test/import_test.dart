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

  // The data export is covered by export_safe_test.dart (Todoist's real layout).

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
