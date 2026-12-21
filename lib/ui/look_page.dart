import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/platform.dart';
import '../core/paths.dart';
import 'common.dart';
import 'look.dart';
import 'widgets.dart';

/// Appearance: themes, colours, accent, font, corners, density (DESIGN.md "Appearance").
class LookPage extends StatefulWidget {
  const LookPage({super.key, this.embedded = false, this.part});

  /// Just the settings (no page heading), for the phone's Settings tab.
  final bool embedded;

  /// Phone Settings shows one part per page: 'themes', 'colours', 'font' or 'shape'.
  final String? part;
  @override
  State<LookPage> createState() => _LookPageState();
}

class _LookPageState extends State<LookPage> {
  Look get L => Look.I;

  @override
  Widget build(BuildContext context) {
    if (isPhone || widget.embedded) {
      // The phone: one column, everything full width. The whole app is the preview.
      return ListenableBuilder(
        listenable: L,
        builder: (context, _) {
          final parts = switch (widget.part) {
            'themes' => [_themes(fill: false), _reset()],
            'colours' => [_background(), _accent()],
            'font' => [_font()],
            'shape' => [_shape()],
            _ => [_themes(fill: false), _background(), _accent(), _font(), _shape(), _reset()],
          };
          if (widget.embedded) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts);
          return Container(
            color: tk.ground,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const PageHeader('Appearance', 'Colours, accent, font and sizes'),
              Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: parts)),
            ]),
          );
        },
      );
    }
    return ListenableBuilder(
      listenable: L,
      builder: (context, _) => Container(
        color: tk.ground,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PageHeader('Appearance', 'Colours, accent, font and sizes. Everything applies as you change it.', trailing: [
            Btn('Reset to default', kind: BtnKind.dangerGhost, onTap: () async {
              if (await confirm(context, 'Reset the look?', 'Back to Obsidian, Lime → Teal, Inter, Standard corners and Compact. Saved themes stay.', confirmLabel: 'Reset', danger: true)) {
                L.resetToDefault();
              }
            }),
          ]),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 280, child: _themes()),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: [
                  _preview(),
                  _background(),
                  _accent(),
                  _font(),
                  _shape(),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _card(String title, List<Widget> children, {String? sub}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(w: FontWeight.w700)),
          if (sub != null) Text(sub, style: ts(c: tk.faint, size: 12)),
          const SizedBox(height: 10),
          ...children,
        ]),
      );

  Widget _swatches(ThemeSpec s) => Row(children: [
        for (final c in [s.t.ground, s.t.panel, s.t.raised]) Container(width: 14, height: 22, color: c),
        Container(width: 22, height: 22, decoration: BoxDecoration(gradient: LinearGradient(colors: s.accent.length == 1 ? [s.accent.first, s.accent.first] : s.accent))),
      ]);

  /// A slider with its value: 200 wide on the PC; on the phone it takes the whole row.
  Widget _slider(double value, double min, double max, int divisions, ValueChanged<double> onChanged, String text, {String? label}) {
    final slider = Slider(value: value, min: min, max: max, divisions: divisions, onChanged: onChanged);
    final t = Text(text, style: ts(tab: true));
    if (isPhone) {
      return Row(children: [
        if (label != null) Text(label, style: ts(c: tk.sec)),
        Expanded(child: slider),
        t,
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (label != null) Text(label, style: ts(c: tk.sec)),
      SizedBox(width: 200, child: slider),
      t,
    ]);
  }

  /// A row on the PC; on the phone the parts wrap onto more lines instead of running off the side.
  Widget _flow(List<Widget> kids) =>
      isPhone ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 6, children: kids) : Row(children: kids);

  Widget _reset() => Align(
        alignment: Alignment.centerLeft,
        child: Btn('Reset to default', kind: BtnKind.dangerGhost, onTap: () async {
          if (await confirm(context, 'Reset the look?', 'Back to the default colours, font and sizes. Saved themes stay.', confirmLabel: 'Reset', danger: true)) {
            L.resetToDefault();
          }
        }),
      );

  Widget _themeList(bool fill, List<Widget> kids) => fill ? Expanded(child: ListView(children: kids)) : Column(children: kids);

  Widget _themes({bool fill = true}) {
    final all = [ThemeSpec.defaults(), ...ThemeSpec.builtIns(), ...L.saved];
    return Container(
      margin: fill ? const EdgeInsets.fromLTRB(12, 0, 0, 12) : const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
      child: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [Text('Themes', style: ts(w: FontWeight.w700))])),
        _themeList(fill, [
            for (final s in all)
              Hoverable(
                builder: (h) {
                  final isDefault = identical(s, all.first);
                  // Themes that come with Docket can be copied or exported, not changed.
                  final builtIn = !isDefault && !L.saved.contains(s);
                  final active = L.active == s.name;
                  final edited = active && L.editedFrom(s);
                  return GestureDetector(
                    onTap: () => isDefault ? L.resetToDefault() : L.use(s),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: active ? lk.tint(tk.panel, 0.12) : (h ? tk.raised : null),
                        borderRadius: BorderRadius.circular(lk.rControl),
                        border: Border.all(color: active ? lk.outline : Colors.transparent),
                      ),
                      child: Row(children: [
                        _swatches(s),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(s.name, style: ts(w: FontWeight.w600), overflow: TextOverflow.ellipsis),
                            Text('${s.font}${edited ? ' · edited' : ''}', style: ts(size: 12, c: tk.faint)),
                          ]),
                        ),
                        if (!isDefault && (h || isPhone))
                          Builder(
                            builder: (b) => IconBtn(Icons.more_horiz, size: 15, box: 24, onTap: () async {
                              final r = await menuAt(b, [
                                if (edited && !builtIn) ('Update with the current look', Icons.save_outlined, 'update'),
                                if (!builtIn) ('Rename', Icons.edit_outlined, 'rename'),
                                ('Duplicate', Icons.copy, 'dup'),
                                ('Export', Icons.download_outlined, 'export'),
                                if (!builtIn) ('Delete', Icons.delete_outline, 'delete'),
                              ]);
                              if (!mounted) return;
                              switch (r) {
                                case 'update':
                                  L.updateSaved(s);
                                case 'rename':
                                  final n = await ask(context, 'Rename theme', initial: s.name, confirmLabel: 'Save');
                                  if (n != null && n.isNotEmpty) {
                                    if (L.active == s.name) L.active = n;
                                    s.name = n;
                                    L.save();
                                  }
                                case 'dup':
                                  L.saved.add(s.copy(name: '${s.name} copy'));
                                  L.save();
                                case 'export':
                                  _export(s);
                                case 'delete':
                                  if (await confirm(context, 'Delete "${s.name}"?', 'The theme is removed from this list. The current look stays as it is.', confirmLabel: 'Delete', danger: true)) {
                                    L.saved.remove(s);
                                    if (L.active == s.name) L.active = null;
                                    L.save();
                                  }
                              }
                            }),
                          ),
                      ]),
                    ),
                  );
                },
              ),
          ]),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            Btn('Save as theme…', dense: true, onTap: () async {
              final n = await ask(context, 'Save the current look as a theme', initial: L.active == 'Default' || L.active == null ? 'My theme' : L.active!, confirmLabel: 'Save');
              if (n != null && n.isNotEmpty) L.saveAs(n);
            }),
            Btn('Import…', dense: true, onTap: () async {
              final f = await FilePicker.pickFile(type: FileType.any);
              final path = f?.path;
              if (path == null) return;
              try {
                final s = ThemeSpec.fromJson(jsonDecode(File(path).readAsStringSync()) as Map, fallbackName: p.basenameWithoutExtension(path).replaceAll('.theme', ''));
                L.saved.add(s);
                L.use(s);
                toast('Theme "${s.name}" imported');
              } catch (_) {
                toast('That file isn\'t a theme file.', ToastKind.error);
              }
            }),
            Btn('Export…', dense: true, onTap: () => _export(L.cur)),
          ]),
        ),
      ]),
    );
  }

  void _export(ThemeSpec s) {
    final dir = Directory(AppPaths.I.exports)..createSync(recursive: true);
    final path = uniquePath(p.join(dir.path, '${safeFileName(s.name)}.theme.json'));
    File(path).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(s.toJson()));
    toastAction('Saved ${p.basename(path)}', 'Open folder', () => openPath(dir.path));
  }

  Widget _preview() => _card('Preview', [
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Btn.primary('Main button', onTap: () {}),
          Btn('Button', onTap: () {}),
          Btn.ghost('Ghost', onTap: () {}),
          Btn('Delete', kind: BtnKind.dangerGhost, onTap: () {}),
          Drop<String>(value: 'a', items: const [('a', 'A choice'), ('b', 'Another')], onChanged: (_) {}),
          Checkbox(value: true, onChanged: (_) {}),
          Seg<String>(value: 'one', items: const [('one', 'One'), ('two', 'Two')], onChanged: (_) {}),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          SizedBox(width: 200, child: Progress(value: 0.58)),
          const SizedBox(width: 8),
          Text('58%', style: ts(tab: true, w: FontWeight.w600)),
          const SizedBox(width: 16),
          TagChip('Done', tk.ok),
          const SizedBox(width: 6),
          TagChip('Needs attention', tk.warn),
          const SizedBox(width: 6),
          TagChip('Failed', tk.danger),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          TickCircle(done: false, priority: 1),
          const SizedBox(width: 8),
          Text('A task', style: ts()),
          const SizedBox(width: 8),
          Text('Today', style: ts(size: 12, c: tk.ok)),
          const SizedBox(width: 20),
          Text('Secondary text', style: ts(c: tk.sec)),
          const SizedBox(width: 12),
          Text('Faint text', style: ts(c: tk.faint)),
        ]),
      ]);

  Widget _colourBox(Color c, VoidCallback onTap, {double size = 26, bool selected = false, String? tip}) => Tooltip(
        message: tip ?? colorHex(c),
        child: GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(lk.rControl - 1),
                border: Border.all(color: selected ? lk.outline : tk.line2, width: selected ? 2 : 1),
              ),
            ),
          ),
        ),
      );

  Widget _background() {
    final m = L.cur.t.toMap();
    return _card('Background', [
      LayoutBuilder(builder: (context, box) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in backgrounds.entries)
          GestureDetector(
            onTap: () => L.edit((c) => c.t = e.value),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                // Two to a row on the phone, so the names fit.
                width: isPhone ? (box.maxWidth - 8) / 2 : 108,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: e.value.panel,
                  borderRadius: BorderRadius.circular(lk.rControl),
                  border: Border.all(color: colorHex(L.cur.t.ground) == colorHex(e.value.ground) ? lk.outline : tk.line2, width: 2),
                ),
                child: Row(children: [
                  Container(width: 14, height: 14, color: e.value.ground),
                  Container(width: 14, height: 14, color: e.value.raised),
                  const SizedBox(width: 6),
                  Expanded(child: Text(e.key, style: TextStyle(fontSize: isPhone ? 13 : 11.5, color: e.value.text, fontFamily: L.family), overflow: TextOverflow.ellipsis)),
                ]),
              ),
            ),
          ),
      ])),
      const SizedBox(height: 12),
      Wrap(spacing: 14, runSpacing: 6, children: [
        for (final k in [...Tokens.keys, ...Tokens.stateKeys])
          SizedBox(
            width: isPhone ? double.infinity : 230,
            child: Row(children: [
              _colourBox(m[k]!, () async {
                final r = await pickColour(context, m[k]!, tokenLabels[k]!);
                if (r != null) {
                  L.edit((c) {
                    final mm = c.t.toMap()..[k] = r;
                    c.t = Tokens.fromMap(mm, c.t);
                  });
                }
              }),
              const SizedBox(width: 8),
              Expanded(child: Text(tokenLabels[k]!, style: ts(size: 12, c: tk.sec))),
              Text(colorHex(m[k]!), style: ts(size: 11.5, mono: true, c: tk.faint)),
            ]),
          ),
      ]),
      const SizedBox(height: 8),
      Text('Text contrast on panels: ${contrast(L.t.text, L.t.panel).toStringAsFixed(1)} · secondary ${contrast(L.t.sec, L.t.panel).toStringAsFixed(1)} · faint ${contrast(L.t.faint, L.t.panel).toStringAsFixed(1)} (4.5 or more reads well)',
          style: ts(size: 12, c: [L.t.text, L.t.sec, L.t.faint].any((c) => contrast(c, L.t.panel) < 4.5) ? tk.warn : tk.faint)),
    ]);
  }

  Widget _accent() {
    final cur = L.cur;
    return _card('Accent', [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in accentPresets.entries)
          Tooltip(
            message: e.key,
            child: GestureDetector(
              onTap: () => L.edit((c) => c.accent = [...e.value]),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Container(
                  width: 44,
                  height: 26,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: e.value.length == 1 ? [e.value.first, e.value.first] : e.value),
                    borderRadius: BorderRadius.circular(lk.rControl),
                    border: Border.all(color: cur.accent.map(colorHex).join() == e.value.map(colorHex).join() ? tk.text : Colors.transparent, width: 2),
                  ),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 12),
      _flow([
        Text('Colours', style: ts(c: tk.sec)),
        const SizedBox(width: 12),
        for (var i = 0; i < cur.accent.length; i++) ...[
          _colourBox(cur.accent[i], () async {
            final r = await pickColour(context, cur.accent[i], 'Accent colour ${i + 1}');
            if (r != null) L.edit((c) => c.accent[i] = r);
          }),
          if (cur.accent.length > 1)
            IconBtn(Icons.remove, size: 13, box: 22, tooltip: 'Remove this colour', onTap: () => L.edit((c) => c.accent.removeAt(i))),
          const SizedBox(width: 6),
        ],
        if (cur.accent.length < 4) IconBtn(Icons.add, tooltip: 'Add a colour', onTap: () => L.edit((c) => c.accent.add(c.accent.last))),
        const SizedBox(width: 16),
        Container(width: isPhone ? 120 : 140, height: 22, decoration: BoxDecoration(gradient: lk.grad, borderRadius: BorderRadius.circular(lk.rControl))),
      ]),
      FormRow('Direction', Row(children: [
        Expanded(child: Slider(value: cur.angle, min: 0, max: 360, divisions: 72, onChanged: (v) => L.edit((c) => c.angle = v))),
        SizedBox(width: 50, child: Text('${cur.angle.round()}°', style: ts(tab: true))),
      ])),
      FormRow('Text on it', _flow([
        Seg<String>(value: cur.onAccent, items: const [('auto', 'Auto'), ('dark', 'Dark'), ('light', 'Light')], onChanged: (v) => L.edit((c) => c.onAccent = v)),
        const SizedBox(width: 12),
        Text('Contrast ${L.onAccContrast.toStringAsFixed(1)}${L.onAccContrast < 4.5 ? ' · below 4.5, may be hard to read' : ''}', style: ts(size: 12, c: L.onAccContrast < 4.5 ? tk.warn : tk.faint)),
      ])),
      FormRow('Outline', _flow([
        _colourBox(lk.outline, () async {
          final r = await pickColour(context, lk.outline, 'Outline colour');
          if (r != null) L.edit((c) => c.outlineColour = colorHex(r));
        }),
        const SizedBox(width: 8),
        Btn.ghost('Use the accent', dense: true, onTap: () => L.edit((c) => c.outlineColour = '')),
        const SizedBox(width: 12),
        if (!isPhone) _slider(cur.outlineWidth, 1, 4, 3, (v) => L.edit((c) => c.outlineWidth = v), '${cur.outlineWidth.round()} px', label: 'Width'),
      ])),
      if (isPhone) FormRow('Outline width', _slider(cur.outlineWidth, 1, 4, 3, (v) => L.edit((c) => c.outlineWidth = v), '${cur.outlineWidth.round()} px')),
      FormRow('Highlight', Row(children: [
        _colourBox(lk.highlight, () async {
          final r = await pickColour(context, lk.highlight, 'Highlight colour');
          if (r != null) L.edit((c) => c.highlightColour = colorHex(r));
        }),
        const SizedBox(width: 8),
        Btn.ghost('Use the accent', dense: true, onTap: () => L.edit((c) => c.highlightColour = '')),
      ])),
    ]);
  }

  Widget _font() {
    final cur = L.cur;
    Widget fontRow(String f, String note) => Hoverable(
          builder: (h) => GestureDetector(
            onTap: () => L.edit((c) => c.font = f),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: cur.font == f ? lk.tint(tk.panel, 0.12) : (h ? tk.raised : null),
                borderRadius: BorderRadius.circular(lk.rControl),
              ),
              child: Row(children: [
                Expanded(child: Text(f, style: TextStyle(fontFamily: f, fontSize: 14, color: tk.text))),
                Text(note, style: ts(size: 12, c: tk.faint)),
              ]),
            ),
          ),
        );
    return _card('Font', [
      for (final f in bundledFonts) fontRow(f, 'built in'),
      if (!isPhone)
        for (final f in systemFonts) fontRow(f, Platform.isWindows ? 'on this computer, if installed' : 'Windows only'),
      for (final f in L.addedFonts.keys) fontRow(f, 'added'),
      const SizedBox(height: 8),
      _flow([
        Btn('Add font…', icon: Icons.add, dense: true, onTap: () async {
          final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['ttf', 'otf']);
          if (r.isEmpty) return;
          final paths = [for (final f in r) if (f.path != null) f.path!];
          final guess = p.basenameWithoutExtension(paths.first).split(RegExp(r'[-_ ]')).first;
          if (!mounted) return;
          final name = await ask(context, 'Font name', body: 'The name to list it under.', initial: guess, confirmLabel: 'Add font');
          if (name == null || name.isEmpty) return;
          await L.addFont(name, paths);
          L.edit((c) => c.font = name);
        }),
        const SizedBox(width: 16),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Text size', style: ts(c: tk.sec)),
          const SizedBox(width: 8),
          Seg<double>(value: cur.fontSize, items: const [(12, '12'), (13, '13'), (14, '14'), (15, '15')], onChanged: (v) => L.edit((c) => c.fontSize = v)),
        ]),
      ]),
    ]);
  }

  Widget _shape() {
    final cur = L.cur;
    String? corner() {
      for (final e in cornerPresets.entries) {
        if (e.value.$1 == cur.rControl && e.value.$2 == cur.rPanel) return e.key;
      }
      return null;
    }

    String? dens() {
      for (final e in densityPresets.entries) {
        if (e.value.$1 == cur.hControl && e.value.$2 == cur.hRow) return e.key;
      }
      return null;
    }

    return _card('Shape, spacing and buttons', [
      FormRow('Corners', Wrap(spacing: 6, children: [
        for (final e in cornerPresets.entries) Pill(e.key, active: corner() == e.key, onTap: () => L.edit((c) {
              c.rControl = e.value.$1;
              c.rPanel = e.value.$2;
            })),
      ])),
      if (isPhone) ...[
        FormRow('Control corners', _slider(cur.rControl, 0, 16, 16, (v) => L.edit((c) => c.rControl = v), '${cur.rControl.round()} px')),
        FormRow('Panel corners', _slider(cur.rPanel, 0, 24, 24, (v) => L.edit((c) => c.rPanel = v), '${cur.rPanel.round()} px')),
      ] else
        FormRow('Controls', Row(children: [
          _slider(cur.rControl, 0, 16, 16, (v) => L.edit((c) => c.rControl = v), '${cur.rControl.round()} px'),
          const SizedBox(width: 16),
          _slider(cur.rPanel, 0, 24, 24, (v) => L.edit((c) => c.rPanel = v), '${cur.rPanel.round()} px', label: 'Panels'),
        ])),
      FormRow('Density', Wrap(spacing: 6, children: [
        for (final e in densityPresets.entries) Pill(e.key, active: dens() == e.key, onTap: () => L.edit((c) {
              c.hControl = e.value.$1;
              c.hRow = e.value.$2;
            })),
      ])),
      if (isPhone) ...[
        FormRow('Control height', _slider(cur.hControl, 24, 44, 20, (v) => L.edit((c) => c.hControl = v), '${cur.hControl.round()} px')),
        FormRow('Row height', _slider(cur.hRow, 20, 40, 20, (v) => L.edit((c) => c.hRow = v), '${cur.hRow.round()} px')),
      ] else
        FormRow('Heights', Row(children: [
          _slider(cur.hControl, 24, 44, 20, (v) => L.edit((c) => c.hControl = v), 'controls ${cur.hControl.round()} px'),
          const SizedBox(width: 16),
          _slider(cur.hRow, 20, 40, 20, (v) => L.edit((c) => c.hRow = v), 'rows ${cur.hRow.round()} px'),
        ])),
      FormRow('Buttons', Seg<String>(value: cur.buttons, items: const [('flat', 'Flat'), ('glow', 'Glow')], onChanged: (v) => L.edit((c) => c.buttons = v))),
    ]);
  }
}
