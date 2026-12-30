import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_updater.dart';
import '../core/jobs.dart';
import '../core/platform.dart';
import 'app.dart' show navKey;
import 'common.dart' show toastAction;
import 'widgets.dart';

/// Quits Docket properly (set by main.dart): saves everything and closes,
/// without stopping at the tray.
VoidCallback? quitDocket;

/// "Later": install the downloaded update when Docket quits.
bool installOnQuit = false;

AppUpdater get _u => AppUpdater.I;

void openReleasePage() => launchUrl(
  Uri.parse(_u.latest?.page.isNotEmpty == true ? _u.latest!.page : 'https://github.com/${_u.cfg.repo}/releases/latest'),
  mode: LaunchMode.externalApplication,
);

/// Checks for a newer Docket a few seconds after start-up, and says so.
void checkForUpdateSoon() {
  Timer(const Duration(seconds: 4), () async {
    await _u.check();
    if (_u.available) toastAction('Docket ${_u.latest!.version} is out (you have ${_u.cfg.current})', 'Update', startUpdate);
  });
}

String _mb(int b) => '${(b / 1048576).toStringAsFixed(1)} MB';

/// The release notes as plain lines (heading?, text), for the versions newer
/// than [current] only: "# 1.4.8" headings become bold lines, "- " becomes
/// "• ", and **, ` and --- are dropped.
List<(bool, String)> releaseNotes(String raw, String current) {
  final out = <(bool, String)>[];
  for (final l in raw.split('\n')) {
    final line = l.trimRight();
    if (line.trim().isEmpty || line.trim() == '---') continue;
    final h = RegExp(r'^#+\s*(.*)$').firstMatch(line.trim());
    final clean = (h?.group(1) ?? line).replaceAll('**', '').replaceAll('`', '');
    if (h != null) {
      final v = RegExp(r'(\d+\.\d+\.\d+)').firstMatch(clean)?.group(1);
      if (v != null && current != 'dev' && !AppUpdater.newer(v, current)) break; // what this copy already has
      out.add((true, clean));
      continue;
    }
    out.add((false, clean.replaceFirstMapped(RegExp(r'^(\s*)[-*] '), (m) => '${m[1]}• ')));
  }
  return out;
}

/// The Update button: asks, downloads with progress, then installs.
Future<void> startUpdate() async {
  final ctx = navKey.currentContext;
  final r = _u.latest;
  if (ctx == null || r == null) return;
  if (_u.ready) return finishUpdate();
  if (_u.busy) return;
  final why = _u.cantUpdate;
  if (why != null) {
    if (await confirm(ctx, 'Update Docket by hand', why, confirmLabel: 'Open the download page')) openReleasePage();
    return;
  }
  final notes = releaseNotes(r.notes, _u.cfg.current);
  final ok = await showDialog<bool>(
    context: ctx,
    barrierColor: Colors.black54,
    builder: (c) => AppDialog(
      title: 'Update to Docket ${r.version}?',
      width: 520,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isPhone
                ? 'It downloads from GitHub (${r.size > 0 ? _mb(r.size) : 'size not known'}), then Android\'s installer opens: press Install. Your tasks and settings stay as they are.'
                : 'It downloads from GitHub (${r.size > 0 ? _mb(r.size) : 'size not known'}) and is checked. Then Docket closes, the new version goes in place of this one, and Docket opens again. '
                      'Your tasks, settings and attachments aren\'t touched, and if anything goes wrong the old version is put back.',
            style: ts(c: tk.sec),
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('What\'s new', style: ts(w: FontWeight.w600)),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (heading, line) in notes)
                    Padding(
                      padding: EdgeInsets.only(top: heading ? 6 : 1),
                      child: Text(line, style: heading ? ts(w: FontWeight.w600) : ts(size: 12, c: tk.sec)),
                    ),
                ]),
              ),
            ),
          ],
        ],
      ),
      actions: [
        Btn('Cancel', onTap: () => Navigator.pop(c, false)),
        Btn.primary('Download${r.size > 0 ? ' ${_mb(r.size)}' : ''}', icon: Icons.download, onTap: () => Navigator.pop(c, true)),
      ],
      onEnter: () => Navigator.pop(c, true),
    ),
  );
  if (ok != true) return;
  bool done;
  if (isPhone) {
    done = await _u.download();
  } else {
    // On the PC the download is also a job, so the status bar shows it.
    final c = Completer<bool>();
    Jobs.I.add(
      Job('Downloading Docket ${r.version}', (job) async {
        final watch = Timer.periodic(const Duration(milliseconds: 300), (_) {
          if (job.cancelled) _u.cancel();
          if (_u.phase == UpdatePhase.checking) job.setDetail(_u.step);
        });
        try {
          final ok = await _u.download(
            onProgress: (d, t) => job.progress(d, total: t > 0 ? t : null, detail: _detail()),
          );
          c.complete(ok);
          if (!ok && _u.error != null) throw Exception(_u.error);
          return ok ? 'Docket ${r.version} downloaded and checked' : null;
        } finally {
          watch.cancel();
          if (!c.isCompleted) c.complete(false);
        }
      }),
    );
    done = await c.future;
  }
  if (done) await finishUpdate();
}

String _detail() {
  final s = _u.speed;
  return '${_mb(_u.received)} of ${_u.total > 0 ? _mb(_u.total) : '?'}${s > 0 ? ' · ${(s / 1048576).toStringAsFixed(1)} MB/s' : ''}';
}

/// Starts the install (PC) or opens Android's installer. When that fails, says
/// why and offers to try again; Docket and its jobs carry on meanwhile.
/// True once the install has started.
Future<bool> _installOrExplain() async {
  while (true) {
    if (await _u.install()) return true;
    await _keepReady();
    final why = _u.error ?? 'The downloaded update isn\'t there any more, so download it again.';
    final ctx = navKey.currentContext;
    if (ctx == null || !ctx.mounted) return false;
    if (!_u.ready) {
      await confirm(ctx, 'The update wasn\'t installed', why);
      return false;
    }
    final again = await confirm(ctx, 'The update wasn\'t installed', '$why\n\nIt\'s still downloaded, so you can try again now or later.', confirmLabel: isPhone ? 'Install' : 'Try again');
    if (!again) return false;
  }
}

/// The kit marks a failed install as a failed download. If the download is
/// still there, it's ready to try again without downloading it a second time.
Future<void> _keepReady() async {
  if (_u.phase != UpdatePhase.failed) return;
  final asset = _u.latest?.asset;
  if (asset == null) return;
  final there = isPhone
      ? File(p.join((await getTemporaryDirectory()).path, 'update', asset)).existsSync()
      : File(p.join(_u.workFolder, 'App', 'apply-update.ps1')).existsSync() && File(p.join(_u.workFolder, 'App', _u.exeName)).existsSync();
  if (there) _u.phase = UpdatePhase.ready;
}

/// Downloaded: restart now (PC) or open the installer (phone).
Future<void> finishUpdate() async {
  final ctx = navKey.currentContext;
  if (ctx == null || !_u.ready) return;
  final v = _u.latest!.version;
  if (isPhone) {
    await _installOrExplain();
    return;
  }
  final now = await showDialog<bool>(
    context: ctx,
    barrierColor: Colors.black54,
    builder: (c) => AppDialog(
      title: 'Restart to finish?',
      body: Text('Docket $v is downloaded and checked. Docket closes for a few seconds while it\'s put in place, then opens again.', style: ts(c: tk.sec)),
      actions: [
        Btn('When I quit Docket', onTap: () => Navigator.pop(c, false)),
        Btn.primary('Restart now', icon: Icons.restart_alt, onTap: () => Navigator.pop(c, true)),
      ],
      onEnter: () => Navigator.pop(c, true),
    ),
  );
  if (now == true) {
    // Quit (which stops running jobs) only once the install has started.
    if (await _installOrExplain()) quitDocket?.call();
  } else if (now == false) {
    installOnQuit = true;
    toast('Docket $v goes in when you quit Docket (tray › Quit Docket).');
  }
}

/// The version, update progress and buttons: in Settings on the PC and phone.
class UpdateBox extends StatelessWidget {
  const UpdateBox({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _u,
    builder: (_, _) {
      final u = _u;
      final r = u.latest;
      final downloading = u.phase == UpdatePhase.downloading || u.phase == UpdatePhase.checking;
      final status = downloading
          ? 'Downloading Docket ${r?.version ?? ''}…'
          : u.checking
          ? 'Checking for updates…'
          : u.ready
          ? 'Docket ${r!.version} is downloaded and ready to install.'
          : u.available
          ? 'Docket ${r!.version} is out.'
          : u.checkError != null
          ? 'Couldn\'t check for updates: ${u.checkError}'
          : u.checkedAt != null
          ? 'This is the newest version.'
          : '';
      final f = u.fraction;
      final left = u.timeLeft;
      return SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Docket ${u.cfg.current}', style: ts(w: FontWeight.w600)),
            if (status.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(status, style: ts(size: 12, c: u.available ? lk.acc : (u.checkError != null ? tk.warn : tk.faint))),
            ],
            if (downloading) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Progress(value: u.phase == UpdatePhase.checking ? null : f, height: 8)),
                  const SizedBox(width: 10),
                  Text(f == null ? '' : '${(f * 100).floor()}%', maxLines: 1, style: ts(tab: true, w: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 4),
              Text(u.phase == UpdatePhase.checking ? u.step : _detail(), style: ts(size: 12, c: tk.sec, tab: true)),
              Text(
                '${formatDuration(u.elapsed)} elapsed · ${u.phase == UpdatePhase.checking
                    ? 'almost done'
                    : left == null
                    ? 'working out time left…'
                    : humanLeft(left)}',
                style: ts(size: 12, c: tk.faint, tab: true),
              ),
            ],
            if (u.error != null && !downloading) ...[
              const SizedBox(height: 6),
              Text(u.error!, style: ts(size: 12, c: u.phase == UpdatePhase.failed ? tk.danger : tk.warn)),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (downloading)
                  Btn(
                    'Stop',
                    icon: Icons.stop_circle_outlined,
                    onTap: () {
                      u.cancel();
                      Jobs.I.stop();
                    },
                  )
                else if (u.ready)
                  Btn.primary(
                    isPhone ? 'Install ${r!.version}' : 'Restart to update',
                    icon: isPhone ? Icons.install_mobile : Icons.restart_alt,
                    onTap: finishUpdate,
                  )
                else if (u.available)
                  Btn.primary('Update to ${r!.version}', icon: Icons.system_update_alt, onTap: startUpdate),
                if (!downloading) Btn('Check for updates', icon: Icons.refresh, onTap: u.checking ? null : u.check),
                if (u.available || u.error != null) Btn.ghost('Download page', icon: Icons.open_in_new, onTap: openReleasePage),
              ],
            ),
            if (u.available && !u.ready && !downloading)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  isPhone ? 'Downloads here, then Android\'s installer opens.' : 'Downloads here, then Docket restarts into the new version. Nothing to unzip.',
                  style: ts(size: 12, c: tk.faint),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// In the PC's status bar: shows when there's a newer Docket, or one downloading.
class UpdateChip extends StatelessWidget {
  const UpdateChip({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _u,
    builder: (_, _) {
      if (!_u.available || _u.busy) return const SizedBox.shrink();
      final v = _u.latest!.version;
      return Padding(
        padding: const EdgeInsets.only(right: 14),
        child: Tooltip(
          message: _u.ready ? 'Restart into Docket $v' : 'Download and install Docket $v',
          child: GestureDetector(
            onTap: startUpdate,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_u.ready ? Icons.restart_alt : Icons.system_update_alt, size: 15 * sc, color: lk.acc),
                  const SizedBox(width: 6),
                  Text(
                    _u.ready ? 'Restart to update' : 'Update to $v',
                    style: ts(c: lk.acc, w: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// After start-up: says what an update did, once.
void reportUpdateOnStart({required String lastVersion, required ({bool ok, String message})? result}) {
  final now = _u.cfg.current;
  if (result != null && !result.ok) {
    Toasts.I.show('The update didn\'t finish: ${result.message}', ToastKind.error);
    return;
  }
  if (lastVersion.isNotEmpty && lastVersion != now && now != 'dev' && AppUpdater.newer(now, lastVersion)) {
    toast('Updated to Docket $now');
  }
}
