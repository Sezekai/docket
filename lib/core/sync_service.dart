import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'jobs.dart';
import 'log.dart';
import 'paths.dart';
import 'store.dart';
import 'sync.dart';

/// Keeps this device in step with Google Drive: soon after each change, every
/// few minutes, at start-up and when the phone app comes back to the front.
class SyncService extends ChangeNotifier {
  SyncService._();
  static final SyncService I = SyncService._();

  SyncPrefs prefs = SyncPrefs();
  bool running = false;
  int done = 0, total = 0;
  String detail = '';
  DateTime? started;
  Timer? _soon, _every;
  bool _again = false;
  Store? _store;

  /// For tests and the self-test: a folder instead of Google Drive.
  SyncBackend? backendOverride;

  String get _file => p.join(AppPaths.I.data, 'sync.json');

  GoogleClient? get client => GoogleClient.current(id: prefs.clientId, secret: prefs.clientSecret);

  bool get connected => backendOverride != null || (prefs.enabled && prefs.refreshToken != null);

  void load() {
    try {
      final f = File(_file);
      if (f.existsSync()) prefs = SyncPrefs.fromJson(jsonDecode(f.readAsStringSync()) as Map);
    } catch (e) {
      AppLog.I.warn('Sync settings couldn\'t be read: $e');
    }
  }

  void save() {
    try {
      final f = File(_file);
      final tmp = File('$_file.tmp');
      tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(prefs.toJson()));
      if (f.existsSync()) f.deleteSync();
      tmp.renameSync(_file);
    } catch (e) {
      AppLog.I.warn('Sync settings couldn\'t be saved: $e');
    }
    notifyListeners();
  }

  /// Starts watching for changes. Call once at start-up.
  void start(Store store) {
    _store = store;
    store.addListener(_changed);
    _every?.cancel();
    _every = Timer.periodic(Duration(minutes: prefs.intervalMin.clamp(1, 60)), (_) => syncNow());
    if (connected) Timer(const Duration(seconds: 3), syncNow);
  }

  /// For the phone's background sync: no timers, just one sync.
  Future<void> runOnce(Store store) async {
    _store = store;
    await syncNow();
  }

  void _changed() {
    if (!connected || running) return;
    final s = _store;
    if (s == null) return;
    // Send changes a few seconds after the last one, not after every keypress.
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 8), () {
      if (SyncEngine(s).unsent > 0) syncNow();
    });
  }

  SyncBackend _backend() {
    final o = backendOverride;
    if (o != null) return o;
    final c = client;
    if (c == null) throw const SyncError('Docket\'s Google sign-in details are missing. Add them in Settings → Sync.');
    return DriveBackend(DriveAuth(c, refreshToken: prefs.refreshToken));
  }

  /// Connects to Google Drive: signs in in the browser, then syncs.
  Future<void> connect() async {
    final c = client;
    if (c == null) throw const SyncError('Add Docket\'s Google client ID first (see the steps under it).');
    final auth = DriveAuth(c);
    await auth.signIn((url) async {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw const SyncError('The browser couldn\'t be opened.');
      }
    });
    final drive = DriveBackend(auth);
    String? who;
    try {
      who = await drive.account();
    } catch (_) {}
    // A different account than before: send everything to the new one.
    if (prefs.account != null && who != null && prefs.account != who && _store != null) {
      SyncEngine(_store!).reset();
    }
    prefs
      ..enabled = true
      ..refreshToken = auth.refreshToken
      ..account = who
      ..lastError = null;
    save();
    syncNow(manual: true);
  }

  void disconnect() {
    prefs
      ..enabled = false
      ..refreshToken = null
      ..lastError = null;
    save();
  }

  /// Syncs now (or straight after the one already running).
  Future<void> syncNow({bool manual = false}) async {
    final s = _store;
    if (s == null || !connected) return;
    if (running) {
      _again = true;
      return;
    }
    running = true;
    done = 0;
    total = 0;
    detail = 'Starting';
    started = DateTime.now();
    notifyListeners();

    Future<String?> work(Job? job) async {
      try {
        final r = await SyncEngine(s).run(_backend(), progress: (d, t, what) {
          done = d;
          total = t;
          detail = what;
          job?.progress(d, total: t, detail: what);
          notifyListeners();
        }, keepGoing: job == null ? null : () => job.checkpoint());
        prefs
          ..lastSync = DateTime.now().millisecondsSinceEpoch
          ..lastResult = r.summary()
          ..lastError = null;
        if (r.sent + r.got > 0) AppLog.I.info('Sync: ${r.summary()}');
        return 'Sync: ${r.summary()}';
      } on SyncError catch (e) {
        prefs.lastError = e.message;
        if (e.signIn) prefs.refreshToken = null;
        AppLog.I.warn('Sync: ${e.message}');
        if (job != null) rethrow;
        return null;
      } on SocketException catch (_) {
        // Offline: try again next time.
        prefs.lastError = 'No internet connection. Docket will try again.';
        if (job != null) throw const SyncError('No internet connection.');
        return null;
      } catch (e, st) {
        prefs.lastError = '$e';
        AppLog.I.error('Sync failed', e, st);
        if (job != null) rethrow;
        return null;
      } finally {
        running = false;
        save();
        if (_again) {
          _again = false;
          Timer(const Duration(seconds: 1), syncNow);
        }
      }
    }

    if (manual) {
      final c = Completer<void>();
      Jobs.I.add(Job('Syncing with Google Drive', (j) async {
        try {
          return await work(j);
        } finally {
          c.complete();
        }
      }));
      await c.future;
    } else {
      await work(null);
    }
  }

  /// "Synced 3 min ago" and so on.
  String status() {
    if (!connected) return 'Sync is off';
    if (running) return 'Syncing';
    if (prefs.lastError != null) return 'Sync problem';
    if (prefs.lastSync == 0) return 'Not synced yet';
    final ago = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(prefs.lastSync));
    if (ago.inSeconds < 60) return 'Synced just now';
    if (ago.inMinutes < 60) return 'Synced ${ago.inMinutes} min ago';
    if (ago.inHours < 24) return 'Synced ${ago.inHours} h ago';
    return 'Synced ${ago.inDays} d ago';
  }

  double? get fraction => total <= 0 ? null : (done / total).clamp(0.0, 1.0);

  Duration get elapsed => started == null ? Duration.zero : DateTime.now().difference(started!);

  Duration? get timeLeft {
    if (total <= 0 || done <= 0) return null;
    return Duration(milliseconds: (elapsed.inMilliseconds / done * (total - done)).round());
  }
}
