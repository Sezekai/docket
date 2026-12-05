import 'dates.dart';

/// Every kind of thing Docket keeps.
abstract class T {
  static const task = 'task';
  static const project = 'project';
  static const section = 'section';
  static const label = 'label';
  static const filter = 'filter';
  static const comment = 'comment';
  static const reminder = 'reminder';
  static const contract = 'contract';
  static const all = [project, section, label, filter, task, comment, reminder, contract];
}

/// One record: a task, project, label… Its fields live in [f], so every
/// change can be recorded field by field (history, undo and, later, sync).
class Rec {
  Rec(this.type, this.id, [Map<String, Object?>? f, Map<String, String>? clk])
      : f = f ?? {},
        clk = clk ?? {};
  final String type;
  final String id;
  final Map<String, Object?> f;

  /// When each field last changed (hybrid clock), for merging changes.
  final Map<String, String> clk;

  bool get deleted => f['deleted'] == true;
  int? get deletedAt => (f['deletedAt'] as num?)?.toInt();
  int get created => (f['created'] as num?)?.toInt() ?? 0;
  int get updated => (f['updated'] as num?)?.toInt() ?? created;
  double get order => (f['order'] as num?)?.toDouble() ?? 0;
  String? get todoistId => f['todoistId'] as String?;

  /// A readable name for the history and confirmations.
  String get title => (f['title'] ?? f['name'] ?? f['text'] ?? '') as String;

  String? s(String k) => f[k] as String?;
  bool b(String k) => f[k] == true;
}

class Due {
  Due({required this.date, this.time, this.rule, this.text});
  final Day date;
  final String? time;
  final Rule? rule;

  /// The words it was set with ("every 1st at 9am").
  final String? text;

  bool get recurring => rule != null;

  DateTime get at {
    if (time == null) return DateTime(date.y, date.m, date.d, 23, 59, 59);
    return DateTime(date.y, date.m, date.d, int.parse(time!.substring(0, 2)), int.parse(time!.substring(3, 5)));
  }

  Map<String, Object?> toJson() => {
        'date': date.toString(),
        if (time != null) 'time': time,
        if (rule != null) 'rule': rule!.toJson(),
        if (text != null && text!.isNotEmpty) 'text': text,
      };

  static Due? fromJson(Object? j) {
    if (j is! Map) return null;
    final d = Day.tryParse(j['date'] as String?);
    if (d == null) return null;
    return Due(date: d, time: j['time'] as String?, rule: Rule.fromJson(j['rule']), text: j['text'] as String?);
  }

  static Due? fromParsed(ParsedDue p) {
    if (p.date == null) return null;
    return Due(date: p.date!, time: p.time, rule: p.rule, text: p.rule != null ? p.text : null);
  }
}

class Task extends Rec {
  Task(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.task, id, f, clk);

  @override
  String get title => s('title') ?? '';
  String get notes => s('notes') ?? '';
  String get project => s('project') ?? '';
  String? get section => s('section');
  String? get parent => s('parent');

  /// 1 = the highest (p1) … 4 = none (p4), as Todoist shows them.
  int get priority => ((f['priority'] as num?)?.toInt() ?? 4).clamp(1, 4);
  List<String> get labels => [for (final l in (f['labels'] as List? ?? const [])) l as String];
  Due? get due => Due.fromJson(f['due']);
  Day? get deadline => Day.tryParse(s('deadline'));

  /// Minutes.
  int? get duration => (f['duration'] as num?)?.toInt();
  bool get done => b('done');
  int? get doneAt => (f['doneAt'] as num?)?.toInt();
  bool get collapsed => b('collapsed');

  /// {name, address, lat, lng}
  Map? get location => f['location'] as Map?;
}

class Project extends Rec {
  Project(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.project, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;
  String get color => s('color') ?? '#808080';
  String? get parent => s('parent');
  bool get favorite => b('favorite');
  bool get archived => b('archived');
  bool get inbox => b('inbox');
  bool get collapsed => b('collapsed');

  /// 'list', 'board', 'grid' or 'calendar'.
  String get view => s('view') ?? 'list';
  String get notes => s('notes') ?? '';
}

class Section extends Rec {
  Section(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.section, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;
  String get project => s('project') ?? '';
  bool get collapsed => b('collapsed');
  bool get archived => b('archived');
}

class Label extends Rec {
  Label(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.label, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;
  String get color => s('color') ?? '#808080';
  bool get favorite => b('favorite');
}

class Filter extends Rec {
  Filter(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.filter, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;
  String get query => s('query') ?? '';
  String get color => s('color') ?? '#808080';
  bool get favorite => b('favorite');
}

class Comment extends Rec {
  Comment(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.comment, id, f, clk);
  String? get task => s('task');
  String? get project => s('project');
  String get text => s('text') ?? '';
  @override
  String get title => text;
  int get posted => (f['posted'] as num?)?.toInt() ?? created;

  /// {name, path (inside the attachments folder), size, mime, url}
  Map? get file => f['file'] as Map?;
}

class Reminder extends Rec {
  Reminder(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.reminder, id, f, clk);
  String get task => s('task') ?? '';

  /// 'before' (minutes before the due time), 'at' (a date and time) or 'location'.
  String get kind => s('kind') ?? 'before';
  int get minutes => (f['minutes'] as num?)?.toInt() ?? 0;

  /// Local date and time, 'YYYY-MM-DDTHH:MM'.
  String? get at => s('at');

  /// {name, lat, lng, radius, trigger: 'enter' | 'leave'}
  Map? get location => f['location'] as Map?;
}

/// A payment, contract or anything that expires.
class Contract extends Rec {
  Contract(String id, [Map<String, Object?>? f, Map<String, String>? clk]) : super(T.contract, id, f, clk);
  String get name => s('name') ?? '';
  @override
  String get title => name;

  /// 'payment', 'contract' or 'expiry'.
  String get kind => s('kind') ?? 'payment';
  String get provider => s('provider') ?? '';
  double? get amount => (f['amount'] as num?)?.toDouble();
  String get currency => s('currency') ?? 'GBP';

  /// 'none', 'week', 'month', 'quarter', 'year' — with [every] of them.
  String get freq => s('freq') ?? 'none';
  int get every => (f['every'] as num?)?.toInt() ?? 1;
  Day? get start => Day.tryParse(s('start'));

  /// The next payment or renewal.
  Day? get next => Day.tryParse(s('next'));

  /// When the contract ends or the thing expires.
  Day? get end => Day.tryParse(s('end'));

  /// Days' notice needed to cancel.
  int? get notice => (f['notice'] as num?)?.toInt();

  /// Remind this many days before each date.
  List<int> get remind => [for (final x in (f['remind'] as List? ?? const [7, 1])) (x as num).toInt()];
  String get account => s('account') ?? '';
  bool get autoRenew => b('autoRenew');
  String get category => s('category') ?? '';
  String get notes => s('notes') ?? '';
  String get color => s('color') ?? '';
  bool get archived => b('archived');

  /// [{name, path, size, mime}]
  List<Map> get files => [for (final x in (f['files'] as List? ?? const [])) x as Map];

  /// The date after [d] for a repeating payment.
  Day? after(Day d) {
    switch (freq) {
      case 'week':
        return d.add(7 * every);
      case 'month':
        return d.addMonths(every);
      case 'quarter':
        return d.addMonths(3 * every);
      case 'year':
        return d.addMonths(12 * every);
    }
    return null;
  }

  /// What it costs a month and a year (repeating payments only).
  double? get perMonth {
    final a = amount;
    if (a == null) return null;
    return switch (freq) {
      'week' => a * 52 / 12 / every,
      'month' => a / every,
      'quarter' => a / 3 / every,
      'year' => a / 12 / every,
      _ => null,
    };
  }

  /// The day notice must be given by (the end, or the next renewal, minus the notice).
  Day? get noticeBy {
    final n = notice;
    final d = end ?? (autoRenew ? next : null);
    if (n == null || d == null) return null;
    return d.add(-n);
  }
}

Rec makeRec(String type, String id, [Map<String, Object?>? f, Map<String, String>? clk]) => switch (type) {
      T.task => Task(id, f, clk),
      T.project => Project(id, f, clk),
      T.section => Section(id, f, clk),
      T.label => Label(id, f, clk),
      T.filter => Filter(id, f, clk),
      T.comment => Comment(id, f, clk),
      T.reminder => Reminder(id, f, clk),
      T.contract => Contract(id, f, clk),
      _ => Rec(type, id, f, clk),
    };

/// Todoist's colours, by the names its API uses (projects, labels, filters).
const todoistColors = <String, String>{
  'berry_red': '#b8256f',
  'red': '#db4035',
  'orange': '#ff9933',
  'yellow': '#fad000',
  'olive_green': '#afb83b',
  'lime_green': '#7ecc49',
  'green': '#299438',
  'mint_green': '#6accbc',
  'teal': '#158fad',
  'sky_blue': '#14aaf5',
  'light_blue': '#96c3eb',
  'blue': '#4073ff',
  'grape': '#884dff',
  'violet': '#af38eb',
  'lavender': '#eb96eb',
  'magenta': '#e05194',
  'salmon': '#ff8d85',
  'charcoal': '#808080',
  'grey': '#b8b8b8',
  'taupe': '#ccac93',
};

const colorNames = <String, String>{
  '#b8256f': 'Berry red', '#db4035': 'Red', '#ff9933': 'Orange', '#fad000': 'Yellow', '#afb83b': 'Olive green',
  '#7ecc49': 'Lime green', '#299438': 'Green', '#6accbc': 'Mint green', '#158fad': 'Teal', '#14aaf5': 'Sky blue',
  '#96c3eb': 'Light blue', '#4073ff': 'Blue', '#884dff': 'Grape', '#af38eb': 'Violet', '#eb96eb': 'Lavender',
  '#e05194': 'Magenta', '#ff8d85': 'Salmon', '#808080': 'Charcoal', '#b8b8b8': 'Grey', '#ccac93': 'Taupe',
};
