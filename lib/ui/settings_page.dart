import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/sync.dart';
import '../core/sync_service.dart';
import '../core/backup.dart';
import '../core/jobs.dart';
import '../core/log.dart';
import '../core/paths.dart';
import '../core/settings.dart';
import '../core/todoist.dart';
import 'app.dart';
import 'common.dart' hide FormRow;
import 'update_ui.dart' show UpdateBox;
import '../core/app_updater.dart';
import 'common.dart' as c show FormRow;
import 'widgets.dart';

/// Which Settings section is showing (Sync opens straight to 'sync').
final settingsSection = ValueNotifier<String>('general');

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final token = TextEditingController(text: cfg.todoistToken);
  bool remember = Settings.I.todoistToken.isNotEmpty;
  final Map<String, int?> sizes = {};

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    Future<int> size(String path) async {
      var n = 0;
      final d = Directory(path);
      if (!await d.exists()) return 0;
      await for (final e in d.list(recursive: true, followLinks: false)) {
        if (e is File) n += await e.length();
      }
      return n;
    }

    for (final e in {'data': AppPaths.I.data, 'att': AppPaths.I.attachments, 'exports': AppPaths.I.exports, 'backups': AppPaths.I.backups}.entries) {
      sizes[e.key] = null;
      final n = await size(e.value);
      if (mounted) setState(() => sizes[e.key] = n);
    }
  }

  Widget _section(String title, String desc, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: ts(w: FontWeight.w700)),
          Text(desc, style: ts(c: tk.faint, size: 12)),
          const SizedBox(height: 10),
          ...children,
        ]),
      );

  Widget FormRow(String label, Widget child) => c.FormRow(label, child, labelWidth: 140);

  void _set(VoidCallback f) {
    f();
    cfg.save();
    st.weekStart = cfg.weekStart;
  }

  /// The sections down the left; one shows at a time.
  List<(String, String, IconData, Widget Function())> get _sections => [
        ('general', 'General', Icons.tune, _general),
        ('sync', 'Sync', Icons.cloud_outlined, _sync),
        ('reminders', 'Reminders and running', Icons.notifications_outlined, _reminders),
        ('import', 'Import and export', Icons.import_export, _importExport),
        ('storage', 'Storage', Icons.folder_outlined, _storage),
        ('about', 'About and updates', Icons.info_outline, _about),
        ('reset', 'Reset', Icons.restart_alt, _reset),
      ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([cfg, st, Jobs.I, SyncService.I, AppUpdater.I, settingsSection]),
      builder: (context, _) {
        final secs = _sections;
        final cur = secs.firstWhere((x) => x.$1 == settingsSection.value, orElse: () => secs.first);
        final update = AppUpdater.I.available;
        return Container(
          color: tk.ground,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: PageHeader('Settings', 'Changes apply straight away')),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 230,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 6, 20), children: [
                    for (final x in secs)
                      Hoverable(
                        builder: (h) => GestureDetector(
                          onTap: () => settingsSection.value = x.$1,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 2),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            decoration: BoxDecoration(
                              color: x.$1 == cur.$1 ? lk.tint(tk.panel, 0.12) : (h ? tk.raised : null),
                              borderRadius: BorderRadius.circular(lk.rControl),
                            ),
                            child: Row(children: [
                              Icon(x.$3, size: 17 * sc, color: x.$1 == cur.$1 ? lk.acc : tk.sec),
                              const SizedBox(width: 10),
                              Expanded(child: Text(x.$2, style: ts(w: x.$1 == cur.$1 ? FontWeight.w600 : FontWeight.w400), overflow: TextOverflow.ellipsis)),
                              if (x.$1 == 'about' && update) Container(width: 8, height: 8, decoration: BoxDecoration(color: lk.acc, shape: BoxShape.circle)),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(6, 0, 12, 40), children: [
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: cur.$4()),
                  ]),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  final gid = TextEditingController(text: SyncService.I.prefs.clientId);
  final gsecret = TextEditingController(text: SyncService.I.prefs.clientSecret);
  bool connecting = false;

  Widget _sync() {
    final sv = SyncService.I;
    final pr = sv.prefs;
    final needClient = !GoogleClient.builtIn;
    return _section('Sync', 'Keeps Docket the same on your PC and phone through your Google Drive. Only Docket\'s own hidden Drive folder is used: it can\'t see your other files.', [
      Row(children: [
        Icon(sv.connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, size: 20 * sc, color: sv.connected ? lk.acc : tk.faint),
        const SizedBox(width: 8),
        Expanded(child: Text(sv.connected ? 'Connected${pr.account == null ? '' : ' as ${pr.account}'} · ${sv.status()}' : 'Not connected', style: ts(w: FontWeight.w600))),
        if (sv.connected) ...[
          Btn('Sync now', icon: Icons.sync, onTap: sv.running ? null : () => sv.syncNow(manual: true)),
          const SizedBox(width: 8),
          Btn.ghost('Disconnect', onTap: () {
            sv.disconnect();
            toast('Sync is off on this device. Nothing was deleted.');
          }),
        ] else
          Btn.primary(connecting ? 'Waiting for the browser…' : 'Connect Google Drive', icon: Icons.cloud_outlined, onTap: connecting ? null : () async {
            if (needClient) {
              pr.clientId = gid.text.trim();
              pr.clientSecret = gsecret.text.trim();
              sv.save();
            }
            setState(() => connecting = true);
            try {
              await sv.connect();
              toast('Connected to Google Drive');
            } catch (e) {
              toast('$e', ToastKind.error);
            } finally {
              if (mounted) setState(() => connecting = false);
            }
          }),
      ]),
      if (sv.running) ...[
        const SizedBox(height: 8),
        SyncProgress(),
      ],
      if (pr.lastError != null) ...[
        const SizedBox(height: 6),
        Text(pr.lastError!, style: ts(size: 12, c: tk.danger)),
      ] else if (pr.lastResult.isNotEmpty && sv.connected) ...[
        const SizedBox(height: 6),
        Text('Last sync: ${pr.lastResult}', style: ts(size: 12, c: tk.faint)),
      ],
      if (sv.connected) ...[
        const SizedBox(height: 4),
        FormRow('Check for changes', Seg<int>(value: pr.intervalMin, items: const [(1, 'Every minute'), (5, 'Every 5 min'), (15, 'Every 15 min')], onChanged: (v) {
          pr.intervalMin = v;
          sv.save();
          sv.start(st);
        })),
        Text('Changes made here are sent a few seconds after you make them. Attachment files stay on the device they were added on for now.', style: ts(size: 12, c: tk.faint)),
      ],
      if (needClient && !sv.connected) ...[
        const SizedBox(height: 10),
        Text('Docket\'s Google sign-in details', style: ts(w: FontWeight.w600)),
        const SizedBox(height: 4),
        Text('This copy of Docket was built without them. Paste the client ID and secret of the "Desktop app" OAuth client from your Google Cloud project.', style: ts(size: 12, c: tk.sec)),
        const SizedBox(height: 6),
        Field(controller: gid, hint: 'Client ID (….apps.googleusercontent.com)', mono: true),
        const SizedBox(height: 6),
        Field(controller: gsecret, hint: 'Client secret', mono: true),
      ],
    ]);
  }

  Widget _about() => _section('About', 'Docket checks for a newer version each time it starts. It downloads one only when you press Update.', [const UpdateBox()]);

  Widget _general() => _section('General', 'How dates read and where Docket opens', [
        FormRow('Opens on', Seg<String>(value: cfg.home, items: const [('today', 'Today'), ('inbox', 'Inbox'), ('upcoming', 'Upcoming')], onChanged: (v) => _set(() => cfg.home = v))),
        FormRow('Week starts', Seg<int>(value: cfg.weekStart, items: const [(1, 'Monday'), (6, 'Saturday'), (7, 'Sunday')], onChanged: (v) => _set(() => cfg.weekStart = v))),
        FormRow('Dates like 5/1', Seg<bool>(value: cfg.dayFirst, items: const [(true, '5 January'), (false, 'May 1')], onChanged: (v) => _set(() => cfg.dayFirst = v))),
        FormRow('Clock', Seg<bool>(value: cfg.h24, items: const [(true, '17:30'), (false, '5:30pm')], onChanged: (v) => _set(() => cfg.h24 = v))),
        FormRow('Upcoming shows', Seg<int>(value: cfg.upcomingDays, items: const [(14, '2 weeks'), (30, '30 days'), (60, '60 days'), (120, '4 months')], onChanged: (v) => _set(() => cfg.upcomingDays = v))),
        FormRow('Currency', Drop<String>(value: cfg.currency, items: const [('GBP', 'Pounds (£)'), ('EUR', 'Euros (€)'), ('USD', 'Dollars (\$)'), ('JPY', 'Yen (¥)')], onChanged: (v) => _set(() => cfg.currency = v))),
      ]);

  Widget _reminders() => _section('Reminders and running', 'Reminders pop up from Windows while Docket is running (in the window or the tray)', [
        FormRow('Notifications', Switch(value: cfg.notifications, onChanged: (v) => _set(() => cfg.notifications = v))),
        FormRow('Automatic', Drop<int>(
          value: cfg.autoReminder,
          items: const [(-1, 'None'), (0, 'At the due time'), (5, '5 min before'), (10, '10 min before'), (15, '15 min before'), (30, '30 min before'), (60, '1 hour before')],
          onChanged: (v) => _set(() => cfg.autoReminder = v),
        )),
        Padding(padding: const EdgeInsets.only(left: 140, bottom: 6), child: Text('For every task with a time that has no reminders of its own.', style: ts(size: 12, c: tk.faint))),
        FormRow('Closing the window', Seg<bool>(value: cfg.closeToTray, items: const [(true, 'Keeps Docket in the tray'), (false, 'Quits')], onChanged: (v) => _set(() => cfg.closeToTray = v))),
        FormRow('Start with Windows', Switch(value: cfg.startWithWindows, onChanged: (v) async {
          _set(() => cfg.startWithWindows = v);
          await setStartWithWindows(v);
        })),
      ]);

  Widget _importExport() {
    final busy = Jobs.I.current != null;
    final lastImport = st.meta('todoist.lastImport');
    final exportImported = st.meta('todoist.exportImported');
    return _section('Import and export', 'Bring everything over from Todoist, and keep backups', [
      Text('From Todoist', style: ts(w: FontWeight.w600)),
      const SizedBox(height: 4),
      Text('Paste your API token from Todoist: Settings → Integrations → Developer → Copy API token. Docket brings in projects, sections, '
          'open and completed tasks, labels, filters, comments, attachments, reminders and the activity log. Running it again only adds or updates what changed.',
          style: ts(size: 12, c: tk.sec)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Field(controller: token, hint: 'API token', mono: true)),
        const SizedBox(width: 8),
        Btn.primary(busy ? 'Add to the queue' : 'Import from Todoist', icon: Icons.download, onTap: () {
          final tkn = token.text.trim();
          if (tkn.length < 20) return toast('That doesn\'t look like a Todoist API token.', ToastKind.error);
          _set(() => cfg.todoistToken = remember ? tkn : '');
          runTodoistImport(tkn);
        }),
      ]),
      Row(children: [
        Checkbox(value: remember, onChanged: (v) => setState(() {
          remember = v ?? false;
          _set(() => cfg.todoistToken = remember ? token.text.trim() : '');
        })),
        Text('Remember the token (kept in Docket\'s settings file on this PC)', style: ts(size: 12, c: tk.sec)),
      ]),
      if (lastImport != null) Text('Last imported ${fullWhen(DateTime.parse(lastImport).millisecondsSinceEpoch)}', style: ts(size: 12, c: tk.faint)),
      const SizedBox(height: 8),
      Row(children: [
        Btn('Add Todoist data export (ZIP)', icon: Icons.archive_outlined, onTap: () async {
          final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['zip']);
          final path = f?.path;
          if (path != null && context.mounted) await runTodoistExport(context, path);
        }),
        const SizedBox(width: 8),
        Expanded(child: Text(exportImported == null ? 'The account-data ZIP Todoist emails you: adds older history.' : 'Added ${fullWhen(DateTime.parse(exportImported).millisecondsSinceEpoch)}', style: ts(size: 12, c: tk.faint))),
      ]),
      const SizedBox(height: 14),
      Text('Docket backups', style: ts(w: FontWeight.w600)),
      const SizedBox(height: 4),
      Text('A backup has every task, the whole history and every attachment. Importing one merges it in, so nothing is doubled. '
          'Docket also keeps a copy of its database every day for 14 days.', style: ts(size: 12, c: tk.sec)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        Btn('Export a backup', icon: Icons.save_alt, onTap: () {
          final dir = Directory(AppPaths.I.exports)..createSync(recursive: true);
          final path = p.join(dir.path, 'Docket backup ${DateTime.now().toIso8601String().substring(0, 16).replaceAll(':', '-')}.docket.zip');
          Jobs.I.add(Job('Exporting a backup', (j) async {
            final out = await exportBackup(st, path, j);
            toastAction('Backup saved: ${p.basename(out)}', 'Open folder', () => openPath(dir.path));
            return 'Backup saved to $out';
          }, canPause: true));
        }),
        Btn('Import a backup', icon: Icons.upload_file, onTap: () async {
          final f = await FilePicker.pickFile(type: FileType.any);
          final path = f?.path;
          if (path == null) return;
          Jobs.I.add(Job('Importing a backup', (j) async {
            final msg = await importBackup(st, path, j);
            toast(msg);
            return msg;
          }, canPause: true));
        }),
        Btn('Export tasks as CSV', icon: Icons.table_chart_outlined, onTap: () {
          final dir = Directory(AppPaths.I.exports)..createSync(recursive: true);
          final path = uniquePath(p.join(dir.path, 'Docket tasks ${DateTime.now().toIso8601String().substring(0, 10)}.csv'));
          File(path).writeAsStringSync(tasksCsv(st));
          toastAction('Saved ${p.basename(path)}', 'Open folder', () => openPath(dir.path));
        }),
        Btn('Export everything as JSON', icon: Icons.data_object, onTap: () {
          final dir = Directory(AppPaths.I.exports)..createSync(recursive: true);
          final path = uniquePath(p.join(dir.path, 'Docket ${DateTime.now().toIso8601String().substring(0, 10)}.json'));
          File(path).writeAsStringSync(everythingJson(st));
          toastAction('Saved ${p.basename(path)}', 'Open folder', () => openPath(dir.path));
        }),
        Btn('Import a Todoist CSV as a new project', icon: Icons.post_add, onTap: () async {
          final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['csv']);
          final path = f?.path;
          if (path == null) return;
          final n = importTodoistCsv(st, File(path).readAsStringSync(), projectName: p.basenameWithoutExtension(path));
          toast('Added $n tasks in a new project "${p.basenameWithoutExtension(path)}"');
        }),
      ]),
    ]);
  }

  Widget _place(String what, String path, String key, {VoidCallback? onMove}) {
    final n = sizes[key];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(what, style: ts(w: FontWeight.w600)),
            SelectableText(path, style: ts(size: 12, c: tk.sec, mono: true)),
          ]),
        ),
        SizedBox(width: 90, child: Text(n == null ? 'Working out…' : humanSize(n), textAlign: TextAlign.right, style: ts(c: tk.sec, tab: true))),
        const SizedBox(width: 8),
        Btn('Open folder', dense: true, onTap: () {
          Directory(path).createSync(recursive: true);
          openPath(path);
        }),
        if (onMove != null) ...[const SizedBox(width: 6), Btn('Move…', dense: true, onTap: onMove)],
      ]),
    );
  }

  Widget _storage() => _section('Storage', 'Everything Docket keeps, and where', [
        _place('Tasks, history and settings', AppPaths.I.data, 'data', onMove: () => _move('data')),
        _place('Attachments', AppPaths.I.attachments, 'att', onMove: () => _move('att')),
        _place('Daily database copies (inside the data folder)', AppPaths.I.backups, 'backups'),
        _place('Exports and backups you make', AppPaths.I.exports, 'exports'),
        if (!AppPaths.I.ensureAttachments())
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Banner1(icon: Icons.warning_amber, lead: 'Missing', text: 'The attachments folder\'s drive isn\'t connected.', action: Btn('Retry', dense: true, onTap: () => setState(() {}))),
          ),
      ]);

  Future<void> _move(String which) async {
    if (Jobs.I.current != null) return toast('Moving waits until the running job has finished.', ToastKind.info);
    final dest = await FilePicker.getDirectoryPath(dialogTitle: 'Choose the new place');
    if (dest == null) return;
    final from = which == 'data' ? AppPaths.I.data : AppPaths.I.attachments;
    final to = p.join(dest, which == 'data' ? 'Docket data' : 'Attachments');
    if (p.isWithin(from, to) || p.equals(from, to)) return toast('Choose a place outside the current folder.', ToastKind.error);
    Jobs.I.add(Job(which == 'data' ? 'Moving the data folder' : 'Moving attachments', (j) async {
      if (which == 'data') {
        // Make a clean copy of the database first, so nothing is half-written.
        st.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      }
      final files = Directory(from).existsSync()
          ? Directory(from).listSync(recursive: true).whereType<File>().where((f) => !f.path.endsWith('-shm') && !f.path.endsWith('.marker')).toList()
          : <File>[];
      final total = files.fold<int>(0, (s, f) => s + f.lengthSync());
      var done = 0;
      final started = DateTime.now();
      for (var i = 0; i < files.length; i++) {
        if (!await j.checkpoint()) return 'Stopped: nothing was switched over';
        final rel = p.relative(files[i].path, from: from);
        final target = File(p.join(to, rel));
        await target.parent.create(recursive: true);
        await files[i].copy(target.path);
        done += files[i].lengthSync();
        final secs = DateTime.now().difference(started).inMilliseconds / 1000;
        j.progress(total == 0 ? i + 1 : (1000 * done / total).round(), total: total == 0 ? files.length : 1000,
            detail: '${humanSize(done)} of ${humanSize(total)}${secs > 0 ? ' · ${humanSize(done / secs)}/s' : ''}');
      }
      // Check the copy.
      final copied = Directory(to).listSync(recursive: true).whereType<File>().fold<int>(0, (s, f) => s + f.lengthSync());
      if (copied < total) throw Exception('The copy is smaller than the original, so nothing was switched over.');
      if (which == 'att') {
        writeStringSafelySync(p.join(AppPaths.I.data, 'attachments_location.json'), jsonEncode({'attachments': to}));
        final old = AppPaths.I.attachments;
        AppPaths.I.attachments = to;
        try {
          Directory(old).deleteSync(recursive: true);
        } catch (_) {}
        if (mounted) _measure();
        return 'Attachments moved to $to';
      }
      final base = Platform.environment['LOCALAPPDATA'] ?? p.join(Platform.environment['HOME'] ?? '.', '.local', 'share');
      writeStringSafelySync(AppPaths.pointerFileFor(p.join(base, 'Docket')), jsonEncode({'data': to, 'old': from}));
      if (mounted) {
        await confirm(context, 'Restart Docket', 'The data folder has been copied to $to. Close Docket and open it again to finish; the old copy is removed then.', confirmLabel: 'OK');
      }
      return 'Data copied to $to · restart to finish';
    }));
  }

  Widget _reset() => _section('Reset', 'Each one asks first and says what it clears', [
        Row(children: [
          Expanded(child: Text('Settings back to how they started. Tasks, history and the look stay.', style: ts(c: tk.sec))),
          Btn('Reset settings', kind: BtnKind.dangerGhost, dense: true, onTap: () async {
            if (await confirm(context, 'Reset settings?', 'Settings go back to how they started. Tasks, history, attachments and the look stay.', confirmLabel: 'Reset settings', danger: true)) {
              cfg.resetToDefaults();
              toast('Settings reset');
            }
          }),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('Clear the log.', style: ts(c: tk.sec))),
          Btn('Clear the log', kind: BtnKind.dangerGhost, dense: true, onTap: AppLog.I.clear),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('Every task, project, payment and the whole history. Attachments stay on disk. Export a backup first.', style: ts(c: tk.sec))),
          Btn('Forget everything', kind: BtnKind.dangerGhost, dense: true, onTap: () async {
            final typed = await ask(context, 'Forget everything?',
                body: 'Every task, project, label, filter, payment and the whole history is cleared from Docket. Today\'s automatic database copy stays in ${AppPaths.I.backups}. Type FORGET to go ahead.',
                confirmLabel: 'Forget everything');
            if (typed != 'FORGET') return;
            st.dailyBackup(AppPaths.I.backups);
            st.wipe();
            Nav.I.openList('today');
            toast('Everything was cleared');
          }),
        ]),
      ]);
}

void runTodoistImport(String token) {
  Jobs.I.add(Job('Importing from Todoist', (j) async {
    final imp = TodoistImporter(st, token: token);
    try {
      final r = await imp.importApi(j);
      for (final n in r.notes.toSet()) {
        AppLog.I.warn(n);
      }
      toast('Imported from Todoist: ${r.summary()}');
      return 'Imported from Todoist: ${r.summary()}';
    } finally {
      imp.close();
    }
  }, canPause: true));
}

/// Adds Todoist's data export, after showing exactly what it will add.
/// Anything Docket has (or had and deleted) is never changed or brought back.
Future<void> runTodoistExport(BuildContext context, String path) async {
  final imp = TodoistImporter(st);
  ExportPlan plan;
  try {
    plan = imp.planExport(path);
  } catch (e) {
    imp.close();
    toast('That file couldn\'t be read as a Todoist export: $e', ToastKind.error);
    return;
  }
  if (!context.mounted) return;
  if (plan.nothing) {
    imp.close();
    toast('The export has nothing Docket doesn\'t already have.');
    return;
  }
  var withDone = true, withOpen = false;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        backgroundColor: tk.panel,
        title: Text('Add the Todoist export?', style: ts(size: 18, w: FontWeight.w700)),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Nothing you already have is changed or brought back: tasks, projects, labels, filters and reminders you\'ve edited, completed or deleted stay exactly as they are. '
                '${plan.leftAlone} things in the export are already in Docket and are left alone.',
                style: ts(c: tk.sec)),
            const SizedBox(height: 14),
            Text('It will add:', style: ts(w: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('• ${plan.history.length} history entries (past completions, changes and additions), shown in History and in each task\'s History and Completed tabs', style: ts()),
            if (plan.doneTasks.isNotEmpty)
              Row(children: [
                Checkbox(value: withDone, onChanged: (v) => set(() => withDone = v ?? false)),
                Expanded(child: Text('${plan.doneTasks.length} older completed tasks Docket never had (they only show under Completed)', style: ts())),
              ]),
            if (plan.openTasks.isNotEmpty) ...[
              Row(children: [
                Checkbox(value: withOpen, onChanged: (v) => set(() => withOpen = v ?? false)),
                Expanded(child: Text('${plan.openTasks.length} open tasks Docket has never had:', style: ts())),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 48),
                child: Text(plan.openTasks.take(8).map((e) => '${e.$1['content']}').join('\n') + (plan.openTasks.length > 8 ? '\n…and ${plan.openTasks.length - 8} more' : ''),
                    style: ts(size: 12, c: tk.sec)),
              ),
            ],
            if (plan.noHome > 0) ...[
              const SizedBox(height: 8),
              Text('${plan.noHome} completed tasks from projects Docket doesn\'t have are skipped.', style: ts(size: 12, c: tk.faint)),
            ],
          ]),
        ),
        actions: [
          Btn.ghost('Cancel', onTap: () => Navigator.pop(c, false)),
          Btn.primary('Add', icon: Icons.add, onTap: () => Navigator.pop(c, true)),
        ],
      ),
    ),
  );
  if (go != true) {
    imp.close();
    return;
  }
  if (!withDone) plan.doneTasks.clear();
  Jobs.I.add(Job('Adding the Todoist export', (j) async {
    try {
      j.progress(0, total: 1, detail: 'Adding ${plan.history.length} history entries');
      final r = imp.applyExport(plan, withOpen: withOpen);
      j.progress(1, total: 1, detail: 'Done');
      toast('Todoist export added: ${r.summary()}');
      return 'Todoist export added: ${r.summary()}';
    } finally {
      imp.close();
    }
  }));
}

/// A shortcut in the Startup folder (no registry changes).
Future<void> setStartWithWindows(bool on) async {
  if (!Platform.isWindows) return;
  final startup = p.join(Platform.environment['APPDATA'] ?? '', 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Startup', 'Docket.lnk');
  try {
    if (!on) {
      if (File(startup).existsSync()) File(startup).deleteSync();
      return;
    }
    final exe = Platform.resolvedExecutable.replaceAll("'", "''");
    final lnk = startup.replaceAll("'", "''");
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "\$s = (New-Object -ComObject WScript.Shell).CreateShortcut('$lnk'); \$s.TargetPath = '$exe'; \$s.Arguments = '--tray'; \$s.Save()",
    ]);
    if (r.exitCode != 0) throw Exception(r.stderr);
  } catch (e) {
    AppLog.I.warn('Couldn\'t change starting with Windows: $e');
    toast('Couldn\'t change starting with Windows. The log has the details.', ToastKind.error);
  }
}
