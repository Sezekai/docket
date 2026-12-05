import 'package:docket/core/dates.dart';
import 'package:flutter_test/flutter_test.dart';

// Saturday 5 December 2026, 10:00.
final now = DateTime(2026, 12, 5, 10, 0);

ParsedDue p(String s) {
  final r = parseDue(s, now: now);
  expect(r, isNotNull, reason: '"$s" should be read as a date');
  return r!;
}

void main() {
  test('single dates', () {
    expect(p('today').date.toString(), '2026-12-05');
    expect(p('tomorrow').date.toString(), '2026-12-06');
    expect(p('tom 5pm').time, '17:00');
    expect(p('tomorrow at 9').time, '09:00');
    expect(p('mon').date.toString(), '2026-12-07');
    expect(p('next monday').date.toString(), '2026-12-07');
    expect(p('sat').date.toString(), '2026-12-12');
    expect(p('next week').date.toString(), '2026-12-07');
    expect(p('next month').date.toString(), '2027-01-01');
    expect(p('in 3 days').date.toString(), '2026-12-08');
    expect(p('in 2 weeks').date.toString(), '2026-12-19');
    expect(p('+1m').date.toString(), '2027-01-05');
    expect(p('jan 5').date.toString(), '2027-01-05');
    expect(p('5 jan').date.toString(), '2027-01-05');
    expect(p('25th december').date.toString(), '2026-12-25');
    expect(p('dec 25 2027').date.toString(), '2027-12-25');
    expect(p('25/12').date.toString(), '2026-12-25');
    expect(p('5/1/27').date.toString(), '2027-01-05');
    expect(p('2027-03-04').date.toString(), '2027-03-04');
    expect(p('15th').date.toString(), '2026-12-15');
    expect(p('end of month').date.toString(), '2026-12-31');
    expect(p('5pm').date.toString(), '2026-12-05');
    expect(p('9am').date.toString(), '2026-12-06'); // already past today
    expect(p('no date').clear, isTrue);
    expect(parseDue('banana', now: now), isNull);
    expect(parseDue('5', now: now), isNull);
  });

  test('repeating schedules', () {
    var r = p('every day');
    expect(r.rule!.unit, 'day');
    expect(r.date.toString(), '2026-12-05');
    r = p('every monday at 9am');
    expect(r.rule!.weekdays, [1]);
    expect(r.time, '09:00');
    expect(r.date.toString(), '2026-12-07');
    r = p('every mon, wed and fri');
    expect(r.rule!.weekdays, [1, 3, 5]);
    r = p('every 2 weeks');
    expect(r.rule!.every, 2);
    r = p('every other friday');
    expect(r.rule!.every, 2);
    expect(r.rule!.weekdays, [5]);
    r = p('every 15th');
    expect(r.rule!.monthDays, [15]);
    expect(r.date.toString(), '2026-12-15');
    r = p('every 1st and 15th');
    expect(r.date.toString(), '2026-12-15');
    r = p('every last friday');
    expect(r.date.toString(), '2026-12-25');
    r = p('every first monday');
    expect(r.date.toString(), '2026-12-07');
    r = p('every last day');
    expect(r.date.toString(), '2026-12-31');
    r = p('every jan 31');
    expect(r.rule!.unit, 'year');
    expect(r.date.toString(), '2027-01-31');
    r = p('every! 3 days');
    expect(r.rule!.fromDone, isTrue);
    r = p('every weekday');
    expect(r.date.toString(), '2026-12-07');
    r = p('every day starting jan 1');
    expect(r.date.toString(), '2027-01-01');
    r = p('daily');
    expect(r.rule!.unit, 'day');
    r = p('fortnightly');
    expect(r.rule!.every, 2);
    r = p('every morning');
    expect(r.time, '09:00');
    r = p('every 3 months on the 1st');
    expect(r.rule!.every, 3);
  });

  test('next dates when completed', () {
    final today = Day(2026, 12, 5);
    var r = p('every day').rule!;
    // Overdue by three days: moves past today.
    expect(nextDue(r, Day(2026, 12, 2), today).toString(), '2026-12-06');
    r = p('every 3 days').rule!;
    expect(nextDue(r, Day(2026, 12, 5), today).toString(), '2026-12-08');
    r = p('every! 3 days').rule!;
    expect(nextDue(r, Day(2026, 11, 1), today).toString(), '2026-12-08');
    r = p('every monday').rule!;
    expect(nextDue(r, Day(2026, 11, 30), today).toString(), '2026-12-07');
    r = p('every 31st').rule!;
    expect(nextDue(r, Day(2027, 1, 31), Day(2027, 1, 31)).toString(), '2027-02-28');
    r = p('every month').rule!;
    expect(nextDue(r, Day(2026, 12, 5), today).toString(), '2027-01-05');
    r = p('every last friday').rule!;
    expect(nextDue(r, Day(2026, 12, 25), Day(2026, 12, 25)).toString(), '2027-01-29');
    r = p('every year').rule!;
    expect(nextDue(r, Day(2026, 12, 5), today).toString(), '2027-12-05');
    r = p('every 2 weeks').rule!;
    expect(nextDue(r, Day(2026, 12, 5), today).toString(), '2026-12-19');
    r = p('every workday').rule!;
    expect(nextDue(r, Day(2026, 12, 4), today).toString(), '2026-12-07');
    r = p('every day until dec 7').rule!;
    expect(nextDue(r, Day(2026, 12, 7), Day(2026, 12, 7)), isNull);
  });

  test('dates inside a title', () {
    var f = findDue('Pay rent every 1st p1', now: now)!;
    expect(f.$3.rule!.monthDays, [1]);
    expect('Pay rent every 1st p1'.substring(f.$1, f.$2), 'every 1st');
    f = findDue('Call mum tomorrow at 6pm', now: now)!;
    expect('Call mum tomorrow at 6pm'.substring(f.$1, f.$2), 'tomorrow at 6pm');
    expect(findDue('Buy 5 apples', now: now), isNull);
    expect(findDue('I may go', now: now), isNull);
    f = findDue('Renew passport jan 5 #Admin', now: now)!;
    expect(f.$3.date.toString(), '2027-01-05');
  });

  test('describing schedules', () {
    expect(p('every 2 weeks on mon').rule!.describe(), 'every other week on Monday');
    expect(p('every last friday').rule!.describe(), 'every last Friday');
    expect(p('every! 3 days').rule!.describe(), 'every! 3 days');
  });
}
