import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'dates.dart';
import 'log.dart';
import 'model.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// One recorded change. Everything Docket does is a list of these: the history
/// screen shows them, undo reverses them, and sync (stage 2) swaps them
/// between devices.
class Op {
  Op({
    required this.id,
    required this.hlc,
    required this.ts,
    required this.device,
    required this.kind,
    required this.type,
    required this.eid,
    this.set = const {},
    this.old = const {},
    this.title = '',
    this.source = 'docket',
    this.group,
    this.extra = const {},
    this.histOnly = false,
  });

  final String id;

  /// Hybrid clock: orders changes across devices.
  final String hlc;

  /// When it happened (ms since 1970).
  final int ts;
  final String device;

  /// 'create', 'update', 'complete', 'uncomplete', 'delete', 'restore', 'move', 'archive', 'unarchive', 'paid', 'comment'.
  final String kind;
  final String type;
  final String eid;

  /// New values of the fields it changed, and their values before.
  final Map<String, Object?> set;
  final Map<String, Object?> old;

  /// The thing's name at the time (so the history can name deleted things).
  final String title;

  /// 'docket', 'todoist' (imported) or 'undo'.
  final String source;

  /// Changes made together (a bulk action, a task and its sub-tasks) share a group.
  final String? group;
  final Map<String, Object?> extra;

  /// Only history (imported from Todoist's activity log): it doesn't change anything.
  final bool histOnly;

  DateTime get when => DateTime.fromMillisecondsSinceEpoch(ts);

  Map<String, Object?> toJson() => {
        'id': id,
        'hlc': hlc,
        'ts': ts,
        'device': device,
        'kind': kind,
        'type': type,
        'eid': eid,
        if (set.isNotEmpty) 'set': set,
        if (old.isNotEmpty) 'old': old,
        if (title.isNotEmpty) 'title': title,
        if (source != 'docket') 'source': source,
        if (group != null) 'group': group,
        if (extra.isNotEmpty) 'extra': extra,
        if (histOnly) 'hist': true,
      };

  static Op fromJson(Map j) => Op(
        id: j['id'] as String,
        hlc: j['hlc'] as String,
        ts: (j['ts'] as num).toInt(),
        device: j['device'] as String? ?? '',
        kind: j['kind'] as String,
        type: j['type'] as String,
        eid: j['eid'] as String,
        set: (j['set'] as Map?)?.cast<String, Object?>() ?? const {},
        old: (j['old'] as Map?)?.cast<String, Object?>() ?? const {},
        title: j['title'] as String? ?? '',
        source: j['source'] as String? ?? 'docket',
        group: j['group'] as String?,
        extra: (j['extra'] as Map?)?.cast<String, Object?>() ?? const {},
        histOnly: j['hist'] == true,
      );
}

/// Filters for reading the history.
class OpQuery {
  OpQuery({this.kinds, this.types, this.eid, this.text, this.from, this.to, this.project, this.limit = 300, this.offset = 0, this.newestFirst = true});
  final Set<String>? kinds;
  final Set<String>? types;
  final String? eid;
  final String? text;
  final int? from, to;
  final String? project;
  final int limit, offset;
  final bool newestFirst;
}

/// The task database: every record in memory, every change on disk.
class Store extends ChangeNotifier {
  Store._(this.db, this.device);

  static late Store I;

  final Database db;
  final String device;
  final Map<String, Map<String, Rec>> _recs = {for (final t in T.all) t: {}};

  int _lastMs = 0;
  int _ctr = 0;
  int _batch = 0;
  bool _dirty = false;
  String? _group;

  /// Groups of changes that Ctrl+Z can take back, newest last.
  final List<List<Op>> undoStack = [];

  /// Settings for date maths (week start), set by the app.
  int weekStart = 1;

  static Store open(String path) {
    final db = sqlite3.open(path);
    db.execute('PRAGMA journal_mode=WAL');
    db.execute('PRAGMA synchronous=NORMAL');
    db.execute('''
      CREATE TABLE IF NOT EXISTS ops(
        id TEXT PRIMARY KEY, hlc TEXT NOT NULL, ts INTEGER NOT NULL, device TEXT, kind TEXT NOT NULL,
        type TEXT NOT NULL, eid TEXT NOT NULL, data TEXT NOT NULL, title TEXT, source TEXT, grp TEXT,
        hist INTEGER DEFAULT 0, project TEXT, synced INTEGER DEFAULT 0)''');
    db.execute('CREATE INDEX IF NOT EXISTS ops_eid ON ops(eid)');
    db.execute('CREATE INDEX IF NOT EXISTS ops_ts ON ops(ts)');
    db.execute('CREATE INDEX IF NOT EXISTS ops_grp ON ops(grp)');
    db.execute('CREATE TABLE IF NOT EXISTS recs(type TEXT, id TEXT, data TEXT, clk TEXT, PRIMARY KEY(type, id))');
    db.execute('CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT)');
    final dev = db.select("SELECT v FROM meta WHERE k='device'");
    String device;
    if (dev.isEmpty) {
      device = newId().substring(0, 8);
      db.execute("INSERT INTO meta(k, v) VALUES('device', ?)", [device]);
    } else {
      device = dev.first['v'] as String;
    }
    final s = Store._(db, device);
    s._load();
    return s;
  }

  void _load() {
    for (final r in db.select('SELECT type, id, data, clk FROM recs')) {
      final type = r['type'] as String;
      final f = (jsonDecode(r['data'] as String) as Map).cast<String, Object?>();
      final clk = (jsonDecode(r['clk'] as String) as Map).cast<String, String>();
      (_recs[type] ??= {})[r['id'] as String] = makeRec(type, r['id'] as String, f, clk);
    }
    final last = db.select('SELECT MAX(hlc) AS h FROM ops WHERE device = ?', [device]);
    final h = last.first['h'] as String?;
    if (h != null) _lastMs = int.tryParse(h.split(':').first) ?? 0;
    _ensureInbox();
  }

  void close() => db.dispose();

  /// Reads everything back from the disk (after another part of the app,
  /// like the phone's background sync, changed it).
  void reload() {
    for (final m in _recs.values) {
      m.clear();
    }
    _load();
    notifyListeners();
  }

  // ---------------- reading ----------------

  Map<String, Rec> raw(String type) => _recs[type] ??= {};
  Rec? get(String type, String id) => _recs[type]?[id];

  Iterable<Task> get allTasks => raw(T.task).values.cast<Task>();
  Iterable<Task> get tasks => allTasks.where((t) => !t.deleted);
  Iterable<Task> get openTasks => tasks.where((t) => !t.done && _projectLive(t.project));
  Iterable<Project> get allProjects => raw(T.project).values.cast<Project>();
  Iterable<Project> get projects => allProjects.where((p) => !p.deleted);
  Iterable<Section> get sections => raw(T.section).values.cast<Section>().where((s) => !s.deleted);
  Iterable<Label> get labels => raw(T.label).values.cast<Label>().where((s) => !s.deleted);
  Iterable<Filter> get filters => raw(T.filter).values.cast<Filter>().where((s) => !s.deleted);
  Iterable<Comment> get comments => raw(T.comment).values.cast<Comment>().where((s) => !s.deleted);
  Iterable<Reminder> get reminders => raw(T.reminder).values.cast<Reminder>().where((s) => !s.deleted);
  Iterable<Contract> get contracts => raw(T.contract).values.cast<Contract>().where((s) => !s.deleted);

  Task? task(String? id) => id == null ? null : raw(T.task)[id] as Task?;
  Project? project(String? id) => id == null ? null : raw(T.project)[id] as Project?;
  Section? section(String? id) => id == null ? null : raw(T.section)[id] as Section?;
  Label? labelNamed(String name) {
    final n = name.toLowerCase();
    for (final l in labels) {
      if (l.name.toLowerCase() == n) return l;
    }
    return null;
  }

  bool _projectLive(String id) {
    final p = project(id);
    return p == null || (!p.deleted && !p.archived);
  }

  Project get inbox => projects.firstWhere((p) => p.inbox, orElse: () => _ensureInbox());

  Project _ensureInbox() {
    for (final p in projects) {
      if (p.inbox) return p;
    }
    final id = 'inbox';
    final existing = project(id);
    if (existing != null) return existing;
    final now = DateTime.now().millisecondsSinceEpoch;
    final r = Project(id, {'name': 'Inbox', 'inbox': true, 'color': '#808080', 'order': -1.0, 'created': now});
    raw(T.project)[id] = r;
    _saveRec(r);
    return r;
  }

  List<Task> childrenOf(String id, {bool withDone = true}) {
    final l = tasks.where((t) => t.parent == id && (withDone || !t.done)).toList()..sort((a, b) => a.order.compareTo(b.order));
    return l;
  }

  /// Every sub-task under [id], at any depth.
  List<Task> descendants(String id) {
    final out = <Task>[];
    final byParent = <String, List<Task>>{};
    for (final t in allTasks) {
      if (t.parent != null) (byParent[t.parent!] ??= []).add(t);
    }
    void walk(String pid) {
      for (final c in byParent[pid] ?? const <Task>[]) {
        out.add(c);
        walk(c.id);
      }
    }

    walk(id);
    return out;
  }

  List<Project> childProjects(String? parent, {bool archived = false}) =>
      projects.where((p) => p.parent == parent && !p.inbox && p.archived == archived).toList()..sort((a, b) => a.order.compareTo(b.order));

  List<Section> sectionsOf(String project) =>
      sections.where((s) => s.project == project && !s.archived).toList()..sort((a, b) => a.order.compareTo(b.order));

  List<Comment> commentsOf({String? task, String? project}) =>
      comments.where((c) => (task != null && c.task == task) || (project != null && c.project == project && c.task == null)).toList()
        ..sort((a, b) => a.posted.compareTo(b.posted));

  List<Reminder> remindersOf(String task) => reminders.where((r) => r.task == task).toList();

  /// Where a task sits, for showing: "Work / Meetings".
  String placeOf(Task t) {
    final p = project(t.project);
    final s = section(t.section);
    return [p?.name ?? 'Inbox', if (s != null) s.name].join(' / ');
  }

  String? meta(String k) {
    final r = db.select('SELECT v FROM meta WHERE k = ?', [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  void setMeta(String k, String? v) {
    if (v == null) {
      db.execute('DELETE FROM meta WHERE k = ?', [k]);
    } else {
      db.execute('INSERT INTO meta(k, v) VALUES(?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v', [k, v]);
    }
  }

  // ---------------- history ----------------

  List<Op> history(OpQuery q) {
    final where = <String>[];
    final args = <Object?>[];
    if (q.kinds != null && q.kinds!.isNotEmpty) {
      where.add('kind IN (${List.filled(q.kinds!.length, '?').join(',')})');
      args.addAll(q.kinds!);
    }
    if (q.types != null && q.types!.isNotEmpty) {
      where.add('type IN (${List.filled(q.types!.length, '?').join(',')})');
      args.addAll(q.types!);
    }
    if (q.eid != null) {
      where.add('eid = ?');
      args.add(q.eid);
    }
    if (q.project != null) {
      where.add('project = ?');
      args.add(q.project);
    }
    if (q.text != null && q.text!.trim().isNotEmpty) {
      where.add('(title LIKE ? OR data LIKE ?)');
      final like = '%${q.text!.trim()}%';
      args
        ..add(like)
        ..add(like);
    }
    if (q.from != null) {
      where.add('ts >= ?');
      args.add(q.from);
    }
    if (q.to != null) {
      where.add('ts < ?');
      args.add(q.to);
    }
    final sql = 'SELECT * FROM ops${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'} '
        'ORDER BY ts ${q.newestFirst ? 'DESC' : 'ASC'}, hlc ${q.newestFirst ? 'DESC' : 'ASC'} LIMIT ? OFFSET ?';
    args
      ..add(q.limit)
      ..add(q.offset);
    return [for (final r in db.select(sql, args)) _opFromRow(r)];
  }

  int historyCount() => db.select('SELECT COUNT(*) AS n FROM ops').first['n'] as int;

  Op _opFromRow(Row r) {
    final d = (jsonDecode(r['data'] as String) as Map);
    return Op(
      id: r['id'] as String,
      hlc: r['hlc'] as String,
      ts: r['ts'] as int,
      device: r['device'] as String? ?? '',
      kind: r['kind'] as String,
      type: r['type'] as String,
      eid: r['eid'] as String,
      set: (d['set'] as Map?)?.cast<String, Object?>() ?? const {},
      old: (d['old'] as Map?)?.cast<String, Object?>() ?? const {},
      extra: (d['extra'] as Map?)?.cast<String, Object?>() ?? const {},
      title: r['title'] as String? ?? '',
      source: r['source'] as String? ?? 'docket',
      group: r['grp'] as String?,
      histOnly: (r['hist'] as int? ?? 0) == 1,
    );
  }

  /// When each time a (repeating) task was completed, without ones that were
  /// taken back (undone or reopened straight after).
  List<Op> completionsOf(String taskId) =>
      effectiveCompletions(history(OpQuery(eid: taskId, kinds: {'complete', 'uncomplete'}, limit: 5000, newestFirst: false)));

  /// Completions that still stand: an "uncomplete" (undo or reopening) cancels
  /// the completion before it. [ops] must be oldest first.
  static List<Op> effectiveCompletions(List<Op> ops) {
    final byTask = <String, List<Op>>{};
    for (final o in ops) {
      final l = byTask[o.eid] ??= [];
      if (o.kind == 'complete') {
        l.add(o);
      } else if (o.kind == 'uncomplete' && o.extra['reason'] == null && l.isNotEmpty) {
        l.removeLast();
      }
    }
    return [for (final l in byTask.values) ...l]..sort((a, b) => a.ts.compareTo(b.ts));
  }

  bool hasOp(String id) => db.select('SELECT 1 FROM ops WHERE id = ?', [id]).isNotEmpty;

  /// The recorded changes with these ids, oldest first.
  List<Op> opsById(List<String> ids) {
    final out = <Op>[];
    for (var i = 0; i < ids.length; i += 500) {
      final part = ids.sublist(i, math.min(ids.length, i + 500));
      out.addAll(db.select('SELECT * FROM ops WHERE id IN (${List.filled(part.length, '?').join(',')}) ORDER BY hlc', part).map(_opFromRow));
    }
    out.sort((a, b) => a.hlc.compareTo(b.hlc));
    return out;
  }

  /// Moves the clock past a change from another device, so changes made here
  /// afterwards always count as newer.
  void observe(String hlc) {
    final ms = int.tryParse(hlc.split(':').first) ?? 0;
    if (ms > _lastMs) {
      _lastMs = ms;
      _ctr = 0;
    }
  }

  /// Tells the screens that things changed (after a sync).
  void refresh() => notifyListeners();

  /// A new device makes its own empty Inbox. Once the other devices' changes
  /// arrive there can be two: tasks in the spare one move to the real one,
  /// and the spare goes.
  void mergeInboxes() {
    final boxes = allProjects.where((p) => p.inbox && !p.deleted).toList();
    if (boxes.length < 2) return;
    bool hasOps(String id) => db.select('SELECT 1 FROM ops WHERE eid = ? LIMIT 1', [id]).isNotEmpty;
    // Keep the one with a real history (the imported or first-made one).
    boxes.sort((a, b) {
      final ha = hasOps(a.id) ? 0 : 1, hb = hasOps(b.id) ? 0 : 1;
      if (ha != hb) return ha.compareTo(hb);
      if ((a.id == 'inbox') != (b.id == 'inbox')) return a.id == 'inbox' ? 1 : -1;
      return ((a.f['created'] as num?) ?? 0).compareTo((b.f['created'] as num?) ?? 0);
    });
    final keep = boxes.first;
    batch(() {
      for (final spare in boxes.skip(1)) {
        for (final t in allTasks.where((t) => t.project == spare.id && !t.deleted).toList()) {
          update(t, {'project': keep.id});
        }
        for (final sec in raw(T.section).values.cast<Section>().where((x) => x.project == spare.id && !x.deleted).toList()) {
          update(sec, {'project': keep.id});
        }
        if (hasOps(spare.id)) {
          _record('delete', T.project, spare.id, {'deleted': true, 'inbox': false}, {'deleted': spare.f['deleted'], 'inbox': true}, title: 'Spare Inbox');
        } else {
          raw(T.project).remove(spare.id);
          db.execute('DELETE FROM recs WHERE type = ? AND id = ?', [T.project, spare.id]);
          _dirty = true;
        }
      }
    }, undoable: false);
  }

  // ---------------- writing ----------------

  String _tick([int? at]) {
    final ms = math.max(at ?? DateTime.now().millisecondsSinceEpoch, _lastMs);
    if (ms > _lastMs) {
      _lastMs = ms;
      _ctr = 0;
    } else {
      _ctr++;
    }
    return '${_lastMs.toString().padLeft(13, '0')}:${_ctr.toString().padLeft(5, '0')}:$device';
  }

  /// Runs [fn] as one database transaction and one group of changes (one undo).
  R batch<R>(R Function() fn, {bool undoable = true, String? group}) {
    final outer = _batch == 0;
    if (outer) {
      db.execute('BEGIN');
      _group = group ?? newId();
      _pendingUndo = [];
    }
    _batch++;
    try {
      final r = fn();
      _batch--;
      if (outer) {
        db.execute('COMMIT');
        if (undoable && _pendingUndo.isNotEmpty) {
          undoStack.add(_pendingUndo);
          if (undoStack.length > 100) undoStack.removeAt(0);
        }
        _group = null;
        if (_dirty) {
          _dirty = false;
          notifyListeners();
        }
      }
      return r;
    } catch (e) {
      _batch--;
      if (outer) {
        try {
          db.execute('ROLLBACK');
        } catch (_) {}
        _group = null;
        // Memory may now differ from the disk: read everything back.
        for (final m in _recs.values) {
          m.clear();
        }
        _load();
        notifyListeners();
      }
      rethrow;
    }
  }

  List<Op> _pendingUndo = [];

  Op _record(String kind, String type, String eid, Map<String, Object?> set, Map<String, Object?> old,
      {String title = '', String source = 'docket', Map<String, Object?> extra = const {}, int? ts, bool histOnly = false}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final op = Op(
      id: newId(),
      hlc: _tick(),
      ts: ts ?? now,
      device: device,
      kind: kind,
      type: type,
      eid: eid,
      set: set,
      old: old,
      title: title,
      source: source,
      group: _group,
      extra: extra,
      histOnly: histOnly,
    );
    apply(op);
    if (_batch > 0 && source != 'todoist') _pendingUndo.add(op);
    return op;
  }

  /// Applies a change (made here, imported, or from another device) and saves it.
  /// A field only changes if this change is newer than the one that set it.
  bool apply(Op op, {bool notify = true}) {
    if (hasOp(op.id)) return false;
    String? projectOf;
    if (!op.histOnly) {
      final m = raw(op.type);
      final rec = m[op.eid] ?? (m[op.eid] = makeRec(op.type, op.eid));
      var changed = false;
      for (final e in op.set.entries) {
        final c = rec.clk[e.key];
        if (c == null || op.hlc.compareTo(c) > 0) {
          if (e.value == null) {
            rec.f.remove(e.key);
          } else {
            rec.f[e.key] = e.value;
          }
          rec.clk[e.key] = op.hlc;
          changed = true;
        }
      }
      if (changed) {
        if (op.kind != 'create' || rec.f['updated'] == null) rec.f['updated'] = op.ts;
        _saveRec(rec);
      }
      projectOf = _projectFor(rec);
    } else {
      final rec = get(op.type, op.eid);
      projectOf = rec == null ? null : _projectFor(rec);
    }
    db.execute(
      'INSERT OR IGNORE INTO ops(id, hlc, ts, device, kind, type, eid, data, title, source, grp, hist, project) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        op.id, op.hlc, op.ts, op.device, op.kind, op.type, op.eid,
        jsonEncode({if (op.set.isNotEmpty) 'set': op.set, if (op.old.isNotEmpty) 'old': op.old, if (op.extra.isNotEmpty) 'extra': op.extra}),
        op.title, op.source, op.group, op.histOnly ? 1 : 0, projectOf,
      ],
    );
    if (_batch > 0) {
      _dirty = true;
    } else if (notify) {
      notifyListeners();
    }
    return true;
  }

  String? _projectFor(Rec r) => switch (r) {
        Task t => t.project,
        Section s => s.project,
        Project p => p.id,
        Comment c => c.project ?? task(c.task)?.project,
        Reminder rm => task(rm.task)?.project,
        _ => null,
      };

  void _saveRec(Rec r) {
    db.execute('INSERT INTO recs(type, id, data, clk) VALUES(?,?,?,?) ON CONFLICT(type, id) DO UPDATE SET data = excluded.data, clk = excluded.clk',
        [r.type, r.id, jsonEncode(r.f), jsonEncode(r.clk)]);
  }

  /// Makes something new. Returns its id.
  String create(String type, Map<String, Object?> fields, {String? id, String source = 'docket', int? ts, Map<String, Object?> extra = const {}}) {
    final rid = id ?? newId();
    final now = ts ?? DateTime.now().millisecondsSinceEpoch;
    final set = <String, Object?>{'created': now, ...fields};
    set.removeWhere((k, v) => v == null);
    batch(() {
      _record('create', type, rid, set, const {}, title: (set['title'] ?? set['name'] ?? set['text'] ?? '') as String, source: source, ts: ts, extra: extra);
    });
    return rid;
  }

  /// Changes some fields. Only fields that really change are recorded.
  void update(Rec r, Map<String, Object?> changes, {String kind = 'update', String source = 'docket', Map<String, Object?> extra = const {}, int? ts}) {
    final set = <String, Object?>{};
    final old = <String, Object?>{};
    for (final e in changes.entries) {
      final before = r.f[e.key];
      if (_same(before, e.value)) continue;
      set[e.key] = e.value;
      old[e.key] = before;
    }
    if (set.isEmpty) return;
    batch(() {
      _record(kind, r.type, r.id, set, old, title: r.title, source: source, extra: extra, ts: ts);
    });
  }

  static bool _same(Object? a, Object? b) {
    if (a == null && b == null) return true;
    if (a is List || a is Map || b is List || b is Map) return jsonEncode(a) == jsonEncode(b);
    return a == b;
  }

  /// Adds a history line that changes nothing (imported activity).
  void addHistory(Op op) => apply(op);

  Op makeHistoryOp({
    required String kind,
    required String type,
    required String eid,
    required int ts,
    String title = '',
    Map<String, Object?> set = const {},
    Map<String, Object?> old = const {},
    Map<String, Object?> extra = const {},
    String? id,
  }) =>
      _histOp(id ?? newId(), ts, kind, type, eid, set, old, title, extra);

  Op _histOp(String id, int ts, String kind, String type, String eid, Map<String, Object?> set, Map<String, Object?> old, String title,
          Map<String, Object?> extra) =>
      Op(
        id: id,
        // Two things at the same moment still need their own place in the
        // order, so the middle part comes from the id (the same on every device).
        hlc: '${ts.toString().padLeft(13, '0')}:${(id.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0xFFFFF) % 100000).toString().padLeft(5, '0')}:todoist',
        ts: ts,
        device: 'todoist',
        kind: kind,
        type: type,
        eid: eid,
        set: set,
        old: old,
        title: title,
        source: 'todoist',
        extra: extra,
        histOnly: true,
      );

  // ---------------- tasks ----------------

  double nextOrder(Iterable<Rec> siblings) {
    var m = 0.0;
    for (final s in siblings) {
      if (s.order > m) m = s.order;
    }
    return m + 1;
  }

  String addTask({
    required String title,
    String? project,
    String? section,
    String? parent,
    String notes = '',
    int priority = 4,
    List<String> labels = const [],
    Due? due,
    Day? deadline,
    int? duration,
    double? order,
    Map? location,
  }) {
    final pid = project ?? (parent != null ? task(parent)?.project : null) ?? inbox.id;
    final siblings = tasks.where((t) => t.project == pid && t.section == section && t.parent == parent);
    return batch(() {
      // Labels that don't exist yet are made.
      for (final l in labels) {
        if (labelNamed(l) == null) create(T.label, {'name': l, 'color': '#808080', 'order': nextOrder(this.labels)});
      }
      return create(T.task, {
        'title': title,
        'project': pid,
        'section': section,
        'parent': parent,
        if (notes.isNotEmpty) 'notes': notes,
        'priority': priority,
        if (labels.isNotEmpty) 'labels': labels,
        'due': due?.toJson(),
        'deadline': deadline?.toString(),
        'duration': duration,
        'order': order ?? nextOrder(siblings),
        'location': location,
      });
    });
  }

  /// Ticks a task off. A repeating task moves on to its next date instead.
  void complete(Task t, {DateTime? at}) {
    final when = at ?? DateTime.now();
    final due = t.due;
    batch(() {
      if (due != null && due.recurring) {
        final next = nextDue(due.rule!, due.date, Day.of(when), weekStart: weekStart);
        if (next != null) {
          final nd = Due(date: next, time: due.time, rule: due.rule, text: due.text);
          _record('complete', T.task, t.id, {'due': nd.toJson(), 'lastDone': when.millisecondsSinceEpoch},
              {'due': t.f['due'], 'lastDone': t.f['lastDone']},
              title: t.title, extra: {'recurring': true, 'occurrence': due.date.toString()}, ts: when.millisecondsSinceEpoch);
          // Its sub-tasks start again for the next time.
          for (final c in descendants(t.id)) {
            if (c.done && !c.deleted) {
              _record('uncomplete', T.task, c.id, {'done': false, 'doneAt': null}, {'done': true, 'doneAt': c.f['doneAt']},
                  title: c.title, extra: {'reason': 'parent repeats'});
            }
          }
          return;
        }
      }
      _record('complete', T.task, t.id, {'done': true, 'doneAt': when.millisecondsSinceEpoch}, {'done': t.f['done'], 'doneAt': t.f['doneAt']},
          title: t.title, extra: {if (due != null) 'occurrence': due.date.toString()}, ts: when.millisecondsSinceEpoch);
      for (final c in descendants(t.id)) {
        if (!c.done && !c.deleted) {
          _record('complete', T.task, c.id, {'done': true, 'doneAt': when.millisecondsSinceEpoch}, {'done': false, 'doneAt': null},
              title: c.title, extra: {'reason': 'parent completed'});
        }
      }
    });
  }

  void uncomplete(Task t) {
    batch(() {
      _record('uncomplete', T.task, t.id, {'done': false, 'doneAt': null}, {'done': t.f['done'], 'doneAt': t.f['doneAt']}, title: t.title);
      // A completed parent comes back too.
      var p = task(t.parent);
      while (p != null) {
        if (p.done) {
          _record('uncomplete', T.task, p.id, {'done': false, 'doneAt': null}, {'done': true, 'doneAt': p.f['doneAt']},
              title: p.title, extra: {'reason': 'sub-task reopened'});
        }
        p = task(p.parent);
      }
    });
  }

  /// Moves a task (and its sub-tasks) to another project, section or parent.
  void moveTask(Task t, {required String project, String? section, String? parent, double? order}) {
    batch(() {
      final siblings = tasks.where((x) => x.project == project && x.section == section && x.parent == parent && x.id != t.id);
      update(t, {
        'project': project,
        'section': section,
        'parent': parent,
        'order': order ?? nextOrder(siblings),
      }, kind: 'move');
      // Sub-tasks go with it.
      for (final c in descendants(t.id)) {
        if (c.project != project) update(c, {'project': project, 'section': section}, kind: 'move');
      }
    });
  }

  /// Deletes (recoverably: the history keeps it and it can be restored).
  void delete(Rec r) {
    final now = DateTime.now().millisecondsSinceEpoch;
    batch(() {
      void del(Rec x) {
        if (x.deleted) return;
        _record('delete', x.type, x.id, {'deleted': true, 'deletedAt': now}, {'deleted': x.f['deleted'], 'deletedAt': x.f['deletedAt']}, title: x.title);
      }

      del(r);
      if (r is Task) {
        for (final c in descendants(r.id)) {
          del(c);
        }
      } else if (r is Project) {
        final ids = <String>{r.id};
        void subs(String id) {
          for (final p in projects.where((p) => p.parent == id)) {
            ids.add(p.id);
            subs(p.id);
          }
        }

        subs(r.id);
        for (final id in ids) {
          if (id != r.id) del(project(id)!);
        }
        for (final s in sections.where((s) => ids.contains(s.project)).toList()) {
          del(s);
        }
        for (final t in tasks.where((t) => ids.contains(t.project)).toList()) {
          del(t);
        }
      } else if (r is Section) {
        for (final t in tasks.where((t) => t.section == r.id).toList()) {
          del(t);
        }
      } else if (r is Label) {
        // Tasks lose the label.
        for (final t in tasks.where((t) => t.labels.contains(r.name)).toList()) {
          update(t, {'labels': t.labels.where((l) => l != r.name).toList()});
        }
      }
    });
  }

  /// Brings back something deleted, with whatever was deleted along with it.
  void restore(Rec r) {
    final when = r.deletedAt;
    batch(() {
      void res(Rec x) {
        if (!x.deleted) return;
        _record('restore', x.type, x.id, {'deleted': false, 'deletedAt': null}, {'deleted': true, 'deletedAt': x.f['deletedAt']}, title: x.title);
      }

      res(r);
      if (when == null) return;
      // Things deleted in the same moment come back too.
      for (final type in T.all) {
        for (final x in raw(type).values.toList()) {
          if (x.deleted && x.deletedAt == when && x.id != r.id) res(x);
        }
      }
      // A restored task inside a deleted project or parent needs somewhere to be.
      if (r is Task) {
        final pr = project(r.project);
        if (pr == null || pr.deleted) update(r, {'project': inbox.id, 'section': null}, kind: 'move');
        final par = task(r.parent);
        if (r.parent != null && (par == null || par.deleted)) update(r, {'parent': null}, kind: 'move');
      }
    });
  }

  void renameLabel(Label l, String name) {
    batch(() {
      final old = l.name;
      update(l, {'name': name});
      for (final t in tasks.where((t) => t.labels.contains(old)).toList()) {
        update(t, {'labels': [for (final x in t.labels) x == old ? name : x]});
      }
    });
  }

  /// Takes back the last group of changes (Ctrl+Z).
  String? undo() {
    if (undoStack.isEmpty) return null;
    final ops = undoStack.removeLast();
    var what = '';
    batch(() {
      for (final op in ops.reversed) {
        final r = get(op.type, op.eid);
        if (r == null) continue;
        final back = <String, Object?>{};
        if (op.kind == 'create') {
          back['deleted'] = true;
          back['deletedAt'] = DateTime.now().millisecondsSinceEpoch;
        } else {
          for (final k in op.set.keys) {
            back[k] = op.old[k];
          }
        }
        final kind = switch (op.kind) {
          'complete' => 'uncomplete',
          'uncomplete' => 'complete',
          'delete' => 'restore',
          'restore' => 'delete',
          'create' => 'delete',
          'archive' => 'unarchive',
          'unarchive' => 'archive',
          _ => op.kind,
        };
        _record(kind, op.type, op.eid, back, {for (final k in back.keys) k: r.f[k]}, title: r.title, source: 'docket', extra: {'undo': true});
        what = _describeUndo(op);
      }
    }, undoable: false);
    return what;
  }

  String _describeUndo(Op op) => switch (op.kind) {
        'complete' => 'Ticked off "${op.title}" taken back',
        'delete' => '"${op.title}" brought back',
        'create' => '"${op.title}" taken away again',
        _ => 'Change to "${op.title}" taken back',
      };

  // ---------------- maintenance ----------------

  /// A copy of the database, once a day, keeping the last [keep].
  void dailyBackup(String dir, {int keep = 14}) {
    try {
      final d = Directory(dir)..createSync(recursive: true);
      final stamp = Day.today().toString();
      final target = p.join(dir, 'docket-$stamp.db');
      if (File(target).existsSync()) return;
      db.execute('VACUUM INTO ?', [target]);
      final old = d.listSync().whereType<File>().where((f) => p.basename(f.path).startsWith('docket-')).toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final f in old.skip(keep)) {
        f.deleteSync();
      }
    } catch (e) {
      AppLog.I.warn('The daily backup couldn\'t be made: $e');
    }
  }

  /// Every change, for exporting or (later) syncing.
  Iterable<Op> allOps() sync* {
    const page = 5000;
    var off = 0;
    while (true) {
      final rows = db.select('SELECT * FROM ops ORDER BY hlc LIMIT ? OFFSET ?', [page, off]);
      if (rows.isEmpty) return;
      for (final r in rows) {
        yield _opFromRow(r);
      }
      off += page;
    }
  }

  /// Forgets everything (Settings → Reset). The history goes too.
  void wipe() {
    db.execute('DELETE FROM ops');
    db.execute('DELETE FROM recs');
    db.execute("DELETE FROM meta WHERE k != 'device'");
    for (final m in _recs.values) {
      m.clear();
    }
    undoStack.clear();
    _ensureInbox();
    notifyListeners();
  }

  void changed() => notifyListeners();
}
