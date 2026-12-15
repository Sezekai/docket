import 'dart:convert';
import 'dart:io';

import 'package:docket/core/updates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('version order', () {
    expect(Updates.newer('1.10.0', '1.9.3'), isTrue);
    expect(Updates.newer('1.4.5', '1.4.5'), isFalse);
    expect(Updates.newer('1.4.4', '1.4.5'), isFalse);
    expect(Updates.newer('2.0.0', 'dev'), isFalse);
  });

  test('finds a newer release on GitHub', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode({'tag_name': 'v1.5.0', 'html_url': 'https://github.com/Sezekai/docket/releases/tag/v1.5.0'}));
      r.response.close();
    });
    final u = Updates.I
      ..current = '1.4.5'
      ..api = 'http://127.0.0.1:${server.port}/latest';
    await u.check();
    expect(u.latest, '1.5.0');
    expect(u.available, isTrue);
    expect(u.pageUrl, endsWith('v1.5.0'));
    await server.close(force: true);
  });
}
