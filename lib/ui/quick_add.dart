import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/model.dart';
import '../core/quickadd.dart';
import 'common.dart';
import 'pickers.dart';
import 'widgets.dart';

/// Adding a task: one line that understands dates, #projects, @labels, p1…,
/// plus buttons for everything.
class TaskEditor extends StatefulWidget {
  const TaskEditor({
    super.key,
    this.project,
    this.section,
    this.parent,
    this.day,
    this.time,
    this.priority,
    this.label,
    required this.onClose,
    this.dialog = false,
    this.onAdded,
  });
  final String? project, section, parent;
  final Day? day;
  final String? time;
  final int? priority;
  final String? label;
  final VoidCallback onClose;
  final bool dialog;
  final ValueChanged<String>? onAdded;
  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  final title = QuickAddController();
  final notes = TextEditingController();
  final focus = FocusNode();
  QuickAdd q = QuickAdd();
  bool dateOff = false;

  // Chosen with the buttons (they win over typed words).
  DuePick? due;
  (String, String?)? place;
  int? priority;
  List<String>? labels;
  (bool, Day?)? deadline;
  int? duration;
  final List<Object> reminders = [];

  @override
  void initState() {
    super.initState();
    if (widget.day != null) due = DuePick(Due(date: widget.day!, time: widget.time));
    if (widget.priority != null && widget.priority != 4) priority = widget.priority;
    if (widget.label != null) labels = [widget.label!];
    title.addListener(_parse);
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    focus.dispose();
    super.dispose();
  }

  void _parse() {
    final nq = parseQuickAdd(title.text, st, opts: cfg.dateOpts, skipDate: dateOff, defaultProject: widget.project);
    title.tokens = nq.tokens;
    setState(() => q = nq);
  }

  String get _project => place?.$1 ?? q.project ?? widget.project ?? st.inbox.id;
  String? get _section => place != null ? place!.$2 : (q.section ?? (q.project == null ? widget.section : null));
  Due? get _due {
    if (q.due != null && due == null) return Due.fromParsed(q.due!);
    return due?.due;
  }

  int get _priority => priority ?? (q.priority != 4 ? q.priority : 4);
  List<String> get _labels => labels ?? q.labels;
  Day? get _deadline => deadline != null ? deadline!.$2 : q.deadline;
  int? get _duration => duration == -1 ? null : (duration ?? q.duration);

  void _save({bool keepOpen = false}) {
    if (q.title.trim().isEmpty) return;
    final out = QuickAdd()
      ..title = q.title
      ..project = _project
      ..section = _section
      ..priority = _priority
      ..deadline = _deadline
      ..duration = _duration;
    out.labels.addAll(_labels);
    final d = _due;
    if (d != null) out.due = ParsedDue(date: d.date, time: d.time, rule: d.rule, text: d.text ?? '');
    out.reminders
      ..addAll(q.reminders)
      ..addAll(reminders);
    final id = saveQuickAdd(out, st, notes: notes.text.trim(), parent: widget.parent);
    widget.onAdded?.call(id);
    toastAction('Added "${out.title}"${_project != widget.project && widget.project != null ? ' to ${st.project(_project)?.name}' : ''}', 'Open', () => openTaskFromToast(id));
    if (keepOpen || !widget.dialog) {
      title.clear();
      notes.clear();
      setState(() {
        dateOff = false;
        due = widget.day != null ? DuePick(Due(date: widget.day!, time: widget.time)) : null;
        priority = widget.priority != null && widget.priority != 4 ? widget.priority : null;
        labels = widget.label != null ? [widget.label!] : null;
        deadline = null;
        duration = null;
        reminders.clear();
        place = null;
      });
      focus.requestFocus();
    } else {
      widget.onClose();
    }
  }

  Widget _chip(String label, IconData icon, {Color? color, VoidCallback? onClear, required Future<void> Function(BuildContext c) onTap, bool set = false}) {
    return Builder(
      builder: (bctx) => Hoverable(
        builder: (h) => GestureDetector(
          onTap: () => onTap(bctx),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              height: 28 * sc,
              padding: EdgeInsets.only(left: 9, right: onClear == null ? 10 : 4),
              decoration: BoxDecoration(
                color: h ? tk.raised2 : (set ? lk.tint(tk.raised, 0.12) : tk.raised),
                borderRadius: BorderRadius.circular(lk.rControl),
                border: Border.all(color: set ? (color ?? lk.acc).withValues(alpha: 0.5) : tk.line),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 15 * sc, color: color ?? (set ? lk.acc : tk.sec)),
                const SizedBox(width: 6),
                Text(label, style: ts(size: 12, c: set ? (color ?? tk.text) : tk.sec, w: FontWeight.w600)),
                if (onClear != null)
                  GestureDetector(onTap: onClear, child: Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.close, size: 14 * sc, color: tk.sec))),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _due;
    final pr = st.project(_project);
    final sec = st.section(_section);
    final typedDate = q.due != null && due == null;
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): _save,
            const SingleActivator(LogicalKeyboardKey.enter, shift: true): () => _save(keepOpen: true),
            const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
          },
          child: TextField(
            controller: title,
            focusNode: focus,
            autofocus: true,
            style: ts(size: 15, w: FontWeight.w600),
            cursorColor: lk.acc,
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              hintText: 'Task name: "Pay rent every 1st #Home @bills p1"',
              hintStyle: ts(size: 15, c: tk.faint),
            ),
          ),
        ),
        // Clear space between the name and the description.
        const SizedBox(height: 10),
        TextField(
          controller: notes,
          minLines: 1,
          maxLines: 5,
          style: ts(c: tk.sec),
          cursorColor: lk.acc,
          decoration: InputDecoration(isDense: true, border: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 2), hintText: 'Description', hintStyle: ts(c: tk.faint)),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _chip(
            d == null ? 'Date' : '${dueText(d)}${d.recurring ? ' ↻' : ''}',
            d == null ? Icons.calendar_today_outlined : (d.recurring ? Icons.repeat : Icons.calendar_today),
            color: d == null ? null : dueColor(d),
            set: d != null,
            onClear: d == null
                ? null
                : () => setState(() {
                      if (typedDate) {
                        dateOff = true;
                        _parse();
                      } else {
                        due = DuePick(null);
                      }
                    }),
            onTap: (c) async {
              final r = await pickDue(c, d);
              if (r != null) setState(() => due = r);
            },
          ),
          _chip(_deadline == null ? 'Deadline' : 'Deadline ${dayLabel(_deadline!)}', Icons.flag_circle_outlined,
              set: _deadline != null, onClear: _deadline == null ? null : () => setState(() => deadline = (true, null)), onTap: (c) async {
            final r = await pickDay(c, _deadline);
            if (r != null) setState(() => deadline = r);
          }),
          _chip(_priority == 4 ? 'Priority' : 'P$_priority', _priority == 4 ? Icons.flag_outlined : Icons.flag,
              color: _priority == 4 ? null : priColor(_priority), set: _priority != 4, onTap: (c) async {
            final r = await pickPriority(c, _priority);
            if (r != null) setState(() => priority = r);
          }),
          _chip(_labels.isEmpty ? 'Labels' : _labels.map((l) => '@$l').join(' '), Icons.label_outline, set: _labels.isNotEmpty, onTap: (c) async {
            final r = await pickLabels(c, _labels);
            if (r != null) setState(() => labels = r);
          }),
          _chip(
              q.reminders.length + reminders.length == 0 ? 'Reminders' : '${q.reminders.length + reminders.length} reminder${q.reminders.length + reminders.length == 1 ? '' : 's'}',
              Icons.notifications_none,
              set: q.reminders.length + reminders.length > 0, onTap: (c) async {
            final r = await pickReminder(c, null);
            if (r != null) setState(() => reminders.add(r));
          }),
          _chip(_duration == null ? 'Duration' : durationLabel(_duration!), Icons.timelapse, set: _duration != null, onTap: (c) async {
            final r = await pickDuration(c, _duration);
            if (r != null) setState(() => duration = r);
          }),
        ]),
        const SizedBox(height: 10),
        Container(height: 1, color: tk.line),
        const SizedBox(height: 8),
        Row(children: [
          Builder(
            builder: (bctx) => Btn(
              sec == null ? (pr?.name ?? 'Inbox') : '${pr?.name ?? 'Inbox'} / ${sec.name}',
              icon: pr?.inbox ?? true ? Icons.inbox_outlined : Icons.tag,
              dense: true,
              onTap: () async {
                final r = await pickProject(bctx, project: _project, section: _section);
                if (r != null) setState(() => place = r);
              },
            ),
          ),
          const Spacer(),
          Btn('Cancel', dense: true, onTap: widget.onClose),
          const SizedBox(width: 8),
          Btn.primary(widget.parent != null ? 'Add sub-task' : 'Add task', dense: true, onTap: q.title.trim().isEmpty ? null : _save),
        ]),
      ],
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: tk.panel,
        borderRadius: BorderRadius.circular(lk.rPanel),
        border: Border.all(color: tk.line2),
      ),
      child: body,
    );
  }
}

/// Set by the tasks screen: opens a task from a toast's "Open".
void Function(String id) openTaskFromToast = (_) {};

/// Quick add (Q): the editor in a dialog near the top of the window.
Future<void> showQuickAdd(BuildContext context, {String? project, String? section, Day? day, String? time, String? parent}) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'close',
    barrierColor: Colors.black45,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (c, _, _) => Align(
      alignment: const Alignment(0, -0.6),
      child: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: 640 * sc,
          child: TaskEditor(
            dialog: true,
            project: project,
            section: section,
            day: day,
            time: time,
            parent: parent,
            onClose: () => Navigator.pop(c),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );
}

Color get onDark => lk.light ? Colors.black : Colors.white;
