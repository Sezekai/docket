// Natural-language dates and repeating schedules, the way Todoist reads them:
// "tomorrow 5pm", "next mon", "jan 5", "in 3 days", "every last friday",
// "every! 2 weeks", "every 1st and 15th at 9am starting jan 1".

/// A day with no time (local calendar date).
class Day implements Comparable<Day> {
  const Day(this.y, this.m, this.d);
  final int y, m, d;

  factory Day.of(DateTime t) => Day(t.year, t.month, t.day);
  static Day today([DateTime? now]) => Day.of(now ?? DateTime.now());

  /// Parses `YYYY-MM-DD` (and ignores anything after, such as a time).
  static Day? tryParse(String? s) {
    if (s == null || s.length < 10) return null;
    final y = int.tryParse(s.substring(0, 4)), m = int.tryParse(s.substring(5, 7)), d = int.tryParse(s.substring(8, 10));
    if (y == null || m == null || d == null || m < 1 || m > 12 || d < 1 || d > 31) return null;
    return Day(y, m, d);
  }

  DateTime get dt => DateTime(y, m, d);
  int get weekday => dt.weekday; // 1 = Monday … 7 = Sunday
  Day add(int days) => Day.of(DateTime(y, m, d + days));
  Day addMonths(int n) {
    final total = y * 12 + (m - 1) + n;
    final ny = total ~/ 12, nm = total % 12 + 1;
    return Day(ny, nm, d.clamp(1, daysInMonth(ny, nm)));
  }

  int diff(Day o) => DateTime.utc(y, m, d).difference(DateTime.utc(o.y, o.m, o.d)).inDays;
  bool isBefore(Day o) => compareTo(o) < 0;
  bool isAfter(Day o) => compareTo(o) > 0;

  @override
  int compareTo(Day o) => y != o.y ? y - o.y : (m != o.m ? m - o.m : d - o.d);
  @override
  bool operator ==(Object o) => o is Day && o.y == y && o.m == m && o.d == d;
  @override
  int get hashCode => y * 400 + m * 32 + d;
  @override
  String toString() => '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}

int daysInMonth(int y, int m) => DateTime(y, m + 1, 0).day;

/// Start of the week containing [d] ([weekStart] 1 = Monday … 7 = Sunday).
Day weekStartOf(Day d, int weekStart) => d.add(-((d.weekday - weekStart + 7) % 7));

const _monthNames = {
  'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, 'apr': 4, 'april': 4, 'may': 5,
  'jun': 6, 'june': 6, 'jul': 7, 'july': 7, 'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9,
  'oct': 10, 'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
};
const _dayNames = {
  'mon': 1, 'monday': 1, 'tue': 2, 'tues': 2, 'tuesday': 2, 'wed': 3, 'weds': 3, 'wednesday': 3,
  'thu': 4, 'thur': 4, 'thurs': 4, 'thursday': 4, 'fri': 5, 'friday': 5, 'sat': 6, 'saturday': 6,
  'sun': 7, 'sunday': 7,
};
const _ordinals = {
  'first': 1, '1st': 1, 'second': 2, '2nd': 2, 'third': 3, '3rd': 3, 'fourth': 4, '4th': 4, 'fifth': 5, '5th': 5,
  'last': -1,
};
const _numberWords = {
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10,
  'eleven': 11, 'twelve': 12, 'a': 1, 'an': 1,
};
const weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const weekdayLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const monthLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

final _monthAlt = _monthNames.keys.join('|');
final _dayAlt = _dayNames.keys.join('|');

/// Options for reading dates.
class DateOpts {
  const DateOpts({this.weekStart = 1, this.dayFirst = true});

  /// 1 = Monday … 7 = Sunday.
  final int weekStart;

  /// 5/1 is 5 January (true, UK) or May 1 (false, US).
  final bool dayFirst;
}

/// A repeating schedule.
class Rule {
  Rule({
    required this.unit,
    this.every = 1,
    List<int>? weekdays,
    List<int>? monthDays,
    List<(int, int)>? nth,
    this.month,
    this.fromDone = false,
    this.start,
    this.until,
  })  : weekdays = weekdays ?? [],
        monthDays = monthDays ?? [],
        nth = nth ?? [];

  /// 'day', 'week', 'month', 'year', 'hour', 'workday'.
  String unit;
  int every;

  /// Weekly: 1 = Monday … 7 = Sunday.
  List<int> weekdays;

  /// Monthly (and yearly with [month]): days of the month, -1 = the last day.
  List<int> monthDays;

  /// Monthly: (which, weekday) — (1, 1) = the first Monday, (-1, 5) = the last Friday.
  List<(int, int)> nth;

  /// Yearly: the month.
  int? month;

  /// "every!": the next date counts from when it was completed.
  bool fromDone;
  Day? start, until;

  Map<String, Object?> toJson() => {
        'unit': unit,
        'every': every,
        if (weekdays.isNotEmpty) 'weekdays': weekdays,
        if (monthDays.isNotEmpty) 'monthDays': monthDays,
        if (nth.isNotEmpty) 'nth': [for (final n in nth) [n.$1, n.$2]],
        if (month != null) 'month': month,
        if (fromDone) 'fromDone': true,
        if (start != null) 'start': start.toString(),
        if (until != null) 'until': until.toString(),
      };

  static Rule? fromJson(Object? j) {
    if (j is! Map) return null;
    return Rule(
      unit: j['unit'] as String? ?? 'day',
      every: (j['every'] as num?)?.toInt() ?? 1,
      weekdays: [for (final w in (j['weekdays'] as List? ?? const [])) (w as num).toInt()],
      monthDays: [for (final w in (j['monthDays'] as List? ?? const [])) (w as num).toInt()],
      nth: [for (final n in (j['nth'] as List? ?? const [])) ((n as List)[0] as int, n[1] as int)],
      month: (j['month'] as num?)?.toInt(),
      fromDone: j['fromDone'] == true,
      start: Day.tryParse(j['start'] as String?),
      until: Day.tryParse(j['until'] as String?),
    );
  }

  bool _matches(Day d, Day anchor, int weekStart) {
    switch (unit) {
      case 'workday':
        return d.weekday <= 5;
      case 'day':
        return true;
      case 'week':
        final days = weekdays.isEmpty ? [anchor.weekday] : weekdays;
        if (!days.contains(d.weekday)) return false;
        if (every <= 1) return true;
        final weeks = weekStartOf(d, weekStart).diff(weekStartOf(anchor, weekStart)) ~/ 7;
        return weeks % every == 0;
      case 'month':
        if (every > 1) {
          final months = (d.y - anchor.y) * 12 + (d.m - anchor.m);
          if (months % every != 0) return false;
        }
        return _dayOfMonthMatches(d, anchor);
      case 'year':
        final mo = month ?? anchor.m;
        if (d.m != mo) return false;
        if (every > 1 && (d.y - anchor.y) % every != 0) return false;
        return _dayOfMonthMatches(d, anchor);
    }
    return true;
  }

  bool _dayOfMonthMatches(Day d, Day anchor) {
    final last = daysInMonth(d.y, d.m);
    if (monthDays.isEmpty && nth.isEmpty) {
      // The anchor's day; a 31st in a shorter month falls on its last day.
      return d.d == anchor.d.clamp(1, last);
    }
    for (final md in monthDays) {
      if (md == -1 && d.d == last) return true;
      if (md > 0 && d.d == md.clamp(1, last)) return true;
    }
    for (final (which, wd) in nth) {
      if (d.weekday != wd) continue;
      if (which == -1 && d.d + 7 > last) return true;
      if (which > 0 && (d.d - 1) ~/ 7 + 1 == which) return true;
    }
    return false;
  }

  /// The first date after [after] on this schedule. [anchor] is where the
  /// schedule counts from (for "every 2 weeks" and the like).
  Day? nextAfter(Day after, Day anchor, {int weekStart = 1}) {
    if (unit == 'day' || unit == 'hour') {
      if (unit == 'hour') return after.add(1);
      // The first anchor + k * every that is after [after].
      final step = every < 1 ? 1 : every;
      final k = (after.diff(anchor) / step).floor() + 1;
      final d = anchor.add(step * k);
      if (until != null && d.isAfter(until!)) return null;
      return d;
    }
    var d = after.add(1);
    // Up to 12 years ahead (a yearly schedule on 29 February, every few years).
    for (var i = 0; i < 366 * 12; i++) {
      if (_matches(d, anchor, weekStart)) {
        if (until != null && d.isAfter(until!)) return null;
        return d;
      }
      d = d.add(1);
    }
    return null;
  }

  /// The first date on the schedule from [from] (inclusive).
  Day? firstFrom(Day from, Day anchor, {int weekStart = 1}) =>
      (unit == 'day' && every > 1) ? (from.isBefore(anchor) ? anchor : from) : nextAfter(from.add(-1), anchor, weekStart: weekStart);

  /// Plain words for the schedule ("every 2 weeks on Monday").
  String describe() {
    final bang = fromDone ? '!' : '';
    String n(String one, String many) => every == 1 ? one : (every == 2 ? 'other $one' : '$every $many');
    String ord(int x) => x == -1 ? 'last day' : '$x${_suffix(x)}';
    switch (unit) {
      case 'workday':
        return 'every$bang workday';
      case 'hour':
        return 'every$bang ${n('hour', 'hours')}';
      case 'day':
        return 'every$bang ${n('day', 'days')}';
      case 'week':
        final days = weekdays.map((w) => weekdayLong[w - 1]).join(', ');
        if (weekdays.isEmpty) return 'every$bang ${n('week', 'weeks')}';
        if (every == 1) return 'every$bang $days';
        return 'every$bang ${n('week', 'weeks')} on $days';
      case 'month':
        final parts = [
          ...monthDays.map(ord),
          ...nth.map((x) => '${x.$1 == -1 ? 'last' : '${x.$1}${_suffix(x.$1)}'} ${weekdayLong[x.$2 - 1]}'),
        ];
        if (parts.isEmpty) return 'every$bang ${n('month', 'months')}';
        return every == 1 ? 'every$bang ${parts.join(' and ')}' : 'every$bang ${n('month', 'months')} on the ${parts.join(' and ')}';
      case 'year':
        final mo = month == null ? '' : monthShort[month! - 1];
        final dd = monthDays.isEmpty ? '' : (monthDays.first == -1 ? 'last day of' : '${monthDays.first}');
        if (mo.isEmpty) return 'every$bang ${n('year', 'years')}';
        return 'every$bang ${every == 1 ? '' : '${n('year', 'years')} on '}$dd $mo'.replaceAll('  ', ' ');
    }
    return 'every$bang $unit';
  }
}

String _suffix(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return 'th';
  return switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
}

String ordinal(int n) => '$n${_suffix(n)}';

/// What a due-date phrase means.
class ParsedDue {
  ParsedDue({this.date, this.time, this.rule, this.text = '', this.clear = false});
  Day? date;

  /// 'HH:MM' (24-hour), or null for all day.
  String? time;
  Rule? rule;

  /// The words that were read.
  String text;

  /// "no date": take the date off.
  bool clear;
}

class _Time {
  _Time(this.h, this.m);
  final int h, m;
  String get s => '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

_Time? _readTime(String s) {
  s = s.trim();
  switch (s) {
    case 'noon':
    case 'midday':
      return _Time(12, 0);
    case 'midnight':
      return _Time(0, 0);
    case 'morning':
      return _Time(9, 0);
    case 'afternoon':
      return _Time(13, 0);
    case 'evening':
      return _Time(19, 0);
    case 'tonight':
    case 'night':
      return _Time(20, 0);
  }
  final m = RegExp(r'^(\d{1,2})(?::(\d{2}))?\s*(am|pm|a|p)?$').firstMatch(s);
  if (m == null) return null;
  var h = int.parse(m.group(1)!);
  final mi = int.tryParse(m.group(2) ?? '0') ?? 0;
  final ap = m.group(3);
  if (mi > 59) return null;
  if (ap != null) {
    if (h < 1 || h > 12) return null;
    if (ap.startsWith('p') && h != 12) h += 12;
    if (ap.startsWith('a') && h == 12) h = 0;
  } else if (h > 23) {
    return null;
  }
  return _Time(h, mi);
}

/// Splits a trailing time off ("tomorrow at 5pm" → "tomorrow", 17:00).
(String, _Time?) _splitTime(String s) {
  // "at 5" only counts as a time with "at" in front.
  final at = RegExp(r'^(.*?)\s*(?:\bat\s+|@\s*)(\d{1,2}(?::\d{2})?\s*(?:am|pm|a|p)?|noon|midday|midnight|morning|afternoon|evening|night)$').firstMatch(s);
  if (at != null) {
    final t = _readTime(at.group(2)!);
    if (t != null) return (at.group(1)!.trim(), t);
  }
  final m = RegExp(r'^(.*?)\s*\b(\d{1,2}(?::\d{2})?\s*(?:am|pm)|\d{1,2}:\d{2}|noon|midday|midnight|morning|afternoon|evening|tonight)$').firstMatch(s);
  if (m != null) {
    final t = _readTime(m.group(2)!);
    if (t != null) return (m.group(1)!.trim(), t);
  }
  // A time first ("5pm tomorrow").
  final f = RegExp(r'^(?:at\s+)?(\d{1,2}(?::\d{2})?\s*(?:am|pm)|\d{1,2}:\d{2}|noon|midday|midnight)\s+(.+)$').firstMatch(s);
  if (f != null) {
    final t = _readTime(f.group(1)!);
    if (t != null) return (f.group(2)!.trim(), t);
  }
  return (s, null);
}

int? _num(String s) => int.tryParse(s) ?? _numberWords[s];

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[,]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^(on|by|due|for)\s+'), '')
    .trim();

/// Reads a whole phrase as a due date, or returns null if it isn't one.
ParsedDue? parseDue(String input, {DateTime? now, DateOpts opts = const DateOpts()}) {
  final raw = input.trim();
  if (raw.isEmpty) return null;
  final n = DateTime.now();
  final nowT = now ?? n;
  final today = Day.of(nowT);
  var s = _norm(raw);
  if (s == 'no date' || s == 'no due date' || s == 'none') return ParsedDue(clear: true, text: raw);

  // Repeating.
  final rm = RegExp(r'^(every!?|each|daily|weekly|monthly|yearly|annually|fortnightly|weekdays|workdays)(?=\s|$)\s*(.*)$').firstMatch(s);
  if (rm != null) {
    final r = _parseRule(rm.group(1)!, rm.group(2)!, today, nowT, opts);
    if (r == null) return null;
    r.text = raw;
    return r;
  }

  final (rest, time) = _splitTime(s);
  if (rest.isEmpty) {
    if (time == null) return null;
    // Just a time: today, or tomorrow if it has passed.
    var d = today;
    if (time.h * 60 + time.m <= nowT.hour * 60 + nowT.minute) d = d.add(1);
    return ParsedDue(date: d, time: time.s, text: raw);
  }
  final date = _parseDay(rest, today, opts, nowT);
  if (date == null) return null;
  return ParsedDue(date: date.$1, time: time?.s ?? date.$2, text: raw);
}

/// A single date (no repeat). Returns the day and, for "in 3 hours", a time.
(Day, String?)? _parseDay(String s, Day today, DateOpts opts, DateTime now) {
  s = s.trim();
  switch (s) {
    case 'today':
    case 'tod':
    case 'now':
      return (today, null);
    case 'tonight':
      return (today, '20:00');
    case 'tomorrow':
    case 'tom':
    case 'tmr':
    case 'tmrw':
      return (today.add(1), null);
    case 'yesterday':
      return (today.add(-1), null);
    case 'weekend':
    case 'this weekend':
      return (today.weekday == 6 ? today : (today.weekday == 7 ? today : today.add(6 - today.weekday)), null);
    case 'next weekend':
      final sat = today.add(((6 - today.weekday) + 7) % 7);
      // On a Sunday the coming Saturday is already next weekend.
      return (today.weekday == 7 ? sat : sat.add(7), null);
    case 'next week':
      final ws = weekStartOf(today, opts.weekStart);
      return (ws.add(7), null);
    case 'next month':
      return (Day(today.y, today.m, 1).addMonths(1), null);
    case 'next year':
      return (Day(today.y + 1, 1, 1), null);
    case 'end of week':
    case 'end of the week':
    case 'eow':
      final ws = weekStartOf(today, opts.weekStart);
      return (ws.add(4) .isBefore(today) ? ws.add(6) : ws.add(4), null);
    case 'end of month':
    case 'end of the month':
    case 'eom':
      return (Day(today.y, today.m, daysInMonth(today.y, today.m)), null);
    case 'end of year':
    case 'end of the year':
    case 'eoy':
      return (Day(today.y, 12, 31), null);
    case 'later this week':
      return (today.add(2), null);
  }
  RegExpMatch? m;
  // Weekdays: "mon", "next friday", "this sat".
  m = RegExp('^(next |this |coming )?($_dayAlt)\$').firstMatch(s);
  if (m != null) {
    final wd = _dayNames[m.group(2)]!;
    // The next one coming (today's weekday means a week from today), as Todoist reads it.
    var gap = (wd - today.weekday + 7) % 7;
    if (gap == 0) gap = 7;
    return (today.add(gap), null);
  }
  // "in 3 days", "3 weeks", "+2d", "in a month", "in 2 hours".
  m = RegExp(r'^(?:in |\+)?(\d+|a|an|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve) ?'
          r'(days?|d|weeks?|wks?|w|months?|mos?|m|years?|yrs?|y|hours?|hrs?|h|minutes?|mins?)(?: from now| later)?$')
      .firstMatch(s);
  if (m != null && (s.startsWith('in ') || s.startsWith('+') || m.group(2)!.length > 1)) {
    final k = _num(m.group(1)!)!;
    final u = m.group(2)!;
    if (u.startsWith('d')) return (today.add(k), null);
    if (u.startsWith('w')) return (today.add(7 * k), null);
    if (u.startsWith('mo') || u == 'm' || u == 'months' || u == 'month') return (today.addMonths(k), null);
    if (u.startsWith('y')) return (today.addMonths(12 * k), null);
    if (u.startsWith('h')) {
      final t = now.add(Duration(hours: k));
      return (Day.of(t), '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
    }
    if (u.startsWith('min')) {
      final t = now.add(Duration(minutes: k));
      return (Day.of(t), '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
    }
  }
  // ISO: 2026-12-25.
  m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(s);
  if (m != null) return _valid(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  // Numbers: 5/1, 5/1/27, 5.1.2027.
  m = RegExp(r'^(\d{1,2})[/.](\d{1,2})(?:[/.](\d{2,4}))?$').firstMatch(s);
  if (m != null) {
    var a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
    final d = opts.dayFirst ? a : b, mo = opts.dayFirst ? b : a;
    final y = m.group(3) == null ? null : _year(int.parse(m.group(3)!));
    return _withYear(d, mo, y, today);
  }
  // "jan 5", "january 5th 2027", "jan 5th, 2027".
  m = RegExp('^($_monthAlt) (\\d{1,2})(?:st|nd|rd|th)?(?: (\\d{4}))?\$').firstMatch(s);
  if (m != null) {
    return _withYear(int.parse(m.group(2)!), _monthNames[m.group(1)]!, m.group(3) == null ? null : int.parse(m.group(3)!), today);
  }
  // "5 jan", "5th of january 2027".
  m = RegExp('^(\\d{1,2})(?:st|nd|rd|th)?(?: of)? ($_monthAlt)(?: (\\d{4}))?\$').firstMatch(s);
  if (m != null) {
    return _withYear(int.parse(m.group(1)!), _monthNames[m.group(2)]!, m.group(3) == null ? null : int.parse(m.group(3)!), today);
  }
  // "the 15th": the next 15th.
  m = RegExp(r'^(?:the )?(\d{1,2})(st|nd|rd|th)$').firstMatch(s);
  if (m != null) {
    final dd = int.parse(m.group(1)!);
    if (dd < 1 || dd > 31) return null;
    var c = Day(today.y, today.m, 1);
    for (var i = 0; i < 13; i++) {
      if (dd <= daysInMonth(c.y, c.m)) {
        final cand = Day(c.y, c.m, dd);
        if (!cand.isBefore(today)) return (cand, null);
      }
      c = c.addMonths(1);
    }
  }
  // "next 15th"? Not a Todoist phrase; stop here.
  return null;
}

int _year(int y) => y < 100 ? 2000 + y : y;

(Day, String?)? _valid(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > daysInMonth(y, m)) return null;
  return (Day(y, m, d), null);
}

/// A day and month with no year: this year, or next year if it has passed.
(Day, String?)? _withYear(int d, int m, int? y, Day today) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  if (y != null) return _valid(y, m, d);
  if (d > daysInMonth(today.y, m) && !(m == 2 && d == 29)) return null;
  var cand = Day(today.y, m, d.clamp(1, daysInMonth(today.y, m)));
  if (cand.isBefore(today)) cand = Day(today.y + 1, m, d.clamp(1, daysInMonth(today.y + 1, m)));
  return (cand, null);
}

ParsedDue? _parseRule(String head, String tail, Day today, DateTime now, DateOpts opts) {
  var bang = head == 'every!';
  var s = tail.trim();
  Day? start, until;
  // "starting jan 1", "from monday", "until dec 31", "ending in 3 weeks", "for 3 weeks".
  final um = RegExp(r'^(.*?)\s*\b(?:until|ending|end)\s+(.+)$').firstMatch(s);
  if (um != null) {
    final d = _parseDay(um.group(2)!.trim(), today, opts, now);
    if (d == null) return null;
    until = d.$1;
    s = um.group(1)!.trim();
  }
  final sm = RegExp(r'^(.*?)\s*\b(?:starting|from|starts|beginning)\s+(.+)$').firstMatch(s);
  if (sm != null) {
    final (sd, _) = _splitTime(sm.group(2)!.trim());
    final d = _parseDay(sd, today, opts, now);
    if (d == null) return null;
    start = d.$1;
    // A time given with the start date ("starting mon at 9") applies to every one.
    final (_, t2) = _splitTime(sm.group(2)!.trim());
    s = sm.group(1)!.trim() + (t2 == null ? '' : ' at ${t2.s}');
  }
  final (body0, time) = _splitTime(s);
  var body = body0.trim();
  Rule? r;
  switch (head) {
    case 'daily':
      r = Rule(unit: 'day');
    case 'weekly':
      r = Rule(unit: 'week');
    case 'fortnightly':
      r = Rule(unit: 'week', every: 2);
    case 'monthly':
      r = Rule(unit: 'month');
    case 'yearly':
    case 'annually':
      r = Rule(unit: 'year');
    case 'weekdays':
    case 'workdays':
      r = Rule(unit: 'workday');
  }
  if (r != null) {
    if (body.isNotEmpty) return null;
  } else if (body.isEmpty && time != null) {
    // "every morning", "every 9am": every day at that time.
    r = Rule(unit: 'day');
  } else {
    r = _ruleBody(body, today, opts);
    if (r == null) {
      // "every day at" with a time word as the whole body ("every morning").
      final t = _readTime(body);
      if (t == null) return null;
      r = Rule(unit: 'day');
      return _finishRule(r, bang, start, until, t, today, now, opts);
    }
  }
  return _finishRule(r, bang, start, until, time, today, now, opts);
}

ParsedDue _finishRule(Rule r, bool bang, Day? start, Day? until, _Time? time, Day today, DateTime now, DateOpts opts) {
  r.fromDone = bang;
  r.start = start;
  r.until = until;
  final from = start ?? today;
  // Where the schedule counts from: the start, or today.
  final anchor = r._anchorFrom(from);
  var first = r.firstFrom(from, anchor, weekStart: opts.weekStart) ?? from;
  // A time already past today moves a daily schedule to tomorrow.
  if (time != null && start == null && first == today && time.h * 60 + time.m <= now.hour * 60 + now.minute && r.unit == 'day' && r.every == 1) {
    first = today.add(1);
  }
  return ParsedDue(date: first, time: time?.s, rule: r);
}

extension on Rule {
  /// The anchor for counting: the first matching day from [from], kept simple.
  Day _anchorFrom(Day from) {
    if (unit == 'year' && month != null && monthDays.isNotEmpty) {
      final d = monthDays.first == -1 ? daysInMonth(from.y, month!) : monthDays.first.clamp(1, daysInMonth(from.y, month!));
      var c = Day(from.y, month!, d);
      if (c.isBefore(from)) c = Day(from.y + 1, month!, monthDays.first == -1 ? daysInMonth(from.y + 1, month!) : monthDays.first.clamp(1, daysInMonth(from.y + 1, month!)));
      return c;
    }
    if (unit == 'week' && weekdays.isNotEmpty) {
      var c = from;
      while (!weekdays.contains(c.weekday)) {
        c = c.add(1);
      }
      return c;
    }
    return from;
  }
}

Rule? _ruleBody(String s, Day today, DateOpts opts) {
  if (s.isEmpty) return null;
  RegExpMatch? m;
  // "day", "3 days", "other day".
  m = RegExp(r'^(?:(\d+|other|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve) )?(days?|weeks?|months?|years?|hours?|hrs?)$').firstMatch(s);
  if (m != null) {
    final k = m.group(1) == null ? 1 : (m.group(1) == 'other' ? 2 : _num(m.group(1)!)!);
    final u = m.group(2)!;
    final unit = u.startsWith('d') ? 'day' : u.startsWith('w') ? 'week' : u.startsWith('m') ? 'month' : u.startsWith('y') ? 'year' : 'hour';
    return Rule(unit: unit, every: k);
  }
  if (s == 'weekday' || s == 'workday' || s == 'work day' || s == 'weekdays' || s == 'workdays') return Rule(unit: 'workday');
  if (s == 'weekend' || s == 'weekends') return Rule(unit: 'week', weekdays: [6, 7]);
  if (s == 'fortnight') return Rule(unit: 'week', every: 2);
  // "2 weeks on monday", "other week on fri".
  m = RegExp('^(\\d+|other|two|three|four) weeks? on (.+)\$').firstMatch(s);
  if (m != null) {
    final days = _dayList(m.group(2)!);
    if (days == null) return null;
    return Rule(unit: 'week', every: m.group(1) == 'other' ? 2 : _num(m.group(1)!)!, weekdays: days);
  }
  // "other monday", "monday", "mon, wed and fri".
  m = RegExp('^(other )?(.+)\$').firstMatch(s);
  if (m != null) {
    final days = _dayList(m.group(2)!);
    if (days != null) return Rule(unit: 'week', every: m.group(1) != null ? 2 : 1, weekdays: days);
  }
  // "3 months on the 15th".
  m = RegExp(r'^(\d+|other|two|three|four|six) months? on (?:the )?(.+)$').firstMatch(s);
  if (m != null) {
    final r = _monthPart(m.group(2)!);
    if (r == null) return null;
    r.every = m.group(1) == 'other' ? 2 : _num(m.group(1)!)!;
    return r;
  }
  // Monthly parts: "15th", "1st and 15th", "last day", "first monday", "last fri".
  final mp = _monthPart(s);
  if (mp != null) return mp;
  // Yearly: "jan 5", "5 january", "5th of jan".
  m = RegExp('^($_monthAlt) (\\d{1,2})(?:st|nd|rd|th)?\$').firstMatch(s);
  m ??= RegExp('^(\\d{1,2})(?:st|nd|rd|th)?(?: of)? ($_monthAlt)\$').firstMatch(s);
  if (m != null) {
    final a = m.group(1)!, b = m.group(2)!;
    final mo = _monthNames[a] ?? _monthNames[b]!;
    final d = int.parse(_monthNames.containsKey(a) ? b : a);
    if (d < 1 || d > 31) return null;
    return Rule(unit: 'year', month: mo, monthDays: [d]);
  }
  // "last day of feb"? Rare; not supported.
  return null;
}

List<int>? _dayList(String s) {
  final parts = s.split(RegExp(r'\s*(?:,|\band\b|&|\s)\s*')).where((x) => x.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  final out = <int>[];
  for (final p in parts) {
    final d = _dayNames[p.replaceAll(RegExp(r's$'), '')] ?? _dayNames[p];
    if (d == null) return null;
    if (!out.contains(d)) out.add(d);
  }
  out.sort();
  return out;
}

Rule? _monthPart(String s) {
  s = s.replaceAll(RegExp(r'\s*(?:of )?(?:the|every|each) month$'), '').replaceAll(RegExp(r'^the '), '').trim();
  final parts = s.split(RegExp(r'\s*(?:,|\band\b|&)\s*')).where((x) => x.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  final days = <int>[];
  final nth = <(int, int)>[];
  for (var p in parts) {
    p = p.replaceAll(RegExp(r'^the '), '').trim();
    if (p == 'last day' || p == 'last' || p == 'end of month' || p == 'last day of the month') {
      days.add(-1);
      continue;
    }
    final dm = RegExp(r'^(\d{1,2})(st|nd|rd|th)$').firstMatch(p);
    if (dm != null) {
      final d = int.parse(dm.group(1)!);
      if (d < 1 || d > 31) return null;
      days.add(d);
      continue;
    }
    final nm = RegExp('^(first|second|third|fourth|fifth|last|1st|2nd|3rd|4th|5th) ($_dayAlt)\$').firstMatch(p);
    if (nm != null) {
      nth.add((_ordinals[nm.group(1)]!, _dayNames[nm.group(2)]!));
      continue;
    }
    // A bare number after "every" ("every 15") isn't a date.
    return null;
  }
  return Rule(unit: 'month', monthDays: days, nth: nth);
}

/// Finds a date phrase inside a task title for Quick Add. Returns the phrase's
/// [start, end) and what it means, or null. The longest phrase wins; the
/// earliest one breaks ties.
(int, int, ParsedDue)? findDue(String text, {DateTime? now, DateOpts opts = const DateOpts()}) {
  // Words with their positions.
  final words = <(int, int)>[];
  for (final m in RegExp(r'\S+').allMatches(text)) {
    words.add((m.start, m.end));
  }
  (int, int, ParsedDue)? best;
  var bestLen = 0;
  for (var i = 0; i < words.length; i++) {
    final w0 = text.substring(words[i].$1, words[i].$2).toLowerCase();
    // Quick test: phrases start with one of these.
    if (!_canStart(w0)) continue;
    for (var j = words.length - 1; j >= i; j--) {
      if (j - i > 9) continue;
      final a = words[i].$1, b = words[j].$2;
      final phrase = text.substring(a, b);
      if (phrase.contains('#') || phrase.contains('@') || phrase.contains('{')) continue;
      final cleaned = phrase.replaceAll(RegExp(r'[.;!?]+$'), '');
      if (cleaned.trim().isEmpty) continue;
      final r = parseDue(cleaned, now: now, opts: opts);
      if (r == null || r.clear) continue;
      // A bare number or a lone time word inside a sentence isn't a date.
      if (j == i && !_strongSingle(w0)) continue;
      final len = b - a;
      if (len > bestLen) {
        best = (a, a + cleaned.length, r);
        bestLen = len;
      }
      break;
    }
  }
  return best;
}

final _startWords = <String>{
  'today', 'tod', 'tonight', 'tomorrow', 'tom', 'tmr', 'tmrw', 'yesterday', 'next', 'this', 'in', 'every', 'every!',
  'daily', 'weekly', 'monthly', 'yearly', 'annually', 'fortnightly', 'end', 'eow', 'eom', 'eoy', 'on', 'by', 'due',
  'at', 'noon', 'midnight', 'weekend', 'coming', 'the', 'weekdays', 'workdays', ..._monthNames.keys, ..._dayNames.keys,
};

bool _canStart(String w) {
  w = w.replaceAll(RegExp(r'[,.;]+$'), '');
  if (_startWords.contains(w)) return true;
  if (RegExp(r'^\+?\d').hasMatch(w)) return true;
  return false;
}

/// One word on its own counts as a date only if it can't be anything else.
bool _strongSingle(String w) {
  w = w.replaceAll(RegExp(r'[,.;]+$'), '');
  const strong = {
    'today', 'tod', 'tonight', 'tomorrow', 'tom', 'tmr', 'tmrw', 'yesterday', 'eow', 'eom', 'eoy', 'weekend',
    'daily', 'weekly', 'monthly', 'yearly', 'annually', 'fortnightly', 'weekdays', 'workdays',
    'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday', 'mon', 'tue', 'tues', 'wed',
    'thu', 'thur', 'thurs', 'fri', 'sun', 'noon', 'midnight',
  };
  if (strong.contains(w)) return true;
  // 5pm, 17:00, 25/12, 2026-12-25, +3d, 15th.
  return RegExp(r'^(\d{1,2}(:\d{2})?(am|pm)|\d{1,2}:\d{2}|\d{1,2}[/.]\d{1,2}([/.]\d{2,4})?|\d{4}-\d{1,2}-\d{1,2}|\+\d+[dwmy]|\d{1,2}(st|nd|rd|th))$').hasMatch(w);
}

/// The next due date when a repeating task is completed.
/// Regular "every": the next date on the schedule after the due date, moved on
/// past today if it would still be in the past (as Todoist does). "every!":
/// counted from the day it was completed.
Day? nextDue(Rule r, Day due, Day completedOn, {int weekStart = 1}) {
  if (r.fromDone) {
    switch (r.unit) {
      case 'day':
        return _checkUntil(r, completedOn.add(r.every));
      case 'week':
        if (r.weekdays.isEmpty) return _checkUntil(r, completedOn.add(7 * r.every));
        return r.nextAfter(completedOn, completedOn, weekStart: weekStart);
      case 'month':
        if (r.monthDays.isEmpty && r.nth.isEmpty) return _checkUntil(r, completedOn.addMonths(r.every));
        return r.nextAfter(completedOn, completedOn, weekStart: weekStart);
      case 'year':
        if (r.month == null) return _checkUntil(r, completedOn.addMonths(12 * r.every));
        return r.nextAfter(completedOn, completedOn, weekStart: weekStart);
      case 'hour':
        return completedOn;
      default:
        return r.nextAfter(completedOn, completedOn, weekStart: weekStart);
    }
  }
  final anchor = r.start ?? due;
  var next = r.nextAfter(due, anchor, weekStart: weekStart);
  final today = completedOn;
  var guard = 0;
  while (next != null && !next.isAfter(today) && guard++ < 5000) {
    next = r.nextAfter(next, anchor, weekStart: weekStart);
  }
  return next;
}

Day? _checkUntil(Rule r, Day d) => (r.until != null && d.isAfter(r.until!)) ? null : d;

/// "Today", "Tomorrow", "Friday", "5 Dec", "5 Dec 2027".
String dayLabel(Day d, {DateTime? now, bool long = false}) {
  final today = Day.today(now);
  final gap = d.diff(today);
  if (gap == 0) return 'Today';
  if (gap == 1) return 'Tomorrow';
  if (gap == -1) return 'Yesterday';
  if (gap > 1 && gap < 7) return long ? weekdayLong[d.weekday - 1] : weekdayLong[d.weekday - 1];
  final base = '${d.d} ${monthShort[d.m - 1]}';
  return d.y == today.y ? base : '$base ${d.y}';
}

String fullDayLabel(Day d) => '${weekdayShort[d.weekday - 1]} ${d.d} ${monthShort[d.m - 1]} ${d.y}';

String timeLabel(String hhmm, {bool h24 = true}) {
  if (h24) return hhmm;
  final h = int.parse(hhmm.substring(0, 2)), m = hhmm.substring(3, 5);
  final ap = h >= 12 ? 'pm' : 'am';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return m == '00' ? '$h12$ap' : '$h12:$m$ap';
}
