import 'dart:io';

import 'package:docket/core/dates.dart';
import 'package:docket/core/model.dart';
import 'package:docket/core/store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late Store s;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('docket');
    s = Store.open('${dir.path}/t.db');
  });
  tearDown(() {
    s.close();
    dir.deleteSync(recursive: true);
  });

  test('tasks are kept, changed and remembered', () {
    final id = s.addTask(title: 'Buy milk', labels: ['shop']);
    final t = s.task(id)!;
    expect(t.project, s.inbox.id);
    expect(s.labelNamed('shop'), isNotNull);
    s.update(t, {'title': 'Buy oat milk', 'priority': 1});
    expect(s.task(id)!.title, 'Buy oat milk');
    s.close();
    s = Store.open('${dir.path}/t.db');
    expect(s.task(id)!.priority, 1);
    final h = s.history(OpQuery(eid: id));
    expect(h.map((o) => o.kind), ['update', 'create']);
    expect(h.first.old['title'], 'Buy milk');
  });

  test('completing, repeating, undo', () {
    final id = s.addTask(title: 'Water plants', due: Due.fromParsed(parseDue('every 3 days')!));
    final sub = s.addTask(title: 'Feed', parent: id);
    final before = s.task(id)!.due!.date;
    s.complete(s.task(sub)!);
    expect(s.task(sub)!.done, isTrue);
    s.complete(s.task(id)!);
    expect(s.task(id)!.done, isFalse);
    expect(s.task(id)!.due!.date.isAfter(before), isTrue);
    expect(s.task(sub)!.done, isFalse, reason: 'sub-tasks start again when the parent repeats');
    expect(s.completionsOf(id).where((o) => o.kind == 'complete').length, 1);
    s.undo();
    expect(s.task(id)!.due!.date, before);
    expect(s.task(sub)!.done, isTrue);
  });

  test('deleting and restoring brings sub-tasks back', () {
    final p = s.create(T.project, {'name': 'Home', 'color': '#4073ff'});
    final id = s.addTask(title: 'Clean', project: p);
    final c = s.addTask(title: 'Kitchen', parent: id);
    s.delete(s.project(p)!);
    expect(s.task(id)!.deleted, isTrue);
    expect(s.task(c)!.deleted, isTrue);
    s.restore(s.project(p)!);
    expect(s.task(id)!.deleted, isFalse);
    expect(s.task(c)!.deleted, isFalse);
  });

  test('newer changes win when merging', () {
    final id = s.addTask(title: 'A');
    final t = s.task(id)!;
    final clock = t.clk['title']!;
    final older = Op(id: newId(), hlc: '0000000000001:00000:zz', ts: 1, device: 'zz', kind: 'update', type: T.task, eid: id, set: {'title': 'old'});
    s.apply(older);
    expect(s.task(id)!.title, 'A');
    final newer = Op(id: newId(), hlc: '9999999999999:00000:zz', ts: 2, device: 'zz', kind: 'update', type: T.task, eid: id, set: {'title': 'new'});
    s.apply(newer);
    expect(s.task(id)!.title, 'new');
    expect(clock.compareTo(newer.hlc) < 0, isTrue);
    // The same change twice is ignored.
    expect(s.apply(newer), isFalse);
  });
}
