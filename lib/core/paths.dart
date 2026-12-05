import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Where Docket keeps things (STANDARDS.md section 3).
///
/// - Root (large things: attachments, exports): the folder above `App` when
///   the program sits in a folder called `App`, otherwise the program's own
///   folder.
/// - Data (small things: the task database, settings, logs, backups):
///   `%LOCALAPPDATA%\Docket`, unless a pointer file there says it was moved.
/// - `DOCKET_ROOT` and `DOCKET_DATA` override both, for tests and CI.
class AppPaths {
  AppPaths._(this.root, this.data, this.attachments);

  final String root;
  final String data;

  /// Files attached to tasks, comments and contracts.
  String attachments;

  static late AppPaths I;

  String get db => p.join(data, 'docket.db');
  String get settingsFile => p.join(data, 'settings.json');
  String get appearanceFile => p.join(data, 'appearance.json');
  String get logs => p.join(data, 'logs');
  String get backups => p.join(data, 'backups');
  String get fonts => p.join(data, 'fonts');
  String get exports => p.join(root, 'Exports');

  static String pointerFileFor(String defaultData) => p.join(defaultData, 'location.json');

  static AppPaths resolve() {
    final env = Platform.environment;
    final exeDir = p.dirname(Platform.resolvedExecutable);
    String root;
    if (env['DOCKET_ROOT'] != null && env['DOCKET_ROOT']!.isNotEmpty) {
      root = env['DOCKET_ROOT']!;
    } else if (p.basename(exeDir).toLowerCase() == 'app') {
      root = p.dirname(exeDir);
    } else if (Platform.resolvedExecutable.contains('flutter_tester') ||
        exeDir.contains('${p.separator}build${p.separator}')) {
      root = p.join(Directory.current.path, 'dev-root');
    } else {
      root = exeDir;
    }

    String data;
    if (env['DOCKET_DATA'] != null && env['DOCKET_DATA']!.isNotEmpty) {
      data = env['DOCKET_DATA']!;
    } else {
      final base = env['LOCALAPPDATA'] ?? p.join(env['HOME'] ?? Directory.current.path, '.local', 'share');
      final defaultData = p.join(base, 'Docket');
      data = defaultData;
      final pointer = File(pointerFileFor(defaultData));
      if (pointer.existsSync()) {
        try {
          final m = jsonDecode(pointer.readAsStringSync()) as Map;
          if (m['data'] is String && (m['data'] as String).isNotEmpty) data = m['data'] as String;
        } catch (_) {}
      }
    }

    var attachments = p.join(root, 'Attachments');
    final ap = File(p.join(data, 'attachments_location.json'));
    if (ap.existsSync()) {
      try {
        final m = jsonDecode(ap.readAsStringSync()) as Map;
        if (m['attachments'] is String) attachments = m['attachments'] as String;
      } catch (_) {}
    }

    final paths = AppPaths._(root, data, attachments);
    for (final d in [data, paths.logs, paths.backups]) {
      try {
        Directory(d).createSync(recursive: true);
      } catch (_) {}
    }
    return paths;
  }

  /// For tests: everything inside one folder.
  static AppPaths at(String dir) {
    final paths = AppPaths._(p.join(dir, 'root'), p.join(dir, 'data'), p.join(dir, 'root', 'Attachments'));
    for (final d in [paths.data, paths.logs, paths.backups, paths.attachments]) {
      Directory(d).createSync(recursive: true);
    }
    return paths;
  }

  /// The phone: [data] is the app's own storage, [big] its folder for attachments.
  static AppPaths phone(String data, String big) {
    final paths = AppPaths._(big, data, p.join(big, 'Attachments'));
    for (final d in [data, paths.logs, paths.backups]) {
      try {
        Directory(d).createSync(recursive: true);
      } catch (_) {}
    }
    return paths;
  }

  /// Creates the attachments folder. False when its drive is missing, so the
  /// caller can say so instead of quietly creating it somewhere else.
  bool ensureAttachments() {
    final driveRoot = p.rootPrefix(attachments);
    if (driveRoot.isNotEmpty && !Directory(driveRoot).existsSync()) return false;
    try {
      Directory(attachments).createSync(recursive: true);
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Writes a file safely: a temporary file first, then a rename over the old
/// one, so a crash never leaves a half-written file.
Future<void> writeFileSafely(String path, List<int> bytes) async {
  final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
  await tmp.parent.create(recursive: true);
  await tmp.writeAsBytes(bytes, flush: true);
  await tmp.rename(path);
}

void writeStringSafelySync(String path, String text) {
  final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
  tmp.parent.createSync(recursive: true);
  tmp.writeAsStringSync(text, flush: true);
  tmp.renameSync(path);
}

/// A file name that doesn't overwrite anything: adds " (2)", " (3)"…
String uniquePath(String path) {
  if (!File(path).existsSync()) return path;
  final dir = p.dirname(path);
  final base = p.basenameWithoutExtension(path);
  final ext = p.extension(path);
  for (var i = 2;; i++) {
    final candidate = p.join(dir, '$base ($i)$ext');
    if (!File(candidate).existsSync()) return candidate;
  }
}

String safeFileName(String s) {
  var out = s.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ');
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (out.length > 150) out = out.substring(0, 150).trim();
  return out.isEmpty ? 'file' : out;
}

/// Sends a file to the Recycle Bin (never a permanent delete). Throws with a
/// plain explanation when the Recycle Bin can't take it.
Future<void> sendToRecycleBin(String path) async {
  if (!File(path).existsSync() && !Directory(path).existsSync()) return;
  if (Platform.isWindows) {
    final escaped = path.replaceAll("'", "''");
    final kind = Directory(path).existsSync() ? 'DeleteDirectory' : 'DeleteFile';
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "Add-Type -AssemblyName Microsoft.VisualBasic; [Microsoft.VisualBasic.FileIO.FileSystem]::$kind('$escaped', 'OnlyErrorDialogs', 'SendToRecycleBin')",
    ]);
    if (r.exitCode != 0 || File(path).existsSync()) {
      throw Exception('The Recycle Bin couldn\'t take ${p.basename(path)}, so it was left where it is.');
    }
    return;
  }
  // Linux (tests): the desktop trash folder.
  final home = Platform.environment['HOME'] ?? '/tmp';
  final trash = Directory(p.join(home, '.local', 'share', 'Trash', 'files'))..createSync(recursive: true);
  final dest = uniquePath(p.join(trash.path, p.basename(path)));
  await File(path).rename(dest);
}
