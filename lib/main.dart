// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tray_manager/legacy.dart' as tray;
import 'package:window_manager/window_manager.dart';
import 'package:workmanager/workmanager.dart' as wm;

import 'core/backup.dart';
import 'core/dates.dart';
import 'core/filterq.dart';
import 'core/jobs.dart';
import 'core/log.dart';
import 'core/paths.dart';
import 'core/platform.dart';
import 'core/samples.dart';
import 'core/settings.dart';
import 'core/store.dart';
import 'core/sync.dart';
import 'core/sync_service.dart';
import 'core/app_updater.dart';
import 'core/win_screen.dart';
import 'ui/app.dart';
import 'ui/app_icon.dart';
import 'ui/common.dart' show toggleDone, openSyncSettings;
import 'ui/update_ui.dart';
import 'ui/settings_page.dart' show settingsSection;
import 'ui/widgets.dart' show logoColours, AppDialog, Btn, ts;
import 'ui/look.dart';
import 'ui/pickers.dart' show pickDue, pickLabels, pickDay;
import 'ui/task_detail.dart' show showTaskPopup;
import 'ui/look_page.dart';
import 'ui/contracts_page.dart';
import 'ui/history_page.dart';
import 'ui/phone.dart';
import 'ui/phone_alerts.dart';
import 'ui/quick_add.dart';
import 'ui/reminders.dart';
import 'ui/tasks_page.dart' show UpcomingViewTest;

const appVersion = String.fromEnvironment('DOCKET_VERSION', defaultValue: 'dev');
const _instancePort = 47652;
final GlobalKey _shotKey = GlobalKey();
bool quitting = false;

Future<void> main(List<String> args) async {
  final selftest = args.contains('--selftest') || Platform.environment['DOCKET_SELFTEST'] == '1';
  final startHidden = args.contains('--tray');
  // "Docket.exe --quit" asks the copy that's running to close properly (Tether
  // uses it before an update), and never opens a window itself.
  final quitOther = args.contains('--quit');
  final updateTest = args.contains('--selftest-update');
  WidgetsFlutterBinding.ensureInitialized();

  // One window only: a second start brings the first one forward.
  ServerSocket? instance;
  if (!selftest && isDesktop) {
    try {
      instance = await ServerSocket.bind(InternetAddress.loopbackIPv4, _instancePort);
    } catch (_) {
      try {
        final s = await Socket.connect(InternetAddress.loopbackIPv4, _instancePort, timeout: const Duration(seconds: 2));
        s.add(utf8.encode(quitOther ? 'quit' : 'show'));
        await s.flush();
        await s.close();
      } catch (_) {}
      exit(0);
    }
    if (quitOther) {
      await instance.close();
      exit(0); // Nothing was running.
    }
  }

  if (Platform.isAndroid) {
    // The phone: tasks and settings in the app's own storage; attachments in
    // its folder on the phone's storage.
    final data = await getApplicationSupportDirectory();
    final ext = await getExternalStorageDirectory();
    AppPaths.I = AppPaths.phone(data.path, ext?.path ?? data.path);
  } else {
    AppPaths.I = AppPaths.resolve();
  }
  AppLog.I.init(AppPaths.I.logs);
  // Updates from inside the app. (--selftest-update: the end-to-end update test
  // in GitHub Actions, which pretends to be older and uses a local "GitHub".)
  final env = Platform.environment;
  AppUpdater.setUp(UpdateConfig(
    appName: 'Docket',
    repo: 'Sezekai/docket',
    current: updateTest ? (env['DOCKET_PRETEND_VERSION'] ?? '0.0.1') : appVersion,
    log: (m, {warn = false}) => warn ? AppLog.I.warn(m) : AppLog.I.info(m),
  ));
  if (updateTest) AppUpdater.I.api = env['DOCKET_UPDATE_API'] ?? '';
  if (args.contains('--selftest-update-done')) {
    // Started by apply-update.ps1 after the update test: report and stop.
    final f = File(p.join(AppPaths.I.logs, 'update-selftest.txt'));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync('UPDATED $appVersion ${Platform.resolvedExecutable}\n');
    exit(0);
  }
  if (updateTest) await _runUpdateSelftest();
  AppLog.I.info('Docket $appVersion starting. Data: ${AppPaths.I.data} · Attachments: ${AppPaths.I.attachments}');
  _finishDataMove();
  FlutterError.onError = (d) {
    AppLog.I.error('Interface error', d.exception, d.stack);
    AppLog.I.writeCrash('drawing the interface', d.exception, d.stack);
  };
  ui.PlatformDispatcher.instance.onError = (e, st) {
    AppLog.I.error('Unexpected error', e, st);
    AppLog.I.writeCrash('running', e, st);
    return true;
  };

  Settings.I.load();
  Look.I.load();
  // Say "Updated to …" (or why an update didn't finish) once the window is up.
  final lastVersion = Settings.I.lastVersion;
  if (!selftest && appVersion != 'dev' && lastVersion != appVersion) {
    Settings.I.lastVersion = appVersion;
    Settings.I.save();
  }

  // Safe mode after two unclean exits in a row: reminders and the tray stay off.
  final marker = File(p.join(AppPaths.I.data, 'running.marker'));
  var unclean = 0;
  if (marker.existsSync()) unclean = (int.tryParse(marker.readAsStringSync().trim()) ?? 0) + 1;
  marker.writeAsStringSync('$unclean');
  final safeMode = unclean >= 2 && !selftest;
  if (unclean >= 1) AppLog.I.warn('Docket didn\'t close properly last time.');
  if (safeMode) {
    AppLog.I.warn('Docket didn\'t close properly twice in a row, so the tray icon and pop-up reminders are off for this run. '
        'They come back next time Docket starts after closing normally.');
  }

  Store.I = Store.open(AppPaths.I.db);
  Store.I.weekStart = Settings.I.weekStart;
  Store.I.dailyBackup(AppPaths.I.backups);
  // Sync with Google Drive (DOCKET_SYNC_DIR: a plain folder instead, for tests).
  SyncService.I.load();
  final syncDir = Platform.environment['DOCKET_SYNC_DIR'];
  if (syncDir != null && syncDir.isNotEmpty) SyncService.I.backendOverride = FolderBackend(syncDir);
  if (!selftest || SyncService.I.backendOverride != null) SyncService.I.start(Store.I);
  if (!AppPaths.I.ensureAttachments()) {
    AppLog.I.warn('The attachments folder ${AppPaths.I.attachments} can\'t be reached. Is its drive connected? Attachments can\'t be added until it is.');
  }
  if (selftest) {
    addSamples(Store.I);
    // Screenshots in other looks: DOCKET_SHOT_FONT=15, DOCKET_SHOT_ACCENT="Violet → Blue".
    final font = double.tryParse(Platform.environment['DOCKET_SHOT_FONT'] ?? '');
    if (font != null) Look.I.cur.fontSize = font;
    final acc = accentPresets[Platform.environment['DOCKET_SHOT_ACCENT'] ?? ''];
    if (acc != null) Look.I.cur.accent = [...acc];
    // A whole theme file, and logo colours, for mock-ups.
    final themeFile = Platform.environment['DOCKET_SHOT_THEME'];
    if (themeFile != null && File(themeFile).existsSync()) {
      Look.I.cur = ThemeSpec.fromJson(jsonDecode(File(themeFile).readAsStringSync()) as Map)..fontSize = font ?? 13;
    }
    final logo = Platform.environment['DOCKET_SHOT_LOGO'];
    if (logo != null) logoColours = [for (final h in logo.split(',')) hexColor(h.trim())];
  }
  Nav.I.list = Settings.I.home;

  if (isPhone && !Platform.isAndroid) {
    // The phone app on a computer (for tests): a phone-shaped window.
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
        WindowOptions(size: Size(double.tryParse(Platform.environment['DOCKET_PHONE_W'] ?? '') ?? 412, double.tryParse(Platform.environment['DOCKET_PHONE_H'] ?? '') ?? 892), title: 'Docket (phone)', backgroundColor: Look.I.t.ground), () async {
      await windowManager.show();
    });
  }
  if (isDesktop) {
    await windowManager.ensureInitialized();
    final ws = Settings.I.windowState;
    final shotW = double.tryParse(Platform.environment['DOCKET_SHOT_WIDTH'] ?? '');
    final opts = WindowOptions(
      size: selftest ? Size(shotW ?? 1440, (shotW ?? 1440) * 0.6) : Size((ws['w'] as num?)?.toDouble() ?? 1440, (ws['h'] as num?)?.toDouble() ?? 900),
      minimumSize: const Size(1100, 680),
      center: ws['x'] == null || selftest,
      title: 'Docket',
      titleBarStyle: TitleBarStyle.hidden,
      backgroundColor: Look.I.t.ground,
    );
    await windowManager.waitUntilReadyToShow(opts, () async {
      if (!selftest && ws['x'] != null) {
        await windowManager.setPosition(Offset((ws['x'] as num).toDouble(), (ws['y'] as num).toDouble()));
      }
      if (startHidden && !selftest) return;
      await windowManager.show();
      if (!selftest && ws['max'] == true) await windowManager.maximize();
      await windowManager.focus();
    });
    windowManager.addListener(_WindowKeeper(marker));
    await windowManager.setPreventClose(true);
    if (!safeMode && !selftest) await _setupTray();
  }

  quitDocket = () {
    quitting = true;
    windowManager.close();
  };
  instance?.listen((s) {
    final said = <int>[];
    s.listen(said.addAll, onDone: () async {
      if (utf8.decode(said, allowMalformed: true).trim() == 'quit') {
        AppLog.I.info('Asked to close by another program (docket.exe --quit).');
        quitDocket?.call();
        return;
      }
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    });
  });

  runApp(RepaintBoundary(key: _shotKey, child: ExcludeSemantics(child: isPhone ? const PhoneApp() : const DocketApp())));

  WidgetsBinding.instance.addPostFrameCallback((_) async {
    if (selftest) {
      await (isPhone ? _runPhoneSelftest() : _runSelftest());
      return;
    }
    checkForUpdateSoon();
    Timer(const Duration(seconds: 3), () => reportUpdateOnStart(lastVersion: lastVersion, result: null));
    // Tidy up after an update a minute in, once apply-update.ps1 has surely finished.
    if (Platform.isWindows) {
      Timer(const Duration(seconds: 60), () {
        final r = AppUpdater.I.finishOnStart();
        if (r != null && !r.ok) reportUpdateOnStart(lastVersion: '', result: r);
      });
    }
    if (isPhone) {
      await _startPhone();
      return;
    }
    openSyncSettings = () {
      settingsSection.value = 'sync';
      Nav.I.go(PageId.settings);
    };
    if (!safeMode) unawaited(Reminders.I.start());
    AppIcon.I.start();
    Timer.periodic(const Duration(minutes: 30), (_) => Store.I.dailyBackup(AppPaths.I.backups));
    Timer.periodic(const Duration(seconds: 60), (_) {
      final j = Jobs.I.current;
      AppLog.I.fileOnly('Heartbeat · memory ${ProcessInfo.currentRss ~/ (1024 * 1024)} MB${j == null ? ' · idle' : ' · ${j.name}'} · ${Nav.I.screenName}');
    });
  });
}

class _TrayHandler with tray.TrayListener {
  @override
  void onTrayIconMouseDown() => _showWindow();
  @override
  void onTrayIconRightMouseDown() => tray.trayManager.popUpContextMenu();
}

Future<void> _showWindow() async {
  await windowManager.show();
  if (await windowManager.isMinimized()) await windowManager.restore();
  await windowManager.focus();
}

Future<void> _setupTray() async {
  try {
    await tray.trayManager.setIcon(Platform.isWindows ? 'assets/tray.ico' : 'assets/icon.png');
    await tray.trayManager.setToolTip('Docket');
    await tray.trayManager.setContextMenu(tray.Menu(items: [
      tray.MenuItem(label: 'Open Docket', onClick: (_) => _showWindow()),
      tray.MenuItem(label: 'Quick add a task', onClick: (_) async {
        await _showWindow();
        final ctx = navKey.currentContext;
        if (ctx != null && ctx.mounted) await showQuickAdd(ctx);
      }),
      tray.MenuItem.separator(),
      tray.MenuItem(label: 'Quit Docket', onClick: (_) => quitDocket?.call()),
    ]));
    tray.trayManager.addListener(_TrayHandler());
    AppIcon.I.trayReady = true;
  } catch (e) {
    AppLog.I.warn('The tray icon couldn\'t be set up: $e');
  }
}

class _WindowKeeper with WindowListener {
  _WindowKeeper(this.marker);
  final File marker;
  Timer? _save;

  void _remember() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), () async {
      final max = await windowManager.isMaximized();
      final ws = Settings.I.windowState;
      ws['max'] = max;
      if (!max && !await windowManager.isFullScreen()) {
        final b = await windowManager.getBounds();
        ws['x'] = b.left;
        ws['y'] = b.top;
        ws['w'] = b.width;
        ws['h'] = b.height;
      }
      Settings.I.save();
    });
  }

  @override
  void onWindowResized() => _remember();
  @override
  void onWindowMoved() => _remember();
  @override
  void onWindowMaximize() => _remember();
  @override
  void onWindowUnmaximize() => _remember();

  bool _closing = false;

  @override
  void onWindowClose() async {
    // Closing keeps Docket in the tray (so reminders still pop up), unless set to quit.
    if (Settings.I.closeToTray && !quitting && Platform.isWindows) {
      await windowManager.hide();
      return;
    }
    if (_closing) return;
    _closing = true;
    try {
      await windowManager.hide();
    } catch (_) {}
    Reminders.I.stop();
    Jobs.I.stop();
    // "When I quit Docket": put the downloaded update in place now. Docket quits
    // either way; the updater writes a failed install to the log.
    if (installOnQuit) {
      if (AppUpdater.I.ready) {
        await AppUpdater.I.install(restart: false);
      } else {
        AppLog.I.warn('The update chosen for "When I quit Docket" wasn\'t installed: it isn\'t ready any more (${AppUpdater.I.error ?? 'a newer version came out'}).');
      }
    }
    try {
      Store.I.close();
    } catch (_) {}
    try {
      marker.deleteSync();
    } catch (_) {}
    AppLog.I.info('Closed');
    await AppLog.I.flush();
    try {
      await tray.trayManager.destroy();
    } catch (_) {}
    WinScreen.terminate(0);
  }
}

/// After "Move…" of the data folder: the new place is in use, so the old copy goes.
void _finishDataMove() {
  try {
    final base = Platform.environment['LOCALAPPDATA'];
    if (base == null) return;
    final pointer = File(AppPaths.pointerFileFor(p.join(base, 'Docket')));
    if (!pointer.existsSync()) return;
    final m = jsonDecode(pointer.readAsStringSync()) as Map;
    final old = m['old'] as String?;
    if (old == null || old == AppPaths.I.data) return;
    if (!File(p.join(AppPaths.I.data, 'docket.db')).existsSync()) return;
    for (final name in ['docket.db', 'docket.db-wal', 'docket.db-shm', 'settings.json', 'appearance.json']) {
      final f = File(p.join(old, name));
      if (f.existsSync()) f.deleteSync();
    }
    for (final d in ['logs', 'backups', 'fonts']) {
      final dir = Directory(p.join(old, d));
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
    m.remove('old');
    pointer.writeAsStringSync(jsonEncode(m));
    AppLog.I.info('Finished moving the data folder to ${AppPaths.I.data}');
  } catch (e) {
    AppLog.I.warn('Couldn\'t tidy up after moving the data folder: $e');
  }
}

// ---------------- self-test (CI) ----------------

Future<void> _screenshot(String name) async {
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await WidgetsBinding.instance.endOfFrame;
  try {
    final b = _shotKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) return;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return;
    final suffix = Platform.environment['DOCKET_SHOT_WIDTH'] ?? '';
    File(p.join(AppPaths.I.logs, 'selftest-$name${suffix.isEmpty ? '' : '-$suffix'}.png')).writeAsBytesSync(data.buffer.asUint8List());
  } catch (e) {
    AppLog.I.warn('Screenshot $name failed: $e');
  }
}

Future<void> _runSelftest() async {
  var ok = true;
  final out = StringBuffer();
  void check(bool c, String what) {
    out.writeln('${c ? 'OK  ' : 'FAIL'} $what');
    if (!c) ok = false;
  }

  final s = Store.I;
  try {
    check(parseDue('every last friday') != null, 'dates: "every last friday" is understood');
    check(s.tasks.length >= 14, 'sample tasks made (${s.tasks.length})');
    final plants = s.tasks.firstWhere((t) => t.title == 'Water the plants');
    check(!plants.done && s.completionsOf(plants.id).where((o) => o.kind == 'complete').length == 2, 'a repeating task keeps its completions');
    final urgent = FilterQuery.parse('(today | overdue) & (p1 | p2)').run(s);
    check(urgent.first.$2.isNotEmpty, 'filters run (${urgent.first.$2.length} urgent)');
    check(s.historyCount() > 20, 'history recorded (${s.historyCount()} changes)');
    final before = s.task(plants.id)!.due!.date;
    s.complete(s.task(plants.id)!);
    check(s.task(plants.id)!.due!.date.isAfter(before), 'completing a repeating task moves it on');
    s.undo();
    check(s.task(plants.id)!.due!.date == before, 'undo puts it back');

    // Backup round trip.
    final job = Job('test', (_) async => null);
    final path = p.join(AppPaths.I.root, 'selftest-backup.docket.zip');
    final outFile = await exportBackup(s, path, job);
    check(File(outFile).existsSync(), 'a backup can be exported');
    final again = await importBackup(s, outFile, job);
    check(again.startsWith('0 new'), 'importing the same backup adds nothing ($again)');

    // Every screen, with screenshots.
    final nav = Nav.I;
    nav.openList('today');
    await _screenshot('today');
    Settings.I.view('today').layout = 'grid';
    nav.changed();
    await _screenshot('today-grid');
    Settings.I.view('today').layout = 'board';
    nav.changed();
    await _screenshot('today-board');
    Settings.I.view('today').layout = 'list';
    nav.changed();
    final home = s.projects.firstWhere((x) => x.name == 'Home');
    nav.openList('project:${home.id}');
    await _screenshot('project-list');
    final flights = s.tasks.firstWhere((t) => t.title == 'Book flights');
    nav.openList('project:${flights.project}');
    nav.openTask(flights.id);
    await _screenshot('task-detail');
    final deep = s.tasks.firstWhere((t) => t.title == 'Window or aisle?');
    nav.openTask(deep.id);
    await _screenshot('task-subsub');
    nav.closeTask();
    unawaited(showTaskPopup(navKey.currentContext!, flights.id));
    await _screenshot('task-popup');
    navKey.currentState!.pop();
    nav.openList('all');
    await _screenshot('all-tasks');
    nav.openList('inbox');
    nav.openTask(s.openTasks.firstWhere((t) => t.project == s.inbox.id).id);
    await _screenshot('inbox-open');
    nav.openTask(plants.id);
    await _screenshot('task-repeating');
    nav.closeTask();
    final work = s.projects.firstWhere((x) => x.name == 'Work');
    nav.openList('project:${work.id}');
    await _screenshot('project-board');
    Settings.I.view('project:${home.id}').layout = 'grid';
    nav.openList('project:${home.id}');
    await _screenshot('project-grid');
    nav.openList('upcoming');
    await _screenshot('upcoming');
    UpcomingViewTest.move(1);
    await _screenshot('upcoming-next-week');
    UpcomingViewTest.scrollTop();
    await _screenshot('upcoming-back');
    nav.openList('filter:${s.filters.firstWhere((f) => f.name == 'Urgent').id}');
    await _screenshot('filter');
    Settings.I.calMode = 'week';
    nav.go(PageId.calendar);
    await _screenshot('calendar-week');
    Settings.I.calMode = 'month';
    Settings.I.save();
    await _screenshot('calendar-month');
    nav.go(PageId.payments);
    await _screenshot('payments');
    nav.go(PageId.history);
    await _screenshot('history');
    nav.go(PageId.stats);
    await _screenshot('progress');
    // Sync to a folder and back (when DOCKET_SYNC_DIR is set, as in CI).
    final sb = SyncService.I.backendOverride;
    if (sb != null) {
      await SyncService.I.syncNow();
      final files = await sb.list();
      check(files.any((f) => f.name.startsWith('ops.${Store.I.device}.')), 'sync sent this device\'s changes');
      check(SyncEngine(Store.I).unsent == 0, 'nothing left unsent after syncing');
    }
    nav.go(PageId.settings);
    await _screenshot('settings');
    settingsSection.value = 'sync';
    await _screenshot('settings-sync');
    settingsSection.value = 'about';
    // The update box part-way through a download.
    // ignore: invalid_use_of_visible_for_testing_member
    AppUpdater.I.showForScreenshot(Release(version: '9.9.9', page: '', notes: '', asset: 'Docket-v9.9.9-windows.zip', size: 23 * 1048576), done: 9 * 1048576);
    await _screenshot('settings-update');
    // ignore: invalid_use_of_visible_for_testing_member
    AppUpdater.I.resetForScreenshot();
    settingsSection.value = 'general';
    nav.go(PageId.look);
    await _screenshot('look');
    nav.go(PageId.tasks);
    nav.openList('today');
    final ctx = navKey.currentContext;
    if (ctx != null && ctx.mounted) {
      unawaited(showQuickAdd(ctx));
      await _screenshot('quick-add');
    }
    nav.toggle('keys');
    await _screenshot('keys');
    nav.toggle('keys');
    check(AppLog.I.errorCount == 0, 'no errors while drawing every screen (${AppLog.I.errorCount})');
    check(Day.today().toString().length == 10, 'today is $appVersion ${Day.today()}');
  } catch (e, stack) {
    check(false, 'self-test crashed: $e');
    AppLog.I.error('Self-test crashed', e, stack);
  }
  final report = '${ok ? 'SELFTEST PASSED' : 'SELFTEST FAILED'}\n$out\n--- log ---\n${AppLog.I.lines.join('\n')}';
  File(p.join(AppPaths.I.logs, 'selftest.txt')).writeAsStringSync(report);
  await AppLog.I.flush();
  try {
    Store.I.close();
  } catch (_) {}
  exit(ok ? 0 : 1);
}


// ---------------------------------------------------------------- the phone

String get _beatFile => p.join(AppPaths.I.data, 'foreground.beat');

Future<void> _startPhone() async {
  phoneVersion = () => appVersion;
  phoneRemindersChanged = PhoneAlerts.changed;
  PhoneAlerts.onOpen = (id) {
    final ctx = navKey.currentContext;
    if (ctx != null && ctx.mounted && Store.I.task(id) != null) openPhoneTask(ctx, id);
  };
  DayTicker.start();
  // While Docket is on screen, the background sync leaves the database alone.
  void beat() {
    try {
      File(_beatFile).writeAsStringSync('${DateTime.now().millisecondsSinceEpoch}');
    } catch (_) {}
  }

  beat();
  Timer.periodic(const Duration(seconds: 30), (_) => beat());
  if (Platform.isAndroid) {
    await PhoneAlerts.init(askPermission: true);
    PhoneAlerts.watch(Store.I);
    unawaited(PhoneAlerts.reschedule());
    try {
      await wm.Workmanager().initialize(docketBackground);
      await wm.Workmanager().registerPeriodicTask('docket-sync', 'sync',
          frequency: const Duration(minutes: 15),
          constraints: wm.Constraints(networkType: wm.NetworkType.connected),
          existingWorkPolicy: wm.ExistingPeriodicWorkPolicy.keep);
    } catch (e) {
      AppLog.I.warn('Background sync couldn\'t be set up: $e');
    }
  }
}

/// Every 15 minutes Android wakes Docket briefly, even when it's closed: it
/// syncs with Google Drive and sets the reminders again, so tasks added on the
/// PC remind you on the phone too.
@pragma('vm:entry-point')
void docketBackground() {
  wm.Workmanager().executeTask((task, input) async {
    try {
      ui.DartPluginRegistrant.ensureInitialized();
      final data = await getApplicationSupportDirectory();
      final ext = await getExternalStorageDirectory();
      AppPaths.I = AppPaths.phone(data.path, ext?.path ?? data.path);
      AppLog.I.init(AppPaths.I.logs);
      final beat = File(_beatFile);
      if (beat.existsSync()) {
        final at = int.tryParse(beat.readAsStringSync().trim()) ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - at < 90 * 1000) return true; // Docket is open: it syncs itself.
      }
      Settings.I.load();
      Store.I = Store.open(AppPaths.I.db);
      Store.I.weekStart = Settings.I.weekStart;
      try {
        SyncService.I.load();
        if (SyncService.I.connected) await SyncService.I.runOnce(Store.I);
        await PhoneAlerts.init();
        await PhoneAlerts.reschedule();
      } finally {
        Store.I.close();
      }
    } catch (e, st) {
      AppLog.I.error('Background sync failed', e, st);
    }
    return true;
  });
}

Future<void> _runPhoneSelftest() async {
  var ok = true;
  final out = StringBuffer();
  void check(bool c, String what) {
    out.writeln('${c ? 'OK  ' : 'FAIL'} $what');
    if (!c) ok = false;
  }

  try {
    await Future<void>.delayed(const Duration(seconds: 1));
    final ctx = navKey.currentContext!;
    await _screenshot('phone-today');
    PhoneHomeState.live!.go(1);
    await _screenshot('phone-upcoming');
    PhoneHomeState.live!.go(2);
    await _screenshot('phone-browse');
    PhoneHomeState.live!.go(0);
    final work = Store.I.projects.firstWhere((p) => p.name == 'Work');
    openPhoneList(ctx, 'project:${work.id}');
    await _screenshot('phone-project');
    navKey.currentState!.pop();
    final rep = Store.I.openTasks.firstWhere((t) => t.due?.recurring ?? false);
    openPhoneTask(ctx, rep.id);
    await _screenshot('phone-task');
    navKey.currentState!.pop();
    unawaited(phoneAdd(ctx, day: Day.today()));
    await _screenshot('phone-add');
    // The pickers, from the add sheet, without and with the keyboard up.
    for (final kb in [0.0, 300.0]) {
      fakeKeyboard.value = kb;
      final tag = kb > 0 ? '-kb' : '';
      await _screenshot('phone-add$tag');
      unawaited(pickDue(navKey.currentContext!, null));
      await _screenshot('phone-due$tag');
      navKey.currentState!.pop();
      unawaited(pickLabels(navKey.currentContext!, const []));
      await _screenshot('phone-labels$tag');
      navKey.currentState!.pop();
      unawaited(pickDay(navKey.currentContext!, null));
      await _screenshot('phone-deadline$tag');
      navKey.currentState!.pop();
    }
    fakeKeyboard.value = 0;
    navKey.currentState!.pop();
    // Completing from the list.
    final t = Store.I.openTasks.firstWhere((t) => !(t.due?.recurring ?? false));
    toggleDone(t);
    check(Store.I.task(t.id)!.done, 'a task can be completed on the phone');
    final sb = SyncService.I.backendOverride;
    if (sb != null) {
      await SyncService.I.syncNow();
      check(SyncEngine(Store.I).unsent == 0, 'the phone sent its changes');
    }
    PhoneHomeState.live!.go(4);
    await _screenshot('phone-settings');
    // Each Settings page, and each part of Appearance.
    openPhoneSyncSettings(navKey.currentContext!);
    await _screenshot('phone-settings-sync');
    navKey.currentState!.pop();
    for (final (id, title) in [('themes', 'Themes'), ('colours', 'Colours'), ('font', 'Font'), ('shape', 'Shape')]) {
      openSettingsPage(navKey.currentContext!, title, (_) => [LookPage(embedded: true, part: id)]);
      await _screenshot('phone-look-$id');
      navKey.currentState!.pop();
    }
    // A dialog with long buttons at a large text size: they wrap instead of running off.
    unawaited(showDialog<void>(
        context: navKey.currentContext!,
        builder: (c) => AppDialog(
              title: 'Update to Docket 9.9.9?',
              body: Text('It downloads from GitHub (22.9 MB), then Android\'s installer opens: press Install.', style: ts(c: Look.I.t.sec)),
              actions: [Btn('Cancel', onTap: () {}), Btn.primary('Download 22.9 MB', icon: Icons.download, onTap: () {})],
            )));
    await _screenshot('phone-dialog');
    navKey.currentState!.pop();
    openSettingsPage(navKey.currentContext!, 'About', (_) => [const SettingsCard([UpdateBox()])]);
    // ignore: invalid_use_of_visible_for_testing_member
    AppUpdater.I.showForScreenshot(Release(version: '9.9.9', page: '', notes: '', asset: 'Docket-v9.9.9-android.apk', size: 24 * 1048576), done: 15 * 1048576);
    await _screenshot('phone-settings-update');
    // ignore: invalid_use_of_visible_for_testing_member
    AppUpdater.I.resetForScreenshot();
    navKey.currentState!.pop();
    PhoneHomeState.live!.go(0);
    for (final (name, page) in [('history', const HistoryPage()), ('payments', const ContractsPage()), ('look', const LookPage())]) {
      navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => Scaffold(backgroundColor: Look.I.t.ground, body: SafeArea(child: page))));
      await _screenshot('phone-$name');
      navKey.currentState!.pop();
    }
    Store.I.reload();
    check(Store.I.task(t.id)!.done, 'reading back from the disk keeps everything');
  } catch (e, st) {
    ok = false;
    out.writeln('FAIL crashed: $e\n$st');
  }
  File(p.join(AppPaths.I.logs, 'selftest.txt')).writeAsStringSync('${ok ? 'SELFTEST PASSED' : 'SELFTEST FAILED'}\n$out');
  exit(ok ? 0 : 1);
}


/// The end-to-end update test (GitHub Actions): pretends to be an old version,
/// finds the "new" release on a local server, downloads, checks and installs it,
/// and restarts into it with --selftest-update-done. The workflow then checks
/// the App folder holds the new version.
Future<void> _runUpdateSelftest() async {
  final u = AppUpdater.I;
  void say(String m) => AppLog.I.info('Update test: $m');
  say('this copy pretends to be ${u.cfg.current}; asking ${u.api}');
  await u.check();
  if (!u.available) {
    say('FAILED: no newer version found (${u.checkError ?? u.latest?.version})');
    await AppLog.I.flush();
    exit(2);
  }
  final ok = await u.download(onProgress: (d, t) {});
  if (!ok) {
    say('FAILED: ${u.error}');
    await AppLog.I.flush();
    exit(3);
  }
  say('downloaded ${u.received} bytes in ${u.elapsed.inMilliseconds} ms; installing');
  if (!await u.install(restart: true, restartArgs: '--selftest-update-done')) {
    say('FAILED: ${u.error}');
    await AppLog.I.flush();
    exit(4);
  }
  await AppLog.I.flush();
  exit(0);
}
