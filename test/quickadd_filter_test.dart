import 'dart:io';

import 'package:docket/core/dates.dart';
import 'package:docket/core/filterq.dart';
import 'package:docket/core/model.dart';
import 'package:docket/core/quickadd.dart';
import 'package:docket/core/store.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 5, 10, 0);

void main() {
  late Directory dir;
  late Store s;
  late String home, work;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('docket');
    s = Store.open('${dir.path}/t.db');
    home = s.create(T.project, {'name': 'Home', 'order': 1.0});
    work = s.create(T.project, {'name': 'Work Stuff', 'order': 2.0});
    s.create(T.project, {'name': 'Meetings', 'parent': work, 'order': 3.0});
    s.create(T.section, {'name': 'Bills', 'project': home, 'order': 1.0});
    s.create(T.label, {'name': 'waiting', 'order': 1.0});
  });
  tearDown(() {
    s.close();
    dir.deleteSync(recursive: true);
  });

  test('quick add reads everything', () {
    final q = parseQuickAdd('Pay rent every 1st #Home /Bills @money p1 {dec 31} for 30m !1h', s, now: now);
    expect(q.title, 'Pay rent');
    expect(q.project, home);
    expect(s.section(q.section)!.name, 'Bills');
    expect(q.labels, ['money']);
    expect(q.priority, 1);
    expect(q.due!.rule!.monthDays, [1]);
    expect(q.deadline.toString(), '2026-12-31');
    expect(q.duration, 30);
    expect(q.reminders, [60]);
    final q2 = parseQuickAdd('Plan offsite #Work Stuff tomorrow 3pm @waiting', s, now: now);
    expect(q2.project, work);
    expect(q2.title, 'Plan offsite');
    expect(q2.due!.time, '15:00');
    expect(q2.labels, ['waiting']);
    final q3 = parseQuickAdd('Read 5 books', s, now: now);
    expect(q3.title, 'Read 5 books');
    expect(q3.due, isNull);
  });

  test('filters', () {
    final id1 = saveQuickAdd(parseQuickAdd('A today p1 #Home', s, now: now), s);
    saveQuickAdd(parseQuickAdd('B yesterday #Work Stuff @waiting', s, now: now), s);
    saveQuickAdd(parseQuickAdd('C #Meetings', s, now: now), s);
    saveQuickAdd(parseQuickAdd('D in 3 days', s, now: now), s);
    List<String> run(String q) => FilterQuery.parse(q).run(s, now: now).expand((e) => e.$2).map((t) => t.title).toList()..sort();
    expect(run('today'), ['A']);
    expect(run('today | overdue'), ['A', 'B']);
    expect(run('overdue & @waiting'), ['B']);
    expect(run('##Work Stuff'), ['B', 'C']);
    expect(run('#Work Stuff'), ['B']);
    expect(run('no date'), ['C']);
    expect(run('7 days'), ['A', 'D']);
    expect(run('!no date & !p1'), ['B', 'D']);
    expect(run('(today | no date) & p1'), ['A']);
    expect(run('search: d'), ['D']);
    expect(run('due before: tomorrow'), ['A', 'B']);
    expect(FilterQuery.parse('today, overdue').parts.length, 2);
    expect(run('priority 1'), ['A']);
    expect(run('Priority 1 | priority: 2'), ['A']);
    s.create(T.project, {'name': 'Personal & Home', 'order': 9.0});
    saveQuickAdd(parseQuickAdd('E #Personal & Home', s, now: now), s);
    expect(run(r'#Personal \& Home'), ['E']);
    expect(run('no section & !#Personal \\& Home & !no date'), ['A', 'B', 'D']);
    expect(() => FilterQuery.parse('banana'), throwsFormatException);
    expect(FilterQuery.parse('p1').matches(s.task(id1)!, s, now: now), isTrue);
    expect(Day.today(now).toString(), '2026-12-05');
  });
}
