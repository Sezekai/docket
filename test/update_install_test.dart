import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:docket/core/app_updater.dart';
import 'package:docket/core/jobs.dart';
import 'package:docket/ui/app.dart' show navKey;
import 'package:docket/ui/update_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// "Quit only if the install started" (app-standards UPDATES.md).
void main() {
  late Directory root;
  late AppUpdater u;
  final logged = <String>[];

  setUp(() async {
    Jobs.I; // its timer starts here, outside the test's fake clock
    logged.clear();
    root = Directory.systemTemp.createTempSync('updq');
    final app = p.join(root.path, 'App');
    Directory(app).createSync();
    File(p.join(app, 'app-info.json')).writeAsStringSync('{"version":"1.4.6"}');
    u = AppUpdater.setUp(UpdateConfig(appName: 'Docket', repo: 'r', current: '1.4.6', log: (m, {warn = false}) => logged.add(m)))..testAppFolder = app;
  });
  tearDown(() {
    quitDocket = null;
    root.deleteSync(recursive: true);
  });

  /// Really downloads and unpacks a release from a local stand-in for GitHub.
  Future<void> download() => HttpOverrides.runZoned(() async {
        final a = Archive()
          ..addFile(ArchiveFile.string('Docket/App/app-info.json', '{"version":"1.5.0"}'))
          ..addFile(ArchiveFile.string('Docket/App/apply-update.ps1', '# script'))
          ..addFile(ArchiveFile.string('Docket/App/${u.exeName}', 'program'));
        final zip = ZipEncoder().encode(a);
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final base = 'http://127.0.0.1:${server.port}';
        server.listen((r) {
          if (r.uri.path == '/zip') {
            r.response.add(zip);
          } else {
            r.response.write(jsonEncode({'tag_name': 'v1.5.0', 'assets': [{'name': 'Docket-v1.5.0-windows.zip', 'size': zip.length, 'browser_download_url': '$base/zip'}]}));
          }
          r.response.close();
        });
        u.api = '$base/latest';
        await u.check();
        expect(await u.download(), isTrue, reason: u.error);
        await server.close(force: true);
      }, createHttpClient: (c) => _RealHttp().createHttpClient(c));

  testWidgets('Restart now: a failed install is shown, nothing quits, jobs carry on, and it can be tried again', (t) async {
    await t.runAsync(download);
    // A folder where the script must be copied makes the install fail everywhere.
    final block = Directory(p.join(u.workFolder, 'apply-update.ps1'))..createSync();
    var quits = 0;
    quitDocket = () => quits++;
    final work = Completer<String?>();
    final job = Job('A job', (_) => work.future);
    Jobs.I.add(job);

    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: const Scaffold()));
    unawaited(finishUpdate());
    await t.pumpAndSettle();
    await t.tap(find.text('Restart now'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();

    expect(find.textContaining('couldn\'t be started'), findsOneWidget);
    expect(quits, 0);
    expect(job.cancelled, isFalse);
    expect(Jobs.I.current, job);
    expect(u.ready, isTrue, reason: 'ready to try again without downloading');
    expect(logged.any((m) => m.contains('couldn\'t be started')), isTrue);

    // Trying again fails the same way; Cancel leaves it ready for later.
    await t.tap(find.text('Try again'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.textContaining('couldn\'t be started'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(quits, 0);
    expect(u.ready, isTrue);
    block.deleteSync();
    work.complete(null);
    await t.pump();
  });
}

class _RealHttp extends HttpOverrides {}
