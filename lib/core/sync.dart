import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'log.dart';
import 'store.dart';

/// How sync works
///
/// Every change Docket makes is an [Op]. Each device uploads the changes it
/// hasn't uploaded yet as one small compressed file (`ops.<device>.<n>.gz`)
/// into Docket's own hidden folder in Google Drive, and downloads the files
/// the other devices have added. Changes merge field by field: the newer
/// change to a field wins, so two devices editing different things never
/// clash, and nothing is ever overwritten wholesale. The devices don't need
/// to be on at the same time or on the same Wi-Fi.

/// A file in the shared sync space.
class RemoteFile {
  RemoteFile(this.id, this.name, this.size);
  final String id;
  final String name;
  final int size;
}

/// Where the sync files live.
abstract class SyncBackend {
  String get label;
  Future<List<RemoteFile>> list();
  Future<Uint8List> read(RemoteFile f);
  Future<void> write(String name, Uint8List bytes);
  Future<void> delete(RemoteFile f);

  /// Who it belongs to (the Google account), if known.
  Future<String?> account() async => null;
}

/// A plain folder: for tests, and usable with a folder Google Drive for
/// desktop keeps in step.
class FolderBackend extends SyncBackend {
  FolderBackend(this.dir);
  final String dir;

  @override
  String get label => dir;

  @override
  Future<List<RemoteFile>> list() async {
    final d = Directory(dir);
    if (!d.existsSync()) d.createSync(recursive: true);
    return [
      for (final f in d.listSync().whereType<File>())
        if (!p.basename(f.path).endsWith('.part')) RemoteFile(f.path, p.basename(f.path), f.lengthSync()),
    ];
  }

  @override
  Future<Uint8List> read(RemoteFile f) => File(f.id).readAsBytes();

  @override
  Future<void> write(String name, Uint8List bytes) async {
    Directory(dir).createSync(recursive: true);
    final tmp = File(p.join(dir, '$name.part'));
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(p.join(dir, name));
  }

  @override
  Future<void> delete(RemoteFile f) async {
    final file = File(f.id);
    if (file.existsSync()) file.deleteSync();
  }
}

// ---------------------------------------------------------------- Google sign-in

/// Docket's Google sign-in details (from the release build, or typed into Settings).
class GoogleClient {
  GoogleClient(this.id, this.secret);
  final String id;
  final String secret;

  static const _builtId = String.fromEnvironment('DOCKET_GOOGLE_ID');
  static const _builtSecret = String.fromEnvironment('DOCKET_GOOGLE_SECRET');

  static GoogleClient? current({String? id, String? secret}) {
    final i = (id != null && id.isNotEmpty) ? id : _builtId;
    final s = (secret != null && secret.isNotEmpty) ? secret : _builtSecret;
    if (i.isEmpty) return null;
    return GoogleClient(i, s);
  }

  static bool get builtIn => _builtId.isNotEmpty;
}

/// Signs in to Google (in the browser) and keeps the sign-in fresh.
///
/// The browser comes back to a one-off address on this device
/// (`http://127.0.0.1:<port>`), and PKCE means a stolen code is no use to
/// anyone else. Only Docket's own hidden Drive folder is asked for
/// (`drive.appdata`): Docket can't see any of your other files.
class DriveAuth {
  DriveAuth(this.client, {this.authBase = 'https://accounts.google.com', this.tokenUrl = 'https://oauth2.googleapis.com/token', this.refreshToken});

  final GoogleClient client;
  final String authBase;
  final String tokenUrl;
  String? refreshToken;
  String? _access;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);

  static const scope = 'https://www.googleapis.com/auth/drive.appdata';

  bool get signedIn => refreshToken != null;

  /// Opens the sign-in page with [openUrl] and waits for Google to send the
  /// browser back. Returns when signed in; throws if it fails or times out.
  Future<void> signIn(Future<void> Function(Uri url) openUrl, {Duration timeout = const Duration(minutes: 5)}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    final verifier = _random(64);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final state = _random(24);
    final url = Uri.parse('$authBase/o/oauth2/v2/auth').replace(queryParameters: {
      'client_id': client.id,
      'redirect_uri': redirect,
      'response_type': 'code',
      'scope': scope,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      'access_type': 'offline',
      'prompt': 'consent',
    });
    try {
      final got = Completer<Uri>();
      server.listen((req) async {
        final q = req.uri.queryParameters;
        if (!q.containsKey('code') && !q.containsKey('error')) {
          req.response.statusCode = 404;
          await req.response.close();
          return;
        }
        final ok = q['code'] != null && q['state'] == state;
        req.response.headers.contentType = ContentType.html;
        req.response.write('<!doctype html><meta charset="utf-8"><title>Docket</title>'
            '<body style="font-family:sans-serif;background:#111;color:#eee;display:grid;place-items:center;height:90vh">'
            '<div style="text-align:center"><h2>${ok ? 'Docket is connected to Google Drive' : 'Docket couldn\'t connect'}</h2>'
            '<p>${ok ? 'You can close this tab and go back to Docket.' : 'Go back to Docket and try again.'}</p></div>');
        await req.response.close();
        if (!got.isCompleted) got.complete(req.uri);
      });
      await openUrl(url);
      final back = await got.future.timeout(timeout, onTimeout: () => throw const SyncError('Signing in took too long. Try again.'));
      final q = back.queryParameters;
      if (q['error'] != null) throw SyncError(q['error'] == 'access_denied' ? 'Access wasn\'t given in the browser.' : 'Google said: ${q['error']}');
      if (q['state'] != state) throw const SyncError('The sign-in reply didn\'t match. Try again.');
      final tok = await _token({
        'code': q['code']!,
        'code_verifier': verifier,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
      });
      final rt = tok['refresh_token'] as String?;
      if (rt == null) throw const SyncError('Google didn\'t give Docket a lasting sign-in. Try again.');
      refreshToken = rt;
    } finally {
      await server.close(force: true);
    }
  }

  /// A current access token, refreshed when needed.
  Future<String> accessToken() async {
    if (_access != null && DateTime.now().isBefore(_expires)) return _access!;
    final rt = refreshToken;
    if (rt == null) throw const SyncError('Not signed in to Google Drive.', signIn: true);
    await _token({'refresh_token': rt, 'grant_type': 'refresh_token'});
    return _access!;
  }

  Future<Map<String, Object?>> _token(Map<String, String> fields) async {
    final body = {
      'client_id': client.id,
      if (client.secret.isNotEmpty) 'client_secret': client.secret,
      ...fields,
    };
    final req = await _http.postUrl(Uri.parse(tokenUrl));
    req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
    req.write(Uri(queryParameters: body).query);
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Map<String, Object?> j;
    try {
      j = (jsonDecode(text) as Map).cast<String, Object?>();
    } catch (_) {
      throw SyncError('Google sign-in replied with ${res.statusCode}.');
    }
    if (res.statusCode != 200) {
      final err = j['error'];
      if (err == 'invalid_grant') {
        refreshToken = null;
        throw const SyncError('The Google sign-in has run out or was removed. Connect Google Drive again.', signIn: true);
      }
      throw SyncError('Google sign-in failed: ${j['error_description'] ?? err ?? res.statusCode}');
    }
    _access = j['access_token'] as String?;
    final secs = (j['expires_in'] as num?)?.toInt() ?? 3600;
    _expires = DateTime.now().add(Duration(seconds: math.max(60, secs - 120)));
    return j;
  }

  static String _random(int n) {
    final r = math.Random.secure();
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    return List.generate(n, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

/// Docket's hidden folder in Google Drive (the "app data" folder).
class DriveBackend extends SyncBackend {
  DriveBackend(this.auth, {this.api = 'https://www.googleapis.com'});
  final DriveAuth auth;
  final String api;
  final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);

  @override
  String get label => 'Google Drive';

  Future<HttpClientResponse> _call(String method, Uri uri, {List<int>? body, String? type}) async {
    for (var attempt = 0;; attempt++) {
      final tok = await auth.accessToken();
      final req = await _http.openUrl(method, uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $tok');
      if (type != null) req.headers.set(HttpHeaders.contentTypeHeader, type);
      if (body != null) {
        req.contentLength = body.length;
        req.add(body);
      }
      final res = await req.close();
      // Busy or a hiccup: wait and try again, a few times.
      if ((res.statusCode == 429 || res.statusCode >= 500) && attempt < 4) {
        await res.drain<void>();
        await Future<void>.delayed(Duration(milliseconds: 800 * (1 << attempt)));
        continue;
      }
      if (res.statusCode == 401 && attempt == 0) {
        await res.drain<void>();
        auth._access = null;
        continue;
      }
      if (res.statusCode >= 300) {
        final text = await res.transform(utf8.decoder).join();
        var msg = '${res.statusCode}';
        try {
          final e = (jsonDecode(text) as Map)['error'];
          if (e is Map && e['message'] != null) msg = '${e['message']} ($msg)';
        } catch (_) {}
        if (res.statusCode == 403 && text.contains('accessNotConfigured')) {
          throw const SyncError('The Google Drive API isn\'t switched on for Docket\'s Google project.');
        }
        throw SyncError('Google Drive said: $msg');
      }
      return res;
    }
  }

  Future<Map<String, Object?>> _json(String method, Uri uri, {List<int>? body, String? type}) async {
    final res = await _call(method, uri, body: body, type: type);
    final text = await res.transform(utf8.decoder).join();
    if (text.trim().isEmpty) return {};
    return (jsonDecode(text) as Map).cast<String, Object?>();
  }

  @override
  Future<String?> account() async {
    final j = await _json('GET', Uri.parse('$api/drive/v3/about?fields=user(emailAddress,displayName)'));
    final u = j['user'] as Map?;
    return u?['emailAddress'] as String? ?? u?['displayName'] as String?;
  }

  @override
  Future<List<RemoteFile>> list() async {
    final out = <RemoteFile>[];
    String? page;
    do {
      final uri = Uri.parse('$api/drive/v3/files').replace(queryParameters: {
        'spaces': 'appDataFolder',
        'fields': 'nextPageToken,files(id,name,size)',
        'pageSize': '1000',
        'pageToken': ?page,
      });
      final j = await _json('GET', uri);
      for (final f in (j['files'] as List? ?? const [])) {
        final m = f as Map;
        out.add(RemoteFile(m['id'] as String, m['name'] as String, int.tryParse('${m['size'] ?? 0}') ?? 0));
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  @override
  Future<Uint8List> read(RemoteFile f) async {
    final res = await _call('GET', Uri.parse('$api/drive/v3/files/${f.id}?alt=media'));
    final b = BytesBuilder(copy: false);
    await for (final c in res) {
      b.add(c);
    }
    return b.takeBytes();
  }

  @override
  Future<void> write(String name, Uint8List bytes) async {
    final boundary = 'docket${DriveAuth._random(20).replaceAll(RegExp('[^A-Za-z0-9]'), '')}';
    final meta = jsonEncode({'name': name, 'parents': ['appDataFolder']});
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'
          '--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    await _json('POST', Uri.parse('$api/upload/drive/v3/files?uploadType=multipart&fields=id'),
        body: body.takeBytes(), type: 'multipart/related; boundary=$boundary');
  }

  @override
  Future<void> delete(RemoteFile f) async {
    final res = await _call('DELETE', Uri.parse('$api/drive/v3/files/${f.id}'));
    await res.drain<void>();
  }
}

class SyncError implements Exception {
  const SyncError(this.message, {this.signIn = false});
  final String message;

  /// Connecting again will fix it.
  final bool signIn;
  @override
  String toString() => message;
}

// ---------------------------------------------------------------- the sync itself

/// What one sync did.
class SyncResult {
  int sent = 0;
  int got = 0;
  int filesUp = 0;
  int filesDown = 0;
  String summary() {
    if (sent == 0 && got == 0) return 'Up to date';
    final parts = <String>[];
    if (sent > 0) parts.add('sent $sent change${sent == 1 ? '' : 's'}');
    if (got > 0) parts.add('got $got from your other devices');
    final s = parts.join(', ');
    return s[0].toUpperCase() + s.substring(1);
  }
}

/// Swaps changes between this device's [store] and a [SyncBackend].
class SyncEngine {
  SyncEngine(this.store, {this.chunk = 4000});
  final Store store;
  final int chunk;

  static const prefix = 'ops.';

  void _ensureTables() {
    store.db.execute('CREATE TABLE IF NOT EXISTS sync_files(name TEXT PRIMARY KEY, at INTEGER)');
  }

  /// Changes not sent yet.
  int get unsent {
    final r = store.db.select('SELECT COUNT(*) AS n FROM ops WHERE synced = 0');
    return r.first['n'] as int;
  }

  /// Forgets what was sent and fetched, so connecting to a different Google
  /// account sends everything there.
  void reset() {
    _ensureTables();
    store.db.execute('DELETE FROM sync_files');
    store.db.execute('UPDATE ops SET synced = 0');
    store.db.execute("DELETE FROM meta WHERE k = 'sync_seq'");
  }

  /// One full sync: fetch what's new, then send what's new here.
  /// [progress] gets (done, total, detail).
  Future<SyncResult> run(SyncBackend backend, {void Function(int done, int total, String detail)? progress, Future<bool> Function()? keepGoing}) async {
    _ensureTables();
    final res = SyncResult();
    progress?.call(0, 1, 'Looking at ${backend.label}');
    final files = await backend.list();
    final seen = {for (final r in store.db.select('SELECT name FROM sync_files')) r['name'] as String};
    final own = '$prefix${store.device}.';
    final incoming = files.where((f) => f.name.startsWith(prefix) && !f.name.startsWith(own) && !seen.contains(f.name)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final toSend = unsent;
    final sendFiles = (toSend / chunk).ceil();
    final total = math.max(1, incoming.length + sendFiles);
    var step = 0;

    // 1. Fetch the other devices' changes.
    for (final f in incoming) {
      if (keepGoing != null && !await keepGoing()) return res;
      progress?.call(step, total, 'Getting changes · file ${step + 1} of ${incoming.length}');
      final bytes = await backend.read(f);
      final ops = decodeOps(bytes);
      store.batch(() {
        for (final op in ops) {
          store.observe(op.hlc);
          if (store.apply(op, notify: false)) res.got++;
        }
        _markSynced(ops.map((o) => o.id));
        store.db.execute('INSERT OR IGNORE INTO sync_files(name, at) VALUES(?, ?)', [f.name, DateTime.now().millisecondsSinceEpoch]);
      }, undoable: false);
      res.filesDown++;
      step++;
    }
    if (res.got > 0) {
      store.mergeInboxes();
      store.refresh();
    }

    // 2. Send this device's changes, a file at a time.
    while (true) {
      if (keepGoing != null && !await keepGoing()) return res;
      final rows = store.db.select('SELECT id FROM ops WHERE synced = 0 ORDER BY hlc LIMIT ?', [chunk]);
      if (rows.isEmpty) break;
      progress?.call(step, math.max(total, step + 1), 'Sending changes · ${res.sent} of ${res.sent + unsent}');
      final ids = [for (final r in rows) r['id'] as String];
      final ops = store.opsById(ids);
      final seq = _nextSeq();
      final name = '$own${seq.toString().padLeft(6, '0')}.gz';
      await backend.write(name, encodeOps(ops));
      store.batch(() {
        _markSynced(ids);
        store.db.execute('INSERT OR IGNORE INTO sync_files(name, at) VALUES(?, ?)', [name, DateTime.now().millisecondsSinceEpoch]);
      }, undoable: false);
      res.sent += ops.length;
      res.filesUp++;
      step++;
    }
    progress?.call(total, total, res.summary());
    return res;
  }

  int _nextSeq() {
    final r = store.db.select("SELECT v FROM meta WHERE k = 'sync_seq'");
    final n = r.isEmpty ? 1 : (int.tryParse(r.first['v'] as String) ?? 0) + 1;
    store.db.execute("INSERT INTO meta(k, v) VALUES('sync_seq', ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v", ['$n']);
    return n;
  }

  void _markSynced(Iterable<String> ids) {
    final l = ids.toList();
    for (var i = 0; i < l.length; i += 500) {
      final part = l.sublist(i, math.min(l.length, i + 500));
      store.db.execute('UPDATE ops SET synced = 1 WHERE id IN (${List.filled(part.length, '?').join(',')})', part);
    }
  }

  static Uint8List encodeOps(List<Op> ops) {
    final text = ops.map((o) => jsonEncode(o.toJson())).join('\n');
    return Uint8List.fromList(const GZipEncoder().encode(utf8.encode(text)));
  }

  static List<Op> decodeOps(Uint8List bytes) {
    final text = utf8.decode(const GZipDecoder().decodeBytes(bytes));
    final out = <Op>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.trim().isEmpty) continue;
      try {
        out.add(Op.fromJson(jsonDecode(line) as Map));
      } catch (e) {
        AppLog.I.warn('Skipped a change that couldn\'t be read: $e');
      }
    }
    return out;
  }
}

/// Settings for sync, kept in the data folder (`sync.json`).
class SyncPrefs {
  bool enabled = false;
  String? refreshToken;
  String? account;
  String clientId = '';
  String clientSecret = '';
  int lastSync = 0;
  String lastResult = '';
  String? lastError;
  int intervalMin = 5;

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'refreshToken': ?refreshToken,
        'account': ?account,
        if (clientId.isNotEmpty) 'clientId': clientId,
        if (clientSecret.isNotEmpty) 'clientSecret': clientSecret,
        'lastSync': lastSync,
        'lastResult': lastResult,
        'lastError': ?lastError,
        'intervalMin': intervalMin,
      };

  static SyncPrefs fromJson(Map j) => SyncPrefs()
    ..enabled = j['enabled'] == true
    ..refreshToken = j['refreshToken'] as String?
    ..account = j['account'] as String?
    ..clientId = j['clientId'] as String? ?? ''
    ..clientSecret = j['clientSecret'] as String? ?? ''
    ..lastSync = (j['lastSync'] as num?)?.toInt() ?? 0
    ..lastResult = j['lastResult'] as String? ?? ''
    ..lastError = j['lastError'] as String?
    ..intervalMin = (j['intervalMin'] as num?)?.toInt() ?? 5;
}
