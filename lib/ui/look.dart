import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/platform.dart';
import '../core/paths.dart';

/// Colour tokens (DESIGN.md "Colour tokens"). Every colour on screen comes from here.
class Tokens {
  final Color ground, rail, panel, raised, raised2, field, line, line2, text, sec, faint, stage;
  final Color ok, warn, danger;
  const Tokens({
    required this.ground,
    required this.rail,
    required this.panel,
    required this.raised,
    required this.raised2,
    required this.field,
    required this.line,
    required this.line2,
    required this.text,
    required this.sec,
    required this.faint,
    required this.stage,
    this.ok = const Color(0xFF52D39A),
    this.warn = const Color(0xFFF2B64C),
    this.danger = const Color(0xFFF0616D),
  });

  static const keys = ['ground', 'rail', 'panel', 'raised', 'raised2', 'field', 'line', 'line2', 'text', 'sec', 'faint', 'stage'];
  static const stateKeys = ['ok', 'warn', 'danger'];

  Map<String, Color> toMap() => {
        'ground': ground, 'rail': rail, 'panel': panel, 'raised': raised, 'raised2': raised2, 'field': field,
        'line': line, 'line2': line2, 'text': text, 'sec': sec, 'faint': faint, 'stage': stage,
        'ok': ok, 'warn': warn, 'danger': danger,
      };

  static Tokens fromMap(Map<String, Color> m, Tokens d) => Tokens(
        ground: m['ground'] ?? d.ground,
        rail: m['rail'] ?? d.rail,
        panel: m['panel'] ?? d.panel,
        raised: m['raised'] ?? d.raised,
        raised2: m['raised2'] ?? d.raised2,
        field: m['field'] ?? d.field,
        line: m['line'] ?? d.line,
        line2: m['line2'] ?? d.line2,
        text: m['text'] ?? d.text,
        sec: m['sec'] ?? d.sec,
        faint: m['faint'] ?? d.faint,
        stage: m['stage'] ?? d.stage,
        ok: m['ok'] ?? d.ok,
        warn: m['warn'] ?? d.warn,
        danger: m['danger'] ?? d.danger,
      );
}

const tokenLabels = <String, String>{
  'ground': 'Window and title bar',
  'rail': 'Side rail',
  'panel': 'Panels and bars',
  'raised': 'Buttons and cards',
  'raised2': 'Hover and selected',
  'field': 'Text boxes and lists',
  'line': 'Lines',
  'line2': 'Strong lines',
  'text': 'Text',
  'sec': 'Secondary text',
  'faint': 'Faint text',
  'stage': 'Behind pictures',
  'ok': 'Done',
  'warn': 'Needs attention',
  'danger': 'Failed and delete',
};

Color hexColor(String h) {
  var s = h.replaceAll('#', '').trim();
  if (s.length == 3) s = s.split('').map((c) => '$c$c').join();
  if (s.length != 6) return const Color(0xFF808080);
  return Color(int.tryParse('FF$s', radix: 16) ?? 0xFF808080);
}

String colorHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
bool validHex(String s) => RegExp(r'^#?([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$').hasMatch(s.trim());

Tokens _dark(String ground, String rail, String panel, String raised, String raised2, String field, String line, String line2,
        String text, String sec, String faint, String stage, [String ok = '#52d39a', String warn = '#f2b64c', String danger = '#f0616d']) =>
    Tokens(
      ground: hexColor(ground), rail: hexColor(rail), panel: hexColor(panel), raised: hexColor(raised), raised2: hexColor(raised2),
      field: hexColor(field), line: hexColor(line), line2: hexColor(line2), text: hexColor(text), sec: hexColor(sec),
      faint: hexColor(faint), stage: hexColor(stage), ok: hexColor(ok), warn: hexColor(warn), danger: hexColor(danger),
    );

/// Background presets (DESIGN.md "Background").
final Map<String, Tokens> backgrounds = {
  'Obsidian': _dark('#0a0a0b', '#060607', '#111113', '#19191c', '#232327', '#070708', '#212125', '#2e2e33', '#ececee', '#a0a0a7', '#7d7d84', '#040405'),
  'Carbon': _dark('#0d0d0d', '#080808', '#141414', '#1c1c1c', '#262626', '#0a0a0a', '#252525', '#323232', '#eeeeee', '#a3a3a3', '#808080', '#050505'),
  'Graphite': _dark('#141518', '#0f1012', '#1a1b1f', '#222328', '#2b2c32', '#101114', '#2a2b31', '#373840', '#ebecef', '#a2a4ad', '#81838c', '#0b0c0e'),
  'Midnight': _dark('#0b0d14', '#07090f', '#11141d', '#181c28', '#212635', '#080a10', '#232838', '#30364a', '#e8ebf4', '#9ca3b8', '#7b8298', '#05060a'),
  'Ink blue': _dark('#0a1020', '#070c18', '#0f172b', '#152038', '#1c2947', '#070b16', '#1f2c4a', '#2b3b61', '#e6ecfa', '#98a6c6', '#7886a8', '#050812'),
  'Slate': _dark('#111418', '#0c0f12', '#171b20', '#1f242b', '#282e36', '#0d1013', '#272d35', '#343c46', '#e9edf1', '#9fa8b3', '#7f8893', '#090b0d'),
  'Aubergine': _dark('#130c16', '#0e0811', '#1a111e', '#231828', '#2d1f33', '#0e0911', '#2e2035', '#3d2b46', '#f0e8f3', '#ad9db4', '#8d7d95', '#09060b'),
  'Wine': _dark('#150b0e', '#10080a', '#1c1014', '#25161b', '#301d23', '#10080b', '#331e25', '#442932', '#f4e9ec', '#b49ea5', '#957e86', '#0a0507'),
  'Forest': _dark('#0a120e', '#070d0a', '#0f1914', '#15221b', '#1c2c23', '#070e0a', '#1e2e25', '#2a3d32', '#e8f2ec', '#9bb0a3', '#7b9083', '#050a07'),
  'Deep teal': _dark('#081314', '#050e0f', '#0d1b1c', '#132526', '#193031', '#060f10', '#1a3132', '#254243', '#e6f3f3', '#96b1b1', '#769191', '#040a0a'),
  'Mocha': _dark('#14100d', '#0f0c0a', '#1b1613', '#241e1a', '#2e2621', '#100c0a', '#30281f', '#40352b', '#f2ece6', '#b0a397', '#918477', '#0a0806'),
  'Indigo': _dark('#0e0f17', '#0a0b12', '#161826', '#1d2032', '#252942', '#0b0c13', '#2b3050', '#3a4170', '#e8eaf6', '#8d93b5', '#7c82a8', '#07080d', '#5be38a', '#ffbf5a', '#ff5f73'),
  'Daylight': _dark('#f4f5f7', '#e9ebef', '#ffffff', '#f0f1f4', '#e4e6eb', '#ffffff', '#dcdfe5', '#c8ccd4', '#15171c', '#4a4f5a', '#5f6470', '#e2e4e8', '#13865a', '#9a6200', '#c42b3a'),
  'Navy': _dark('#0a1121', '#070d1a', '#0d1628', '#121e36', '#182844', '#0e182c', '#1c2c4c', '#2a3f66', '#e6eefc', '#a9b9d2', '#6f80a0', '#060b16', '#7dd3a8', '#f0c46c', '#f08484'),
  'Plum rose': _dark('#150c14', '#0f080e', '#1a1019', '#251724', '#301e2e', '#1d121c', '#3a2437', '#50334b', '#f3e6e4', '#c6adb3', '#957d88', '#0c060b', '#8ccba0', '#ecc06e', '#f07f86'),
  'Pine': _dark('#0b1310', '#08100c', '#0e1813', '#13211a', '#192b22', '#0f1a15', '#1d3328', '#2a4738', '#ece6d6', '#b8b29f', '#7f8b81', '#070c0a', '#86c796', '#e2b75c', '#e27b6c'),
  'Linen': _dark('#f5f1ea', '#ebe5da', '#fbf8f3', '#f1ece3', '#e6dfd2', '#fffdf9', '#ddd5c6', '#c9bfad', '#1d1a15', '#4f4a40', '#655e52', '#e6e0d5', '#1f7d55', '#8f5c00', '#b8323e'),
};

/// Accent presets: 16 gradients and 7 solids.
final Map<String, List<Color>> accentPresets = {
  'Lime → Teal': [hexColor('#b6f05a'), hexColor('#2fd6b4')],
  'Violet → Blue': [hexColor('#9b6bff'), hexColor('#4f8dff')],
  'Violet → Pink': [hexColor('#9b6bff'), hexColor('#ff6fb1')],
  'Teal → Violet': [hexColor('#2fd6c0'), hexColor('#8b7bff')],
  'Blue → Cyan': [hexColor('#4f7dff'), hexColor('#3fd0ff')],
  'Aqua → Lime': [hexColor('#3fe0d0'), hexColor('#b6f05a')],
  'Mint → Sky': [hexColor('#6cf0b4'), hexColor('#6cc4ff')],
  'Amber → Pink': [hexColor('#ffbf4a'), hexColor('#ff6fa8')],
  'Coral → Orange': [hexColor('#ff6f7d'), hexColor('#ffa24a')],
  'Sunset': [hexColor('#ff7a59'), hexColor('#ff4f8b'), hexColor('#9b6bff')],
  'Rose → Peach': [hexColor('#ff7eb3'), hexColor('#ffb38a')],
  'Gold → Lime': [hexColor('#ffd24a'), hexColor('#b6f05a')],
  'Ice': [hexColor('#c4daf2'), hexColor('#6f95c6')],
  'Rose gold': [hexColor('#f0c0b0'), hexColor('#c98577')],
  'Gold': [hexColor('#e6c785'), hexColor('#b88f45')],
  'Aurora': [hexColor('#3ee0b0'), hexColor('#4fa8ff'), hexColor('#b07bff')],
  'Lime': [hexColor('#b6f05a')],
  'Teal': [hexColor('#2fd6b4')],
  'Blue': [hexColor('#4f8dff')],
  'Violet': [hexColor('#9b6bff')],
  'Green': [hexColor('#52d39a')],
  'Orange': [hexColor('#ffa24a')],
  'Pink': [hexColor('#ff6fb1')],
};

const bundledFonts = ['Inter'];
const systemFonts = ['Segoe UI', 'Segoe UI Variable', 'Satoshi', 'Bahnschrift', 'Aptos', 'Calibri'];
const cornerPresets = {'Square': (0.0, 0.0), 'Sharp': (3.0, 5.0), 'Standard': (6.0, 10.0), 'Soft': (9.0, 14.0), 'Round': (14.0, 20.0)};
const densityPresets = {'Compact': (28.0, 24.0), 'Comfortable': (32.0, 28.0), 'Roomy': (36.0, 32.0)};

/// Everything that makes up the look; saved as a theme.
class ThemeSpec {
  ThemeSpec({
    required this.name,
    required this.t,
    required this.accent,
    this.angle = 90,
    this.onAccent = 'auto',
    this.font = 'Inter',
    this.fontSize = 13,
    this.rControl = 6,
    this.rPanel = 10,
    this.hControl = 28,
    this.hRow = 24,
    this.buttons = 'flat',
    this.outlineColour = '',
    this.outlineWidth = 2,
    this.highlightColour = '',
  });

  String name;
  Tokens t;
  List<Color> accent;
  double angle;
  String onAccent;
  String font;
  double fontSize, rControl, rPanel, hControl, hRow;
  String buttons;
  String outlineColour;
  double outlineWidth;
  String highlightColour;

  /// Ready-made themes that come with Docket (Plum Rose matches the logo).
  static List<ThemeSpec> builtIns() => [
        ThemeSpec(name: 'Plum Rose', t: backgrounds['Plum rose']!, accent: accentPresets['Rose gold']!, angle: 135, onAccent: 'dark', fontSize: isPhone ? 15 : 13),
        ThemeSpec(name: 'Midnight Ice', t: backgrounds['Navy']!, accent: accentPresets['Ice']!, angle: 135, onAccent: 'dark', fontSize: isPhone ? 15 : 13),
        ThemeSpec(name: 'Forest Gold', t: backgrounds['Pine']!, accent: accentPresets['Gold']!, angle: 135, onAccent: 'dark', fontSize: isPhone ? 15 : 13),
      ];

  static ThemeSpec defaults() => ThemeSpec(name: 'Default', t: backgrounds['Obsidian']!, accent: accentPresets['Lime → Teal']!);

  ThemeSpec copy({String? name}) => ThemeSpec.fromJson(toJson(), fallbackName: name ?? this.name)..name = name ?? this.name;

  Map<String, Object?> toJson() {
    final m = t.toMap();
    return {
      'version': 1,
      'name': name,
      'background': {for (final k in Tokens.keys) k: colorHex(m[k]!)},
      'states': {for (final k in Tokens.stateKeys) k: colorHex(m[k]!)},
      'accent': {'stops': accent.map(colorHex).toList(), 'angle': angle, 'onAccent': onAccent},
      'font': {'family': font, 'size': fontSize},
      'corners': {'control': rControl, 'panel': rPanel},
      'density': {'control': hControl, 'row': hRow},
      'buttons': {'style': buttons},
      'outline': {'colour': outlineColour, 'width': outlineWidth},
      'highlight': {'colour': highlightColour},
    };
  }

  /// Reads a theme; anything missing or wrong falls back to the default.
  static ThemeSpec fromJson(Map j, {String fallbackName = 'Imported theme'}) {
    final d = ThemeSpec.defaults();
    final cols = <String, Color>{};
    void read(Object? m, List<String> keys) {
      if (m is! Map) return;
      for (final k in keys) {
        final v = m[k];
        if (v is String && validHex(v)) cols[k] = hexColor(v);
      }
    }

    read(j['background'], Tokens.keys);
    read(j['states'], Tokens.stateKeys);
    final acc = j['accent'] is Map ? j['accent'] as Map : const {};
    final stops = [for (final s in (acc['stops'] as List? ?? const [])) if (s is String && validHex(s)) hexColor(s)];
    double num_(Object? v, double def, double lo, double hi) => v is num ? v.toDouble().clamp(lo, hi) : def;
    final font = j['font'] is Map ? j['font'] as Map : const {};
    final corners = j['corners'] is Map ? j['corners'] as Map : const {};
    final density = j['density'] is Map ? j['density'] as Map : const {};
    final outline = j['outline'] is Map ? j['outline'] as Map : const {};
    final highlight = j['highlight'] is Map ? j['highlight'] as Map : const {};
    final onA = acc['onAccent'];
    final oc = outline['colour'], hc = highlight['colour'];
    return ThemeSpec(
      name: (j['name'] as String?)?.trim().isNotEmpty == true ? j['name'] as String : fallbackName,
      t: Tokens.fromMap(cols, d.t),
      accent: stops.isEmpty ? d.accent : stops.take(4).toList(),
      angle: num_(acc['angle'], 90, 0, 360),
      onAccent: onA == 'dark' || onA == 'light' ? onA as String : 'auto',
      font: font['family'] is String ? font['family'] as String : 'Inter',
      fontSize: num_(font['size'], 13, 11, 16),
      rControl: num_(corners['control'], 6, 0, 16),
      rPanel: num_(corners['panel'], 10, 0, 24),
      hControl: num_(density['control'], 28, 24, 44),
      hRow: num_(density['row'], 24, 20, 40),
      buttons: (j['buttons'] is Map && (j['buttons'] as Map)['style'] == 'glow') ? 'glow' : 'flat',
      outlineColour: oc is String && validHex(oc) ? oc : '',
      outlineWidth: num_(outline['width'], 2, 1, 4),
      highlightColour: hc is String && validHex(hc) ? hc : '',
    );
  }
}

/// The current look, saved themes, and the fonts the owner added.
class Look extends ChangeNotifier {
  Look._();
  static final Look I = Look._();

  ThemeSpec cur = ThemeSpec.defaults();

  /// The saved theme in use (null = edited away from any, or the default).
  String? active = 'Default';
  final List<ThemeSpec> saved = [];

  /// Added fonts: family → files.
  final Map<String, List<Map>> addedFonts = {};

  Tokens get t => cur.t;
  List<Color> get accent => cur.accent;
  Color get acc => accent.first;
  String get font => cur.font;
  double get fontSize => cur.fontSize;
  double get rControl => cur.rControl;
  double get rPanel => cur.rPanel;
  /// Control and row heights grow with the text size, so bigger text never looks cramped.
  // On the phone, controls are never smaller than a comfortable touch target.
  double get hControl => (isPhone ? math.max(cur.hControl, 34.0) : cur.hControl) * cur.fontSize / 13;
  double get hRow => (isPhone ? math.max(cur.hRow, 30.0) : cur.hRow) * cur.fontSize / 13;
  String get buttons => cur.buttons;
  double get outlineWidth => cur.outlineWidth;
  Color get outline => cur.outlineColour.isEmpty ? acc : hexColor(cur.outlineColour);
  Color get highlight => cur.highlightColour.isEmpty ? Color.lerp(accent.first, accent.last, 0.5)! : hexColor(cur.highlightColour);
  bool get light => t.ground.computeLuminance() > 0.5;

  Gradient get grad => gradAt(cur.angle);
  Gradient gradAt(double angle) {
    final cols = accent.length == 1 ? [acc, acc] : accent;
    final rad = (angle - 90) * math.pi / 180;
    final dx = math.cos(rad), dy = math.sin(rad);
    return LinearGradient(begin: Alignment(-dx, -dy), end: Alignment(dx, dy), colors: cols);
  }

  static const darkText = Color(0xFF0B0C0F);
  Color get onAcc {
    if (cur.onAccent == 'dark') return darkText;
    if (cur.onAccent == 'light') return Colors.white;
    final darkMin = accent.map((c) => contrast(c, darkText)).reduce(math.min);
    final lightMin = accent.map((c) => contrast(c, Colors.white)).reduce(math.min);
    return darkMin >= lightMin ? darkText : Colors.white;
  }

  double get onAccContrast => accent.map((c) => contrast(c, onAcc)).reduce(math.min);

  /// The accent mixed into a surface (selection 12%, ticked 17%, active pills 20%).
  Color tint(Color surface, double amount) => Color.lerp(surface, highlight, amount)!;

  String get _file => AppPaths.I.appearanceFile;

  void load() {
    try {
      final f = File(_file);
      // The phone starts with bigger text, for reading at arm's length.
      if (!f.existsSync() && isPhone) cur.fontSize = 15;
      if (f.existsSync()) {
        final m = jsonDecode(f.readAsStringSync()) as Map;
        if (m['current'] is Map) cur = ThemeSpec.fromJson(m['current'] as Map, fallbackName: 'Default');
        active = m['active'] as String?;
        for (final s in (m['saved'] as List? ?? const [])) {
          if (s is Map) saved.add(ThemeSpec.fromJson(s));
        }
      }
    } catch (_) {}
    _loadFonts();
  }

  void save() {
    try {
      writeStringSafelySync(_file, const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'current': cur.toJson(),
        'active': active,
        'saved': [for (final s in saved) s.toJson()],
      }));
    } catch (_) {}
    notifyListeners();
  }

  /// Changes the look; it's no longer exactly a saved theme.
  void edit(void Function(ThemeSpec c) fn) {
    fn(cur);
    if (active != null) {
      final s = savedNamed(active!);
      if (s == null || jsonEncode(s.toJson()..remove('name')) != jsonEncode(cur.toJson()..remove('name'))) {
        // Still remembered: the theme list offers Update.
      }
    }
    save();
  }

  ThemeSpec? savedNamed(String name) {
    for (final s in saved) {
      if (s.name == name) return s;
    }
    return null;
  }

  bool editedFrom(ThemeSpec s) => jsonEncode(s.toJson()..remove('name')) != jsonEncode(cur.toJson()..remove('name'));

  void use(ThemeSpec s) {
    cur = s.copy(name: s.name);
    active = s.name;
    save();
  }

  void resetToDefault() {
    cur = ThemeSpec.defaults();
    active = 'Default';
    save();
  }

  void saveAs(String name) {
    saved.removeWhere((s) => s.name == name);
    saved.add(cur.copy(name: name));
    cur.name = name;
    active = name;
    save();
  }

  void updateSaved(ThemeSpec s) {
    final i = saved.indexOf(s);
    if (i < 0) return;
    saved[i] = cur.copy(name: s.name);
    active = s.name;
    save();
  }

  // ---------------- fonts ----------------

  void _loadFonts() {
    try {
      final idx = File(p.join(AppPaths.I.fonts, 'index.json'));
      if (!idx.existsSync()) return;
      final m = jsonDecode(idx.readAsStringSync()) as Map;
      for (final e in (m['fonts'] as List? ?? const [])) {
        final fam = (e as Map)['family'] as String;
        final files = [for (final f in (e['files'] as List? ?? const [])) f as Map];
        addedFonts[fam] = files;
        unawaitedLoad(fam, files);
      }
    } catch (_) {}
  }

  Future<void> unawaitedLoad(String family, List<Map> files) async {
    try {
      final loader = FontLoader(family);
      for (final f in files) {
        final path = p.join(AppPaths.I.fonts, f['file'] as String);
        if (File(path).existsSync()) loader.addFont(Future.value(ByteData.sublistView(File(path).readAsBytesSync())));
      }
      await loader.load();
      notifyListeners();
    } catch (_) {}
  }

  /// Copies font files into the data folder and makes them usable.
  Future<void> addFont(String family, List<String> paths) async {
    final dir = Directory(p.join(AppPaths.I.fonts, safeFileName(family)))..createSync(recursive: true);
    final files = <Map>[];
    for (final src in paths) {
      final name = p.basename(src);
      File(src).copySync(p.join(dir.path, name));
      final lower = name.toLowerCase();
      final weight = lower.contains('bold') ? (lower.contains('semi') || lower.contains('demi') ? 600 : 700) : (lower.contains('medium') ? 500 : 400);
      files.add({'file': p.join(p.basename(dir.path), name), 'weight': weight, 'style': lower.contains('italic') ? 'italic' : 'normal'});
    }
    addedFonts[family] = files;
    writeStringSafelySync(
        p.join(AppPaths.I.fonts, 'index.json'),
        jsonEncode({
          'fonts': [for (final e in addedFonts.entries) {'family': e.key, 'files': e.value}],
        }));
    await unawaitedLoad(family, files);
  }

  /// A font family that can be used (installed, bundled or added); otherwise Inter.
  String get family {
    if (bundledFonts.contains(font) || addedFonts.containsKey(font)) return font;
    if (systemFonts.contains(font) && Platform.isWindows) return font;
    return 'Inter';
  }

  ThemeData themeData() {
    final fam = family;
    final base = light ? ThemeData.light() : ThemeData.dark();
    final text = base.textTheme.apply(fontFamily: fam, bodyColor: t.text, displayColor: t.text);
    return base.copyWith(
      scaffoldBackgroundColor: t.ground,
      canvasColor: t.panel,
      colorScheme: (light ? const ColorScheme.light() : const ColorScheme.dark()).copyWith(
        primary: acc,
        onPrimary: onAcc,
        secondary: acc,
        surface: t.panel,
        onSurface: t.text,
        error: t.danger,
      ),
      textTheme: text.copyWith(
        bodyMedium: TextStyle(fontFamily: fam, fontSize: fontSize, color: t.text),
        bodySmall: TextStyle(fontFamily: fam, fontSize: fontSize - 1, color: t.sec),
        titleMedium: TextStyle(fontFamily: fam, fontSize: fontSize + 2, fontWeight: FontWeight.w700, color: t.text),
        labelLarge: TextStyle(fontFamily: fam, fontSize: fontSize, fontWeight: FontWeight.w600, color: t.text),
      ),
      dividerColor: t.line,
      focusColor: tint(t.panel, 0.2),
      hoverColor: t.raised2,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: t.raised2, borderRadius: BorderRadius.circular(rControl), border: Border.all(color: t.line2)),
        textStyle: TextStyle(color: t.text, fontSize: fontSize - 1, fontFamily: fam),
        waitDuration: const Duration(milliseconds: 500),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? acc : Colors.transparent),
        checkColor: WidgetStatePropertyAll(onAcc),
        side: BorderSide(color: t.line2, width: 1.5),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? acc : t.raised2),
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? onAcc : t.sec),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.transparent : t.line2),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: acc,
        inactiveTrackColor: t.raised2,
        thumbColor: acc,
        overlayShape: SliderComponentShape.noOverlay,
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(t.line2),
        thickness: const WidgetStatePropertyAll(8),
        radius: const Radius.circular(4),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rPanel), side: BorderSide(color: t.line2)),
        textStyle: TextStyle(color: t.text, fontSize: fontSize, fontFamily: fam),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: acc, selectionColor: tint(t.field, 0.35)),
    );
  }
}

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
