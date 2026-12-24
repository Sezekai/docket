import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:tray_manager/legacy.dart' as tray;
import 'package:window_manager/window_manager.dart';

import '../core/log.dart';
import '../core/paths.dart';
import 'look.dart';
import 'widgets.dart';

/// Sets the window's taskbar icon and the tray icon (Docket's logo).
/// (The icon of Docket.exe in File Explorer is fixed when it's built.)
class AppIcon {
  AppIcon._();
  static final AppIcon I = AppIcon._();
  Timer? _t;
  String _last = '';
  bool trayReady = false;

  void start() {
    Look.I.addListener(_soon);
    _soon();
  }

  void _soon() {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 400), _apply);
  }

  Future<Uint8List> _png(int size) async {
    final rec = ui.PictureRecorder();
    LogoPainter.paintLogo(ui.Canvas(rec), size.toDouble(), logoColours);
    final img = await rec.endRecording().toImage(size, size);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  /// An .ico holding PNG pictures (Windows Vista and later read these).
  Uint8List _ico(List<(int, Uint8List)> pngs) {
    final b = BytesBuilder();
    final head = ByteData(6)
      ..setUint16(0, 0, Endian.little)
      ..setUint16(2, 1, Endian.little)
      ..setUint16(4, pngs.length, Endian.little);
    b.add(head.buffer.asUint8List());
    var offset = 6 + 16 * pngs.length;
    for (final (size, png) in pngs) {
      final e = ByteData(16)
        ..setUint8(0, size >= 256 ? 0 : size)
        ..setUint8(1, size >= 256 ? 0 : size)
        ..setUint16(4, 1, Endian.little)
        ..setUint16(6, 32, Endian.little)
        ..setUint32(8, png.length, Endian.little)
        ..setUint32(12, offset, Endian.little);
      b.add(e.buffer.asUint8List());
      offset += png.length;
    }
    for (final (_, png) in pngs) {
      b.add(png);
    }
    return b.toBytes();
  }

  Future<void> _apply() async {
    if (!Platform.isWindows) return;
    // The drawing's number is part of the name: a new logo must not reuse the old file.
    final key = '${LogoPainter.design}-${logoColours.map(colorHex).join()}';
    if (key == _last) return;
    _last = key;
    try {
      final pngs = [for (final s in [16, 24, 32, 48, 256]) (s, await _png(s))];
      final path = p.join(AppPaths.I.data, 'icon-${key.replaceAll('#', '')}.ico');
      if (!File(path).existsSync()) {
        // Older icons go; only the current one is kept.
        for (final f in Directory(AppPaths.I.data).listSync().whereType<File>()) {
          if (p.basename(f.path).startsWith('icon-') && f.path.endsWith('.ico')) {
            try {
              f.deleteSync();
            } catch (_) {}
          }
        }
        await File(path).writeAsBytes(_ico(pngs));
      }
      await windowManager.setIcon(path);
      if (trayReady) await tray.trayManager.setIcon(path);
    } catch (e) {
      AppLog.I.warn('The window icon couldn\'t be set: $e');
    }
  }
}
