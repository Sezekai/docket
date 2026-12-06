import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docket/core/model.dart';
import 'package:docket/core/store.dart';
import 'package:docket/core/sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// A pretend Google: the token endpoint and Drive's app-data folder.
class FakeGoogle {
  late HttpServer server;
  final files = <String, (String, Uint8List)>{};
  final log = <String>[];
  int tokens = 0;
  var _n = 0;

  String get base => 'http://127.0.0.1:${server.port}';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final b = BytesBuilder();
      await for (final c in req) {
        b.add(c);
      }
      final body = b.takeBytes();
      final path = req.uri.path;
      log.add('${req.method} $path');
      Object? out;
      if (path == '/token') {
        final f = Uri.splitQueryString(utf8.decode(body));
        if (f['grant_type'] == 'refresh_token' && f['refresh_token'] == 'rt-1') {
          tokens++;
          out = {'access_token': 'at-$tokens', 'expires_in': 3600};
        } else {
          req.response.statusCode = 400;
          out = {'error': 'invalid_grant'};
        }
      } else if (!(req.headers.value('authorization') ?? '').startsWith('Bearer at-')) {
        req.response.statusCode = 401;
        out = {'error': {'message': 'no'}};
      } else if (path == '/drive/v3/about') {
        out = {'user': {'emailAddress': 'me@example.com'}};
      } else if (path == '/drive/v3/files' && req.method == 'GET') {
        expect(req.uri.queryParameters['spaces'], 'appDataFolder');
        out = {'files': [for (final e in files.entries) {'id': e.key, 'name': e.value.$1, 'size': '${e.value.$2.length}'}]};
      } else if (path == '/upload/drive/v3/files' && req.method == 'POST') {
        final type = req.headers.contentType!;
        final boundary = type.parameters['boundary']!;
        // Split the multipart body into its two parts.
        final text = latin1.decode(body);
        final parts = text.split('--$boundary');
        final meta = jsonDecode(parts[1].split('\r\n\r\n')[1].trim()) as Map;
        expect(meta['parents'], ['appDataFolder']);
        final raw = parts[2].substring(parts[2].indexOf('\r\n\r\n') + 4);
        final content = Uint8List.fromList(latin1.encode(raw.substring(0, raw.length - 2)));
        final id = 'f${_n++}';
        files[id] = (meta['name'] as String, content);
        out = {'id': id};
      } else if (path.startsWith('/drive/v3/files/') && req.uri.queryParameters['alt'] == 'media') {
        final id = path.split('/').last;
        req.response.add(files[id]!.$2);
        await req.response.close();
        return;
      } else {
        req.response.statusCode = 404;
        out = {'error': {'message': 'not found'}};
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(out));
      await req.response.close();
    });
  }
}

void main() {
  late Directory dir;
  late Store pc, phone;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('docket-sync');
    pc = Store.open('${dir.path}/pc.db');
    phone = Store.open('${dir.path}/phone.db');
  });
  tearDown(() {
    pc.close();
    phone.close();
    dir.deleteSync(recursive: true);
  });

  test('two devices swap changes and merge field by field', () async {
    final cloud = FolderBackend('${dir.path}/cloud');
    final a = pc.addTask(title: 'Pay rent');
    pc.addTask(title: 'Call mum');
    final r1 = await SyncEngine(pc).run(cloud);
    expect(r1.sent, greaterThan(0));
    final r2 = await SyncEngine(phone).run(cloud);
    expect(r2.got, r1.sent);
    expect(phone.task(a)!.title, 'Pay rent');
    expect(phone.tasks.length, 2);
    // Both inboxes became one.
    expect(phone.projects.where((p) => p.inbox).length, 1);

    // Each changes a different field of the same task, offline.
    phone.update(phone.task(a)!, {'priority': 1});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    pc.update(pc.task(a)!, {'title': 'Pay the rent'});
    await SyncEngine(phone).run(cloud);
    await SyncEngine(pc).run(cloud);
    await SyncEngine(phone).run(cloud);
    for (final s in [pc, phone]) {
      expect(s.task(a)!.title, 'Pay the rent');
      expect(s.task(a)!.priority, 1);
    }

    // The same field on both: the later change wins everywhere.
    pc.update(pc.task(a)!, {'title': 'First'});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    phone.update(phone.task(a)!, {'title': 'Second'});
    await SyncEngine(pc).run(cloud);
    await SyncEngine(phone).run(cloud);
    await SyncEngine(pc).run(cloud);
    expect(pc.task(a)!.title, 'Second');
    expect(phone.task(a)!.title, 'Second');

    // Completing on the phone shows on the PC, with its history.
    phone.complete(phone.task(a)!);
    await SyncEngine(phone).run(cloud);
    await SyncEngine(pc).run(cloud);
    expect(pc.task(a)!.done, isTrue);
    expect(pc.completionsOf(a).length, 1);

    // Nothing new: nothing sent, nothing fetched.
    final idle = await SyncEngine(pc).run(cloud);
    expect(idle.sent + idle.got, 0);
  });

  test('a task added to the new device\'s own inbox moves to the real one', () async {
    final cloud = FolderBackend('${dir.path}/cloud');
    // The PC's inbox came from Todoist, so it has a different id.
    pc.create(T.project, {'name': 'Inbox', 'inbox': true, 'color': '#808080'}, id: 'td:1');
    pc.mergeInboxes();
    expect(pc.inbox.id, 'td:1');
    await SyncEngine(pc).run(cloud);
    final t = phone.addTask(title: 'Made on the phone first');
    expect(phone.task(t)!.project, 'inbox');
    await SyncEngine(phone).run(cloud);
    expect(phone.inbox.id, 'td:1');
    expect(phone.task(t)!.project, 'td:1');
    await SyncEngine(pc).run(cloud);
    expect(pc.task(t)!.project, 'td:1');
  });

  test('big histories go up in several files', () async {
    final cloud = FolderBackend('${dir.path}/cloud');
    pc.batch(() {
      for (var i = 0; i < 250; i++) {
        pc.addTask(title: 'Task $i');
      }
    });
    final r = await SyncEngine(pc, chunk: 100).run(cloud);
    expect(r.filesUp, greaterThanOrEqualTo(3));
    final got = await SyncEngine(phone).run(cloud);
    expect(got.filesDown, r.filesUp);
    expect(phone.tasks.length, 250);
  });

  test('Google Drive: refreshes the sign-in and stores files in the app folder', () async {
    final g = FakeGoogle();
    await g.start();
    try {
      DriveBackend drive(Store s) => DriveBackend(
            DriveAuth(GoogleClient('id', 'secret'), tokenUrl: '${g.base}/token', refreshToken: 'rt-1'),
            api: g.base,
          );
      final a = pc.addTask(title: 'From the PC');
      final d1 = drive(pc);
      expect(await d1.account(), 'me@example.com');
      final r = await SyncEngine(pc).run(d1);
      expect(r.filesUp, 1);
      expect(g.files.values.single.$1, startsWith('ops.${pc.device}.'));
      await SyncEngine(phone).run(drive(phone));
      expect(phone.task(a)!.title, 'From the PC');

      // A removed sign-in says so plainly.
      final bad = DriveBackend(DriveAuth(GoogleClient('id', 'secret'), tokenUrl: '${g.base}/token', refreshToken: 'nope'), api: g.base);
      await expectLater(bad.list(), throwsA(isA<SyncError>().having((e) => e.signIn, 'signIn', true)));
    } finally {
      await g.server.close(force: true);
    }
  });
}
