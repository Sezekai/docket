import 'dart:convert';
import 'dart:io';

import 'package:docket/core/jobs.dart';
import 'package:docket/core/paths.dart';
import 'package:docket/core/store.dart';
import 'package:docket/core/todoist.dart';
import 'package:flutter_test/flutter_test.dart';

/// A pretend Todoist that answers like the real API v1.
Future<HttpServer> fakeTodoist(List<String> seen) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = await utf8.decoder.bind(req).join();
    seen.add('${req.method} ${req.uri.path} auth=${req.headers.value('authorization')} body=${body.isNotEmpty}');
    if (req.headers.value('authorization') != 'Bearer good-token-0123456789abcdef') {
      req.response.statusCode = 401;
      await req.response.close();
      return;
    }
    Object? out;
    switch (req.uri.path) {
      case '/api/v1/sync':
        expect(Uri.splitQueryString(body)['sync_token'], '*');
        out = {
          'user': {'email': 'a@b.c', 'joined_at': '2026-06-01T00:00:00Z'},
          'projects': [
            {'id': 'p1', 'name': 'Inbox', 'inbox_project': true, 'color': 'charcoal'},
            {'id': 'p2', 'name': 'Bills', 'color': 'red', 'child_order': 1},
          ],
          'sections': [],
          'labels': [{'id': 'l1', 'name': 'money', 'color': 'green', 'item_order': 1}],
          'filters': [],
          'items': [
            {'id': 't1', 'content': 'Pay rent', 'project_id': 'p2', 'priority': 4, 'labels': ['money'],
              'due': {'date': '2026-12-01', 'is_recurring': true, 'string': 'every 1st'}, 'added_at': '2026-07-01T10:00:00Z'},
          ],
          'notes': [{'id': 'n1', 'item_id': 't1', 'content': 'Standing order?', 'posted_at': '2026-07-02T10:00:00Z'}],
          'project_notes': [],
          'reminders': [{'id': 'r1', 'item_id': 't1', 'type': 'relative', 'minute_offset': 30}],
        };
      case '/api/v1/projects/archived':
        out = {'results': [], 'next_cursor': null};
      case '/api/v1/tasks/completed/by_completion_date':
        final since = DateTime.parse(req.uri.queryParameters['since']!);
        out = {
          'items': since.isBefore(DateTime.utc(2026, 9, 1)) && DateTime.parse(req.uri.queryParameters['until']!).isAfter(DateTime.utc(2026, 9, 1))
              ? [{'id': 't9', 'content': 'Old task', 'project_id': 'p1', 'completed_at': '2026-08-15T09:00:00Z', 'added_at': '2026-08-01T09:00:00Z', 'note_count': 0}]
              : [],
          'next_cursor': null,
        };
      case '/api/v1/activities':
        out = {
          'results': [
            {'id': 77, 'event_type': 'completed', 'object_type': 'item', 'object_id': 't1', 'event_date': '2026-11-01T09:00:00Z', 'extra_data': {'content': 'Pay rent'}},
          ],
          'next_cursor': null,
        };
      default:
        req.response.statusCode = 404;
    }
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(out));
    await req.response.close();
  });
  return server;
}

void main() {
  test('the API import works end to end', () async {
    final dir = Directory.systemTemp.createTempSync('docket');
    AppPaths.I = AppPaths.at(dir.path);
    final s = Store.open('${dir.path}/t.db');
    final seen = <String>[];
    final server = await fakeTodoist(seen);
    final base = 'http://127.0.0.1:${server.port}/api/v1';
    final imp = TodoistImporter(s, token: 'good-token-0123456789abcdef', base: base);
    final r = await imp.importApi(Job('t', (_) async => null));
    expect(seen.first, contains('POST /api/v1/sync auth=Bearer'));
    expect(r.tasks, 1);
    expect(r.completed, 1);
    expect(r.comments, 1);
    expect(r.reminders, 1);
    expect(s.task('td:t1')!.priority, 1);
    expect(s.task('td:t9')!.done, isTrue);
    expect(s.completionsOf('td:t1').length, 1);
    // Running it again adds nothing new.
    final r2 = await TodoistImporter(s, token: 'good-token-0123456789abcdef', base: base).importApi(Job('t', (_) async => null));
    expect(r2.tasks + r2.completed + r2.comments + r2.history, 0);
    // A wrong token says so plainly.
    await expectLater(TodoistImporter(s, token: 'bad', base: base).importApi(Job('t', (_) async => null)), throwsA(predicate((e) => '$e'.contains('didn\'t accept'))));
    await server.close(force: true);
    s.close();
    dir.deleteSync(recursive: true);
  });
}
