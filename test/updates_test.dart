import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:docket/core/app_updater.dart';
import 'package:docket/ui/update_ui.dart' show releaseNotes;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A stand-in for GitHub: the release list and one zip.
Future<HttpServer> fakeGitHub(List<int> zip, {String? digest, int? size}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final base = 'http://127.0.0.1:${server.port}';
  server.listen((r) {
    if (r.uri.path == '/latest') {
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode({
        'tag_name': 'v1.5.0',
        'html_url': 'https://github.com/Sezekai/docket/releases/tag/v1.5.0',
        'body': '- New things',
        'assets': [
          {'name': 'Docket-v1.5.0-android.apk', 'size': 10, 'browser_download_url': '$base/apk'},
          {'name': 'Docket-v1.5.0-windows.zip', 'size': size ?? zip.length, 'digest': digest ?? 'sha256:${sha256.convert(zip)}', 'browser_download_url': '$base/zip'},
        ],
      }));
    } else {
      r.response.add(zip);
    }
    r.response.close();
  });
  return server;
}

List<int> releaseZip(String exe, {String version = '1.5.0'}) {
  final a = Archive()
    ..addFile(ArchiveFile.string('Docket/App/app-info.json', jsonEncode({'version': version, 'repo': 'Sezekai/docket'})))
    ..addFile(ArchiveFile.string('Docket/App/apply-update.ps1', '# script'))
    ..addFile(ArchiveFile.bytes('Docket/App/$exe', List.filled(4000, 7)))
    ..addFile(ArchiveFile.string('Docket/App/data/flutter_assets/a.txt', 'asset'));
  return ZipEncoder().encode(a);
}

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('upd');
    Directory(p.join(root.path, 'App')).createSync();
    File(p.join(root.path, 'App', 'app-info.json')).writeAsStringSync('{"version":"1.4.6"}');
  });
  tearDown(() => root.deleteSync(recursive: true));

  AppUpdater make(HttpServer s) => AppUpdater.setUp(const UpdateConfig(appName: 'Docket', repo: 'Sezekai/docket', current: '1.4.6'))
    ..api = 'http://127.0.0.1:${s.port}/latest'
    ..testAppFolder = p.join(root.path, 'App');

  test('version order', () {
    expect(AppUpdater.newer('1.10.0', '1.9.3'), isTrue);
    expect(AppUpdater.newer('1.4.5', '1.4.5'), isFalse);
    expect(AppUpdater.newer('1.4.4', '1.4.5'), isFalse);
    expect(AppUpdater.newer('2.0.0', 'dev'), isFalse);
  });

  test('finds the release and its Windows download', () async {
    final s = await fakeGitHub(releaseZip('x.exe'));
    final u = make(s);
    await u.check();
    expect(u.available, isTrue);
    expect(u.latest!.asset, 'Docket-v1.5.0-windows.zip');
    expect(u.latest!.sha256, hasLength(64));
    await s.close(force: true);
  });

  test('downloads, checks and unpacks a release next to the App folder', () async {
    final u0 = AppUpdater.setUp(const UpdateConfig(appName: 'Docket', repo: 'r', current: '1.4.6'));
    final s = await fakeGitHub(releaseZip(u0.exeName));
    final u = make(s);
    await u.check();
    final seen = <int>[];
    expect(await u.download(onProgress: (d, t) => seen.add(d)), isTrue, reason: u.error);
    expect(u.ready, isTrue);
    expect(seen, isNotEmpty);
    final staged = p.join(root.path, '.update', 'App');
    expect(File(p.join(staged, 'app-info.json')).readAsStringSync(), contains('1.5.0'));
    expect(File(p.join(staged, 'data', 'flutter_assets', 'a.txt')).existsSync(), isTrue);
    // The old App folder hasn't been touched.
    expect(File(p.join(root.path, 'App', 'app-info.json')).readAsStringSync(), contains('1.4.6'));
    await s.close(force: true);
  });

  test('a damaged download is refused and nothing is ready', () async {
    final u0 = AppUpdater.setUp(const UpdateConfig(appName: 'Docket', repo: 'r', current: '1.4.6'));
    final s = await fakeGitHub(releaseZip(u0.exeName), digest: 'sha256:${'0' * 64}');
    final u = make(s);
    await u.check();
    expect(await u.download(), isFalse);
    expect(u.ready, isFalse);
    expect(u.error, contains('fingerprint'));
    await s.close(force: true);
  });

  test('a short download is refused', () async {
    final u0 = AppUpdater.setUp(const UpdateConfig(appName: 'Docket', repo: 'r', current: '1.4.6'));
    final zip = releaseZip(u0.exeName);
    final s = await fakeGitHub(zip, size: zip.length + 100, digest: '');
    final u = make(s);
    await u.check();
    expect(await u.download(), isFalse);
    expect(u.error, contains('incomplete'));
    await s.close(force: true);
  });

  test('a release that says it is another version is refused', () async {
    final u0 = AppUpdater.setUp(const UpdateConfig(appName: 'Docket', repo: 'r', current: '1.4.6'));
    final s = await fakeGitHub(releaseZip(u0.exeName, version: '1.4.9'));
    final u = make(s);
    await u.check();
    expect(await u.download(), isFalse);
    expect(u.error, contains('1.4.9'));
    await s.close(force: true);
  });

  test('release notes: plain text, only what is newer', () {
    const raw = '# 1.4.9\n\n- **Bold** thing with `code`\n  - nested\n\n---\n\n# 1.4.8\n\n- icon\n\n# 1.4.7\n\n- old';
    final n = releaseNotes(raw, '1.4.7');
    expect(n.map((e) => e.$2).toList(), ['1.4.9', '• Bold thing with code', '  • nested', '1.4.8', '• icon']);
    expect(n.first.$1, isTrue);
  });
}
