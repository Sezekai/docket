import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../core/dates.dart';
import '../core/jobs.dart' show formatDuration;
import '../core/model.dart';
import '../core/paths.dart';
import '../core/quickadd.dart';
import '../core/settings.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../core/sync_service.dart';
import '../core/updates.dart';
import 'look.dart';
import 'widgets.dart';

Store get st => Store.I;
Settings get cfg => Settings.I;

/// Todoist's priority colours (p1 red, p2 orange, p3 blue, p4 none).
Color priColor(int p) => switch (p) {
      1 => const Color(0xFFE5484D),
      2 => const Color(0xFFF2994A),
      3 => const Color(0xFF4A8CF2),
      _ => tk.faint,
    };

Color recColor(String hex) => hexColor(hex);

/// A due date's colour: overdue red, today green, tomorrow orange, this week violet.
Color dueColor(Due d) {
  final today = Day.today();
  final gap = d.date.diff(today);
  final overdue = d.time != null ? d.at.isBefore(DateTime.now()) : gap < 0;
  if (overdue) return tk.danger;
  if (gap == 0) return tk.ok;
  if (gap == 1) return const Color(0xFFF2994A);
  if (gap < 7) return const Color(0xFFA78BFA);
  return tk.sec;
}

String dueText(Due d, {bool withTime = true}) {
  final base = dayLabel(d.date);
  if (!withTime || d.time == null) return base;
  return '$base ${timeLabel(d.time!, h24: cfg.h24)}';
}

String whenText(int ms, {bool seconds = false}) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final day = Day.of(d);
  final t = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}${seconds ? ':${d.second.toString().padLeft(2, '0')}' : ''}';
  return '${dayLabel(day)}${day.y == DateTime.now().year ? '' : ''} $t';
}

String fullWhen(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${fullDayLabel(Day.of(d))} at ${timeLabel('${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}', h24: cfg.h24)}';
}

String money(double v, String cur) {
  final sym = switch (cur) { 'GBP' => '£', 'USD' => '\$', 'EUR' => '€', 'JPY' => '¥', _ => '' };
  final s = v.toStringAsFixed(v == v.roundToDouble() && v.abs() >= 100 ? 0 : 2);
  final parts = s.split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  final txt = parts.length > 1 ? '$whole.${parts[1]}' : whole;
  return sym.isEmpty ? '$txt $cur' : '$sym$txt';
}

// ---------------- task actions ----------------

void completeTask(Task t) {
  final recurring = t.due?.recurring ?? false;
  st.complete(t);
  // On the phone, no popup: undo is in History if needed.
  if (isPhone) return;
  final nt = st.task(t.id)!;
  toastAction(
    recurring && !nt.done ? '"${t.title}" done · next ${dueText(nt.due!, withTime: false)}' : '"${t.title}" completed',
    'Undo',
    () => st.undo(),
  );
}

void toggleDone(Task t) => t.done ? st.uncomplete(t) : completeTask(t);

Future<void> deleteWithConfirm(BuildContext context, Rec r) async {
  final what = switch (r) {
    Task t => 'the task "${t.title}"${st.descendants(t.id).isEmpty ? '' : ' and its ${st.descendants(t.id).length} sub-tasks'}',
    Project pr => 'the project "${pr.name}" and its ${st.tasks.where((t) => t.project == pr.id).length} tasks',
    Section s => 'the section "${s.name}" and its ${st.tasks.where((t) => t.section == s.id).length} tasks',
    Label l => 'the label "${l.name}" (tasks keep everything else)',
    Filter f => 'the filter "${f.name}"',
    Contract c => '"${c.name}"',
    _ => '"${r.title}"',
  };
  final ok = await confirm(context, 'Delete?', 'This deletes $what. It stays in the history, where it can be restored, and Ctrl+Z brings it back now.',
      confirmLabel: 'Delete', danger: true);
  if (!ok) return;
  st.delete(r);
  toastAction('Deleted "${r.title}"', 'Undo', () => st.undo());
}

/// A toast with one action button ("Undo").
void toastAction(String msg, String action, VoidCallback onTap) => Toasts.I.showAction(msg, action, onTap);

extension ToastAction on Toasts {
  void showAction(String msg, String action, VoidCallback onTap) {
    actions[msg] = (action, onTap);
    show(msg, ToastKind.ok);
  }
}

// ---------------- popups ----------------

/// Opens [builder] as a pop-up next to the widget with [anchor]'s context.
Future<T?> popupAt<T>(BuildContext anchor, Widget Function(BuildContext context) builder, {double width = 300, bool above = false}) {
  if (isPhone) return _phoneSheet<T>(anchor, builder);
  final box = anchor.findRenderObject() as RenderBox?;
  final overlay = Navigator.of(anchor).overlay!.context.findRenderObject() as RenderBox;
  final rect = box == null ? Rect.zero : box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, _, _) {
      final mq = MediaQuery.of(ctx);
      final screen = Size(mq.size.width, mq.size.height - mq.viewInsets.bottom);
      var left = rect.left;
      if (left + width > screen.width - 8) left = screen.width - width - 8;
      if (left < 8) left = 8;
      final below = rect.bottom + 4;
      final spaceBelow = screen.height - below - 8;
      final spaceAbove = rect.top - 12;
      final goUp = above || (spaceBelow < 320 && spaceAbove > spaceBelow);
      return Stack(
        children: [
          Positioned(
            left: left,
            top: goUp ? null : below,
            bottom: goUp ? screen.height - rect.top + 4 : null,
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: goUp ? spaceAbove : spaceBelow),
              child: Material(
                color: tk.panel,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(lk.rPanel), side: BorderSide(color: tk.line2)),
                elevation: 12,
                shadowColor: Colors.black,
                clipBehavior: Clip.antiAlias,
                child: builder(ctx),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );
}

/// On the phone, pickers and menus come up from the bottom as a sheet: the
/// keyboard closes first so they get the whole screen, and if a picker's own
/// search box brings the keyboard back, the sheet rides up above it and
/// shrinks to fit. It never goes under the keyboard or the navigation bar.
Future<T?> _phoneSheet<T>(BuildContext anchor, Widget Function(BuildContext context) builder) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
    context: anchor,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final mq = MediaQuery.of(ctx);
      final kb = mq.viewInsets.bottom;
      final room = mq.size.height - kb - mq.padding.top - 24;
      return Padding(
        padding: EdgeInsets.only(bottom: kb > 0 ? kb : mq.viewPadding.bottom),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 600, maxHeight: (kb > 0 ? room : room * 0.85).clamp(200.0, double.infinity)),
            child: Material(
              color: tk.panel,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(lk.rPanel + 4), bottom: Radius.circular(kb > 0 ? 0 : lk.rPanel)),
                  side: BorderSide(color: tk.line2)),
              clipBehavior: Clip.antiAlias,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // A grab handle, like other phone sheets.
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 8, bottom: 4),
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(color: tk.line2, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                Flexible(child: builder(ctx)),
              ]),
            ),
          ),
        ),
      );
    },
  );
}

/// A row in a pop-up menu.
class MenuRow extends StatelessWidget {
  const MenuRow(this.label, {super.key, this.icon, this.onTap, this.trailing, this.color, this.selected = false, this.iconColor});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;
  final Color? iconColor;
  final bool selected;
  @override
  Widget build(BuildContext context) => Hoverable(
        builder: (h) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: MouseRegion(
            cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
            child: Container(
              height: lk.hControl + 2,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              color: selected ? lk.tint(tk.panel, 0.12) : (h && onTap != null ? tk.raised2 : null),
              child: Row(
                children: [
                  if (icon != null) ...[Icon(icon, size: 16 * sc, color: iconColor ?? color ?? tk.sec), const SizedBox(width: 10)],
                  Expanded(child: Text(label, style: ts(c: color ?? tk.text), overflow: TextOverflow.ellipsis)),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      );
}

class MenuLine extends StatelessWidget {
  const MenuLine({super.key});
  @override
  Widget build(BuildContext context) => Container(height: 1, color: tk.line, margin: const EdgeInsets.symmetric(vertical: 4));
}

Future<String?> menuAt(BuildContext anchor, List<(String, IconData?, String)> items, {double width = 230, String? danger}) {
  return popupAt<String>(
    anchor,
    (c) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final it in items)
            if (it.$3 == '-')
              const MenuLine()
            else
              MenuRow(it.$1, icon: it.$2, color: it.$3 == danger || it.$3 == 'delete' ? tk.danger : null, onTap: () => Navigator.pop(c, it.$3)),
        ],
      ),
    ),
    width: width,
  );
}

// ---------------- splitters ----------------

/// A thin handle that drags a side panel wider or narrower.
class Splitter extends StatefulWidget {
  const Splitter({super.key, required this.onDrag, this.onEnd});
  final ValueChanged<double> onDrag;
  final VoidCallback? onEnd;
  @override
  State<Splitter> createState() => _SplitterState();
}

class _SplitterState extends State<Splitter> {
  bool h = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => h = true),
        onExit: (_) => setState(() => h = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) => widget.onEnd?.call(),
          child: SizedBox(width: 6, child: Center(child: Container(width: 1, color: h ? lk.acc : tk.line))),
        ),
      );
}

// ---------------- text ----------------

/// Light Markdown, as Todoist allows in titles and descriptions:
/// **bold**, *italic*, `code`, [links](url), bare links, ~~strike~~.
TextSpan markdownSpan(String text, TextStyle base, {bool links = true}) {
  final spans = <InlineSpan>[];
  final re = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?!\w)|`([^`]+)`|~~(.+?)~~|\[([^\]]+)\]\(([^)\s]+)\)|(https?://[^\s)]+)');
  var i = 0;
  for (final m in re.allMatches(text)) {
    if (m.start > i) spans.add(TextSpan(text: text.substring(i, m.start)));
    if (m.group(1) != null || m.group(2) != null) {
      spans.add(TextSpan(text: m.group(1) ?? m.group(2), style: const TextStyle(fontWeight: FontWeight.w700)));
    } else if (m.group(3) != null) {
      spans.add(TextSpan(text: m.group(3), style: const TextStyle(fontStyle: FontStyle.italic)));
    } else if (m.group(4) != null) {
      spans.add(TextSpan(text: m.group(4), style: TextStyle(fontFamily: 'JetBrains Mono', backgroundColor: tk.raised, fontSize: (base.fontSize ?? 13) - 1)));
    } else if (m.group(5) != null) {
      spans.add(TextSpan(text: m.group(5), style: const TextStyle(decoration: TextDecoration.lineThrough)));
    } else {
      final label = m.group(6) ?? m.group(8)!;
      final url = m.group(7) ?? m.group(8)!;
      spans.add(TextSpan(
        text: label,
        style: TextStyle(color: links ? lk.acc : null, decoration: links ? TextDecoration.underline : null, decorationColor: lk.acc),
        recognizer: links ? (TapGestureRecognizer()..onTap = () => openUrl(url)) : null,
        mouseCursor: links ? SystemMouseCursors.click : null,
      ));
    }
    i = m.end;
  }
  if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
  return TextSpan(style: base, children: spans);
}

String plainMarkdown(String s) => s
    .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'\*\*|__|~~|`'), '')
    .replaceAllMapped(RegExp(r'(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?!\w)'), (m) => m[1]!);

Future<void> openUrl(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    toast('That link couldn\'t be opened.', ToastKind.error);
  }
}

Future<void> openPath(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.start('explorer', [path]);
    } else {
      await Process.start('xdg-open', [path]);
    }
  } catch (_) {
    toast('That couldn\'t be opened.', ToastKind.error);
  }
}

String attachmentPath(Map file) => p.join(AppPaths.I.attachments, file['path'] as String);

/// Copies a file into the attachments folder. Returns the record for it.
Future<Map<String, Object?>?> attachFile(String src, String prefix) async {
  if (!AppPaths.I.ensureAttachments()) {
    toast('The attachments folder ${AppPaths.I.attachments} can\'t be reached. Is its drive connected?', ToastKind.error);
    return null;
  }
  final name = p.basename(src);
  final rel = p.join(prefix, '${DateTime.now().millisecondsSinceEpoch}-${safeFileName(name)}');
  final dest = p.join(AppPaths.I.attachments, rel);
  await Directory(p.dirname(dest)).create(recursive: true);
  await File(src).copy(dest);
  return {'name': name, 'path': rel, 'size': await File(dest).length(), 'mime': _mime(name)};
}

String _mime(String name) {
  final e = p.extension(name).toLowerCase();
  return switch (e) {
    '.png' => 'image/png',
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.gif' => 'image/gif',
    '.webp' => 'image/webp',
    '.pdf' => 'application/pdf',
    '.txt' => 'text/plain',
    _ => 'application/octet-stream',
  };
}

bool isImage(Map file) => (file['mime'] as String? ?? '').startsWith('image/') ||
    RegExp(r'\.(png|jpe?g|gif|webp|bmp)$', caseSensitive: false).hasMatch(file['name'] as String? ?? '');

/// A small round colour dot.
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 9});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// The round tick box, coloured by priority (as in Todoist).
class TickCircle extends StatelessWidget {
  const TickCircle({super.key, required this.done, required this.priority, this.onTap, this.size = 18, this.recurring = false});
  final bool done;
  final int priority;
  final VoidCallback? onTap;
  final double size;
  final bool recurring;
  @override
  Widget build(BuildContext context) {
    // Written for 13 px text; grows with the text size.
    final size = this.size * sc;
    final c = priColor(priority);
    return Hoverable(
      builder: (h) => GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? c.withValues(alpha: priority == 4 ? 0.5 : 0.9) : c.withValues(alpha: priority == 4 ? 0.0 : 0.12),
              border: Border.all(color: priority == 4 ? tk.sec : c, width: 1.6),
            ),
            child: (done || h)
                ? Icon(Icons.check, size: size - 6, color: done ? (lk.light ? Colors.white : Colors.black) : c)
                : null,
          ),
        ),
      ),
    );
  }
}

/// Bold title + one-line description, as at the top of each screen.
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, this.desc, {super.key, this.leading, this.trailing, this.maxWidth});

  /// Lines the header up with a centred list below it.
  final double? maxWidth;
  final String title;
  final String desc;
  final Widget? leading;
  final List<Widget>? trailing;
  @override
  Widget build(BuildContext context) {
    if (isPhone) return _phone(context);
    // Like Todoist: the page's buttons sit along the top on the right, then the
    // big title (with its count underneath) lines up with the list below it,
    // with a clear gap above and below.
    final buttons = Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 0),
      child: SizedBox(
        height: lk.hControl + 4,
        child: trailing == null
            ? const HeaderScope(child: Row(children: [Spacer(), HeaderSyncButton()]))
            : Row(children: [
                const Spacer(),
                Flexible(
                  flex: 0,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: HeaderScope(child: Row(mainAxisSize: MainAxisSize.min, children: [...trailing!, const SizedBox(width: 8), const HeaderSyncButton()])),
                  ),
                ),
              ]),
      ),
    );
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: 10)],
          Flexible(child: Text(title, style: ts(size: 26, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        if (desc.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(desc, style: ts(c: tk.faint), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      buttons,
      if (maxWidth == null) head else Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth! + 32), child: head)),
    ]);
  }
}

extension on PageHeader {
  /// The phone: a back arrow when there's somewhere to go back to, the title
  /// (wrapping, never cut off), the sync button, and the page's buttons
  /// underneath, wrapping onto more lines rather than scrolling sideways.
  Widget _phone(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(canPop ? 4 : 18, 8, 8, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (canPop) IconButton(icon: Icon(Icons.arrow_back, color: tk.text), iconSize: 24, onPressed: () => Navigator.of(context).maybePop()),
          if (leading != null) ...[leading!, const SizedBox(width: 10)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: ts(size: 24, w: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
              if (desc.isNotEmpty) Text(desc, style: ts(c: tk.faint)),
            ]),
          ),
          const HeaderSyncButton(),
        ]),
        if (trailing != null && trailing!.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(canPop ? 12 : 0, 8, 8, 0),
            child: Wrap(spacing: 8, runSpacing: 8, children: trailing!),
          ),
      ]),
    );
  }
}

/// A row of filters/search that fits any screen: on the PC a plain row; on
/// the phone the stretchy parts (like search) get a full line each and the
/// rest wrap onto as many lines as they need. Never scrolls sideways.
Widget fitBar(List<Widget> kids) {
  if (!isPhone) return Row(children: kids);
  final lines = <Widget>[];
  var wrap = <Widget>[];
  void flush() {
    if (wrap.isNotEmpty) lines.add(Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: wrap));
    wrap = [];
  }

  for (final k in kids) {
    if (k is SizedBox && k.child == null) continue;
    if (k is Expanded || k is Flexible) {
      flush();
      lines.add((k as Flexible).child);
    } else {
      wrap.add(k);
    }
  }
  flush();
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    for (var i = 0; i < lines.length; i++) ...[if (i > 0) const SizedBox(height: 8), lines[i]],
  ]);
}

/// What the sync button does when sync isn't set up (the phone opens its Settings tab).
VoidCallback openSyncSettings = () {};

/// Sync, top right of every page: its state at a glance, tap to sync now.
/// While it runs: a ring with the %, and the time taken and left on hover.
class HeaderSyncButton extends StatelessWidget {
  const HeaderSyncButton({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SyncService.I,
        builder: (_, _) {
          final sv = SyncService.I;
          final box = isPhone ? 44.0 : lk.hControl;
          final icon = isPhone ? 24.0 : 18 * sc;
          if (sv.running) {
            final f = sv.fraction;
            final left = sv.timeLeft;
            return Tooltip(
              message: '${sv.detail}\n${formatDuration(sv.elapsed)} gone${left == null ? '' : ' · ${formatDuration(left)} left'}',
              child: Container(
                height: box,
                decoration: isPhone ? null : BoxDecoration(color: tk.raised, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: tk.line2)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(width: icon - 4, height: icon - 4, child: CircularProgressIndicator(strokeWidth: 2.4, value: f, color: lk.acc)),
                    const SizedBox(width: 6),
                    Text(f == null ? '…' : '${(f * 100).floor()}%', style: ts(c: tk.sec, tab: true)),
                  ]),
                ),
              ),
            );
          }
          final bad = sv.connected && sv.prefs.lastError != null;
          final tip = !sv.connected ? 'Sync is off. Tap to set it up.' : (bad ? sv.prefs.lastError! : '${sv.status()} · tap to sync now');
          if (!isPhone) {
            return IconBtn(
              !sv.connected ? Icons.cloud_off_outlined : (bad ? Icons.sync_problem : Icons.cloud_done_outlined),
              tooltip: tip,
              color: bad ? tk.danger : null,
              onTap: () => sv.connected ? sv.syncNow(manual: true) : openSyncSettings(),
            );
          }
          return Tooltip(
            message: tip,
            child: InkResponse(
              radius: box / 2,
              onTap: () => sv.connected ? sv.syncNow(manual: true) : openSyncSettings(),
              child: SizedBox(
                width: box,
                height: box,
                child: Icon(
                  !sv.connected ? Icons.cloud_off_outlined : (bad ? Icons.sync_problem : Icons.cloud_done_outlined),
                  size: icon,
                  color: bad ? tk.danger : (sv.connected ? tk.sec : tk.faint),
                ),
              ),
            ),
          );
        },
      );
}

/// Section heading inside a page.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.sub, this.trailing});
  final String text;
  final String? sub;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Row(
          children: [
            Text(text, style: ts(w: FontWeight.w700)),
            if (sub != null) ...[const SizedBox(width: 8), Flexible(child: Text(sub!, style: ts(c: tk.faint, size: 12), overflow: TextOverflow.ellipsis))],
            const Spacer(),
            ?trailing,
          ],
        ),
      );
}

/// A label + control row for forms (88 px label column).
class FormRow extends StatelessWidget {
  const FormRow(this.label, this.child, {super.key, this.labelWidth = 110});
  final String label;
  final Widget child;
  final double labelWidth;
  @override
  Widget build(BuildContext context) => isPhone
      // On the phone the label goes above, so the control gets the full width.
      ? Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(label, style: ts(c: tk.sec)),
            const SizedBox(height: 4),
            Align(alignment: Alignment.centerLeft, child: child),
          ]),
        )
      : Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(width: labelWidth, child: Text(label, style: ts(c: tk.sec))),
            Expanded(child: Align(alignment: Alignment.centerLeft, child: child)),
          ],
        ),
      );
}

/// Ticks a periodic rebuild (clocks, "overdue" colours).
class Ticker extends StatefulWidget {
  const Ticker({super.key, required this.every, required this.builder});
  final Duration every;
  final WidgetBuilder builder;
  @override
  State<Ticker> createState() => _TickerState();
}

class _TickerState extends State<Ticker> {
  late final Timer _t = Timer.periodic(widget.every, (_) {
    if (mounted) setState(() {});
  });
  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _t.isActive;
    return widget.builder(context);
  }
}

/// A text controller that colours Quick Add's recognised words.
class QuickAddController extends TextEditingController {
  QuickAddController({super.text});
  List<QaToken> tokens = [];
  bool dateOff = false;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (tokens.isEmpty) return TextSpan(style: style, text: text);
    final spans = <TextSpan>[];
    var i = 0;
    for (final tkn in tokens) {
      if (tkn.start < i || tkn.end > text.length) continue;
      if (tkn.start > i) spans.add(TextSpan(text: text.substring(i, tkn.start)));
      spans.add(TextSpan(
        text: text.substring(tkn.start, tkn.end),
        style: TextStyle(color: lk.acc, backgroundColor: lk.tint(tk.field, 0.16)),
      ));
      i = tkn.end;
    }
    if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
    return TextSpan(style: style, children: spans);
  }
}

bool get ctrlDown => HardwareKeyboard.instance.isControlPressed;
bool get shiftDown => HardwareKeyboard.instance.isShiftPressed;

Future<void> copyText(String s) async {
  await Clipboard.setData(ClipboardData(text: s));
  toast('Copied');
}


/// Opens the download page of the newest release.
void openUpdatePage() => launchUrl(Uri.parse(Updates.I.pageUrl), mode: LaunchMode.externalApplication);

/// Checks for a newer Docket a few seconds after start-up, and says so.
void checkForUpdateSoon() {
  Timer(const Duration(seconds: 4), () async {
    await Updates.I.check();
    if (Updates.I.available) toastAction('Docket ${Updates.I.latest} is out (you have ${Updates.I.current})', 'Update', openUpdatePage);
  });
}

/// The version, and an Update button when there's a newer one: for Settings.
class VersionBox extends StatelessWidget {
  const VersionBox({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updates.I,
        builder: (_, _) {
          final u = Updates.I;
          final status = u.checking
              ? 'Checking for updates…'
              : u.available
                  ? 'Docket ${u.latest} is out.'
                  : u.error != null
                      ? 'Couldn\'t check for updates: ${u.error}'
                      : u.checkedAt != null
                          ? 'This is the newest version.'
                          : '';
          return SizedBox(
            width: double.infinity,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Docket ${u.current}', style: ts(w: FontWeight.w600)),
            if (status.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(status, style: ts(size: 12, c: u.available ? lk.acc : (u.error != null ? tk.warn : tk.faint))),
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (u.available) Btn.primary('Update to ${u.latest}', icon: Icons.system_update_alt, onTap: openUpdatePage),
              Btn('Check for updates', icon: Icons.refresh, onTap: u.checking ? null : u.check),
            ]),
            if (u.available)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(isPhone ? 'Opens the download page: get the .apk file and open it to install over this one.' : 'Opens the download page: get the Windows .zip and replace your App folder.',
                    style: ts(size: 12, c: tk.faint)),
              ),
          ]),
          );
        },
      );
}

/// In the PC's status bar: shows only when there's a newer Docket.
class UpdateChip extends StatelessWidget {
  const UpdateChip({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updates.I,
        builder: (_, _) => !Updates.I.available
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Tooltip(
                  message: 'Open the download page for Docket ${Updates.I.latest}',
                  child: GestureDetector(
                    onTap: openUpdatePage,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.system_update_alt, size: 15 * sc, color: lk.acc),
                        const SizedBox(width: 6),
                        Text('Update to ${Updates.I.latest}', style: ts(c: lk.acc, w: FontWeight.w600)),
                      ]),
                    ),
                  ),
                ),
              ),
      );
}
