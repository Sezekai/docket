import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'log.dart';

/// Checks GitHub for a newer Docket at start-up. Nothing is downloaded or
/// installed: the Update button opens the release page.
class Updates extends ChangeNotifier {
  Updates._();
  static final Updates I = Updates._();

  /// This copy's version (set at start-up, from the build).
  String current = 'dev';

  /// The newest release on GitHub, once known.
  String? latest;
  String pageUrl = 'https://github.com/Sezekai/docket/releases/latest';
  bool checking = false;
  String? error;
  DateTime? checkedAt;

  /// Where to look (tests point this somewhere else).
  String api = 'https://api.github.com/repos/Sezekai/docket/releases/latest';

  bool get available => latest != null && newer(latest!, current);

  Future<void> check() async {
    if (checking) return;
    checking = true;
    error = null;
    notifyListeners();
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await http.getUrl(Uri.parse(api));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'Docket/$current');
      final res = await req.close().timeout(const Duration(seconds: 20));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('GitHub replied ${res.statusCode}');
      final j = jsonDecode(text) as Map;
      latest = '${j['tag_name'] ?? ''}'.replaceFirst(RegExp('^v'), '');
      pageUrl = j['html_url'] as String? ?? pageUrl;
      checkedAt = DateTime.now();
      if (available) AppLog.I.info('Docket $latest is out (this is $current).');
    } catch (e) {
      error = e is SocketException ? 'No internet connection' : '$e';
    } finally {
      http.close(force: true);
      checking = false;
      notifyListeners();
    }
  }

  /// Whether version [a] is newer than [b] ("1.10.0" > "1.9.3"). A dev build
  /// never asks to update.
  static bool newer(String a, String b) {
    if (b == 'dev' || a.isEmpty) return false;
    List<int> parts(String v) => v.split(RegExp(r'[.+-]')).take(3).map((x) => int.tryParse(x) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
      if (p != q) return p > q;
    }
    return false;
  }
}
