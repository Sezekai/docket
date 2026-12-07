import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/platform.dart';
import '../core/dates.dart';
import '../core/model.dart';
import '../core/paths.dart';
import '../core/store.dart';
import 'app.dart';
import 'common.dart';
import 'history_text.dart';
import 'pickers.dart';
import 'widgets.dart';

const kindNames = {'payment': 'Payment', 'contract': 'Contract', 'expiry': 'Expiry'};
const freqNames = {'none': 'Once', 'week': 'Weekly', 'month': 'Monthly', 'quarter': 'Quarterly', 'year': 'Yearly'};
const currencies = ['GBP', 'EUR', 'USD', 'JPY', 'CAD', 'AUD', 'CHF', 'PKR', 'INR'];

String freqText(Contract c) {
  if (c.freq == 'none') return '';
  final unit = {'week': 'week', 'month': 'month', 'quarter': 'quarter', 'year': 'year'}[c.freq]!;
  return c.every == 1 ? 'a $unit' : 'every ${c.every} ${unit}s';
}

/// Payments, contracts and anything that expires.
class ContractsPage extends StatefulWidget {
  const ContractsPage({super.key});
  @override
  State<ContractsPage> createState() => _ContractsPageState();
}

class _ContractsPageState extends State<ContractsPage> {
  String filter = 'all';
  String sort = 'next';
  String q = '';
  String? selected;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final today = Day.today();
        final all = st.contracts.toList();
        final list = all.where((c) {
          if (filter == 'archived') return c.archived;
          if (c.archived) return false;
          if (filter != 'all' && c.kind != filter) return false;
          if (q.isNotEmpty) {
            final hay = '${c.name} ${c.provider} ${c.category} ${c.account} ${c.notes}'.toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList();
        Day? soonest(Contract c) {
          final ds = [c.next, c.end, c.noticeBy].whereType<Day>().where((d) => !d.isBefore(today)).toList()..sort();
          return ds.isEmpty ? null : ds.first;
        }

        list.sort((a, b) {
          switch (sort) {
            case 'name':
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            case 'amount':
              return (b.perMonth ?? b.amount ?? 0).compareTo(a.perMonth ?? a.amount ?? 0);
            case 'end':
              return (a.end ?? Day(9999, 1, 1)).compareTo(b.end ?? Day(9999, 1, 1));
          }
          return (soonest(a) ?? Day(9999, 1, 1)).compareTo(soonest(b) ?? Day(9999, 1, 1));
        });
        final active = all.where((c) => !c.archived).toList();
        final perMonth = <String, double>{};
        for (final c in active) {
          final m = c.perMonth;
          if (m != null) perMonth[c.currency] = (perMonth[c.currency] ?? 0) + m;
        }
        String totals(double mult) =>
            perMonth.isEmpty ? '—' : perMonth.entries.map((e) => money(e.value * mult, e.key)).join(' + ');
        final due30 = active.where((c) => c.next != null && !c.next!.isBefore(today) && c.next!.diff(today) <= 30).toList();
        final due30sum = <String, double>{};
        for (final c in due30) {
          if (c.amount != null) due30sum[c.currency] = (due30sum[c.currency] ?? 0) + c.amount!;
        }
        final ending = active.where((c) => c.end != null && !c.end!.isBefore(today) && c.end!.diff(today) <= 90).length;
        final notice = active.where((c) => c.noticeBy != null && !c.noticeBy!.isBefore(today) && c.noticeBy!.diff(today) <= 60).length;
        final sel = selected == null ? null : st.get(T.contract, selected!) as Contract?;
        return Row(children: [
          Expanded(
            child: Container(
              color: tk.ground,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                PageHeader('Payments & contracts', 'Bills, subscriptions, contracts and things that expire', trailing: [
                  Builder(
                    builder: (b) => Btn.primary('Add', icon: Icons.add, onTap: () async {
                      final k = filter == 'all' || filter == 'archived'
                          ? await menuAt(b, [('Payment or subscription', Icons.payments_outlined, 'payment'), ('Contract', Icons.description_outlined, 'contract'), ('Something that expires', Icons.event_busy_outlined, 'expiry')], width: 250)
                          : filter;
                      if (k == null) return;
                      final id = st.create(T.contract, {
                        'name': k == 'payment' ? 'New payment' : (k == 'contract' ? 'New contract' : 'New expiry date'),
                        'kind': k,
                        'currency': cfg.currency,
                        'freq': k == 'payment' ? 'month' : 'none',
                        'remind': k == 'expiry' ? [30, 7] : [7, 1],
                      });
                      _open(id);
                    }),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    _tile('A month', totals(1), Icons.calendar_view_month),
                    _tile('A year', totals(12), Icons.calendar_today_outlined),
                    _tile('Due in 30 days', '${due30.length}${due30sum.isEmpty ? '' : ' · ${due30sum.entries.map((e) => money(e.value, e.key)).join(' + ')}'}', Icons.upcoming_outlined),
                    _tile('Ending in 90 days', '$ending', Icons.event_busy_outlined, warn: ending > 0),
                    _tile('Notice due in 60 days', '$notice', Icons.campaign_outlined, warn: notice > 0),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: fitBar([
                    if (isPhone) Expanded(child: _kinds(all, active)) else _kinds(all, active),
                    const SizedBox(width: 8),
                    Expanded(child: Field(hint: 'Search', icon: Icons.search, onChanged: (v) => setState(() => q = v.toLowerCase().trim()))),
                    const SizedBox(width: 8),
                    Drop<String>(value: sort, prefix: 'Sort: ', items: const [('next', 'Next date'), ('name', 'Name'), ('amount', 'Cost'), ('end', 'Ends')], onChanged: (v) => setState(() => sort = v)),
                  ]),
                ),
                Expanded(
                  child: list.isEmpty
                      ? EmptyState(icon: Icons.receipt_long_outlined, text: filter == 'archived' ? 'Nothing archived.' : 'No payments, contracts or expiry dates yet.')
                      : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: [for (final c in list) _row(c, today)]),
                ),
              ]),
            ),
          ),
          if (sel != null) ...[
            Container(width: 1, color: tk.line),
            SizedBox(width: 440, child: ContractEditor(key: ValueKey(sel.id), c: sel, onClose: () => setState(() => selected = null))),
          ],
        ]);
      },
    );
  }

  /// Opens one: beside the list on the PC, as its own page on the phone.
  void _open(String id) {
    if (!isPhone) return setState(() => selected = id);
    final c = st.get(T.contract, id) as Contract?;
    if (c == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
              backgroundColor: tk.panel,
              body: SafeArea(child: ContractEditor(c: c, onClose: () => Navigator.of(ctx).maybePop())),
            )));
  }

  Widget _kinds(List<Contract> all, List<Contract> active) => Seg<String>(value: filter, items: [
        ('all', 'All ${active.length}'),
        ('payment', '${isPhone ? 'Pay' : 'Payments'} ${active.where((c) => c.kind == 'payment').length}'),
        ('contract', '${isPhone ? 'Contr.' : 'Contracts'} ${active.where((c) => c.kind == 'contract').length}'),
        ('expiry', 'Expiry ${active.where((c) => c.kind == 'expiry').length}'),
        ('archived', '${isPhone ? 'Old' : 'Archived'} ${all.length - active.length}'),
      ], onChanged: (v) => setState(() => filter = v));

  Widget _tile(String label, String value, IconData icon, {bool warn = false}) => Container(
        // On the phone, two to a line.
        width: isPhone ? (MediaQuery.sizeOf(context).width - 32) / 2 : 220,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: tk.panel, borderRadius: BorderRadius.circular(lk.rPanel), border: Border.all(color: tk.line)),
        child: Row(children: [
          Icon(icon, size: 18 * sc, color: warn ? tk.warn : tk.sec),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: ts(size: 12, c: tk.sec)),
              Text(value, style: ts(w: FontWeight.w700, tab: true), overflow: TextOverflow.ellipsis),
            ]),
          ),
        ]),
      );

  Widget _date(String label, Day? d, Day today, {bool notice = false}) {
    if (d == null) return const SizedBox();
    final gap = d.diff(today);
    final c = gap < 0 ? tk.faint : (gap <= 7 ? (notice ? tk.danger : tk.warn) : (gap <= 30 ? tk.text : tk.sec));
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: Text.rich(TextSpan(children: [
        TextSpan(text: '$label ', style: ts(size: 12, c: tk.faint)),
        TextSpan(text: '${dayLabel(d)}${gap >= 0 && gap <= 60 ? ' (${gap == 0 ? 'today' : '$gap days'})' : ''}', style: ts(size: 12, c: c, tab: true)),
      ])),
    );
  }

  Widget _row(Contract c, Day today) {
    final sel = selected == c.id;
    return Hoverable(
      builder: (h) => GestureDetector(
        onTap: () => _open(c.id),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: sel ? lk.tint(tk.panel, 0.12) : (h ? tk.raised : tk.panel),
              borderRadius: BorderRadius.circular(lk.rPanel),
              border: Border.all(color: sel ? lk.outline : tk.line, width: sel ? lk.outlineWidth : 1),
            ),
            child: Row(children: [
              Icon(c.kind == 'payment' ? Icons.payments_outlined : (c.kind == 'contract' ? Icons.description_outlined : Icons.event_busy_outlined), size: 20 * sc, color: tk.sec),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(c.name, style: ts(w: FontWeight.w600), maxLines: isPhone ? 2 : 1, overflow: TextOverflow.ellipsis)),
                    if (c.provider.isNotEmpty) ...[const SizedBox(width: 8), Flexible(child: Text(c.provider, style: ts(c: tk.sec), overflow: TextOverflow.ellipsis))],
                    if (c.category.isNotEmpty) ...[const SizedBox(width: 8), TagChip(c.category, tk.sec)],
                    if (c.autoRenew) ...[const SizedBox(width: 8), Tooltip(message: 'Renews by itself', child: Icon(Icons.autorenew, size: 14 * sc, color: tk.faint))],
                    if (c.files.isNotEmpty) ...[const SizedBox(width: 6), Icon(Icons.attach_file, size: 13 * sc, color: tk.faint)],
                  ]),
                  const SizedBox(height: 3),
                  Wrap(children: [
                    _date(c.kind == 'payment' ? 'Next' : 'Renews', c.next, today),
                    _date(c.kind == 'expiry' ? 'Expires' : 'Ends', c.end, today),
                    _date('Cancel by', c.noticeBy, today, notice: true),
                    if (c.account.isNotEmpty) Text('· ${c.account}', style: ts(size: 12, c: tk.faint)),
                  ]),
                ]),
              ),
              if (c.amount != null)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(money(c.amount!, c.currency), style: ts(w: FontWeight.w700, tab: true)),
                  if (c.freq != 'none') Text(freqText(c), style: ts(size: 12, c: tk.faint)),
                ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class ContractEditor extends StatefulWidget {
  const ContractEditor({super.key, required this.c, required this.onClose});
  final Contract c;
  final VoidCallback onClose;
  @override
  State<ContractEditor> createState() => _ContractEditorState();
}

class _ContractEditorState extends State<ContractEditor> {
  Contract get c => st.get(T.contract, widget.c.id) as Contract;
  late final name = TextEditingController(text: widget.c.name);
  late final provider = TextEditingController(text: widget.c.provider);
  late final category = TextEditingController(text: widget.c.category);
  late final amount = TextEditingController(text: widget.c.amount == null ? '' : '${widget.c.amount}');
  late final every = TextEditingController(text: '${widget.c.every}');
  late final notice = TextEditingController(text: widget.c.notice == null ? '' : '${widget.c.notice}');
  late final account = TextEditingController(text: widget.c.account);
  late final notes = TextEditingController(text: widget.c.notes);
  Timer? _t;
  bool dragging = false;

  void _later(Map<String, Object?> f) {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 500), () => st.update(c, f));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Widget _dateBtn(String label, Day? d, String field) => FormRow(
        label,
        Builder(
          builder: (b) => Btn(d == null ? 'Set a date' : fullDayLabel(d), icon: Icons.calendar_today_outlined, dense: true, onTap: () async {
            final r = await pickDay(b, d);
            if (r != null) st.update(c, {field: r.$2?.toString()});
          }),
        ),
      );

  Future<void> _addFiles(List<String> paths) async {
    final files = [...c.files];
    for (final pth in paths) {
      final f = await attachFile(pth, 'contracts');
      if (f != null) files.add(f);
    }
    st.update(c, {'files': files});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final x = c;
        final ops = st.history(OpQuery(eid: x.id, limit: 200));
        return Container(
          color: tk.panel,
          child: Column(children: [
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: tk.line))),
              child: Row(children: [
                Text(kindNames[x.kind] ?? '', style: ts(w: FontWeight.w600)),
                const Spacer(),
                if (x.kind == 'payment' && x.next != null)
                  Btn('Mark paid', icon: Icons.check, dense: true, onTap: () {
                    final next = x.after(x.next!);
                    st.update(x, {'next': next?.toString()}, kind: 'paid', extra: {
                      'for': x.next.toString(),
                      if (x.amount != null) 'amount': money(x.amount!, x.currency),
                    });
                    toastAction('Paid ${x.name}${next == null ? '' : ' · next ${dayLabel(next)}'}', 'Undo', () => st.undo());
                  }),
                const SizedBox(width: 4),
                Builder(
                  builder: (b) => IconBtn(Icons.more_horiz, onTap: () async {
                    final r = await menuAt(b, [
                      ('Make a task for the next date', Icons.add_task, 'task'),
                      (x.archived ? 'Unarchive' : 'Archive', Icons.archive_outlined, 'archive'),
                      ('Delete', Icons.delete_outline, 'delete'),
                    ], width: 260);
                    if (!context.mounted) return;
                    if (r == 'task') {
                      final d = x.noticeBy ?? x.next ?? x.end;
                      final id = st.addTask(
                        title: x.kind == 'payment' ? 'Pay ${x.name}' : (x.noticeBy != null ? 'Decide on ${x.name} (notice due)' : '${x.name} ${x.kind == 'expiry' ? 'expires' : 'ends'}'),
                        due: d == null ? null : Due(date: d),
                        notes: x.notes,
                      );
                      toastAction('Task added', 'Open', () {
                        Nav.I.go(PageId.tasks);
                        Nav.I.openTask(id);
                      });
                    }
                    if (r == 'archive') st.update(x, {'archived': !x.archived}, kind: x.archived ? 'unarchive' : 'archive');
                    if (r == 'delete') {
                      await deleteWithConfirm(context, x);
                      widget.onClose();
                    }
                  }),
                ),
                IconBtn(Icons.close, tooltip: 'Close', onTap: widget.onClose),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.all(14), children: [
                FormRow('Kind', Seg<String>(value: x.kind, items: const [('payment', 'Payment'), ('contract', 'Contract'), ('expiry', 'Expiry')], onChanged: (v) => st.update(x, {'kind': v}))),
                FormRow('Name', Field(controller: name, onChanged: (v) => _later({'name': v.trim()}))),
                FormRow(x.kind == 'expiry' ? 'Issued by' : 'Provider', Field(controller: provider, onChanged: (v) => _later({'provider': v.trim()}))),
                FormRow('Category', Field(controller: category, hint: 'Bills, insurance, phone, ID…', onChanged: (v) => _later({'category': v.trim()}))),
                if (x.kind != 'expiry') ...[
                  FormRow('Amount', Row(children: [
                    SizedBox(width: 130, child: Field(controller: amount, hint: '0.00', onChanged: (v) => _later({'amount': double.tryParse(v.replaceAll(RegExp(r'[^0-9.]'), ''))}))),
                    const SizedBox(width: 8),
                    Drop<String>(value: x.currency, items: [for (final cu in {...currencies, x.currency}) (cu, cu)], onChanged: (v) => st.update(x, {'currency': v})),
                  ])),
                  FormRow('How often', Row(children: [
                    Drop<String>(value: x.freq, items: [for (final e in freqNames.entries) (e.key, e.value)], onChanged: (v) => st.update(x, {'freq': v})),
                    if (x.freq != 'none') ...[
                      const SizedBox(width: 8),
                      Text('every', style: ts(c: tk.sec)),
                      const SizedBox(width: 6),
                      SizedBox(width: 60, child: Field(controller: every, onChanged: (v) => _later({'every': (int.tryParse(v) ?? 1).clamp(1, 99)}))),
                    ],
                  ])),
                ],
                _dateBtn('Started', x.start, 'start'),
                if (x.kind != 'expiry') _dateBtn(x.kind == 'payment' ? 'Next payment' : 'Next renewal', x.next, 'next'),
                _dateBtn(x.kind == 'expiry' ? 'Expires' : 'Ends', x.end, 'end'),
                if (x.kind != 'expiry') ...[
                  FormRow('Notice', Row(children: [
                    SizedBox(width: 70, child: Field(controller: notice, hint: '30', onChanged: (v) => _later({'notice': int.tryParse(v)}))),
                    const SizedBox(width: 8),
                    Text(x.noticeBy == null ? 'days\' notice to cancel' : 'days · cancel by ${fullDayLabel(x.noticeBy!)}', style: ts(c: tk.sec)),
                  ])),
                  FormRow('Renews itself', Switch(value: x.autoRenew, onChanged: (v) => st.update(x, {'autoRenew': v}))),
                ],
                FormRow('Account used', Field(controller: account, hint: 'e.g. Monzo, credit card', onChanged: (v) => _later({'account': v.trim()}))),
                FormRow('Remind me', Wrap(spacing: 4, runSpacing: 4, children: [
                  for (final d in const [60, 30, 14, 7, 3, 1, 0])
                    Pill(d == 0 ? 'On the day' : '$d days before', active: x.remind.contains(d), onTap: () {
                      final r = [...x.remind];
                      r.contains(d) ? r.remove(d) : r.add(d);
                      r.sort((a, b) => b.compareTo(a));
                      st.update(x, {'remind': r});
                    }),
                ])),
                const SizedBox(height: 6),
                Text('Notes', style: ts(c: tk.sec)),
                const SizedBox(height: 4),
                TextField(
                  controller: notes,
                  minLines: 3,
                  maxLines: 10,
                  style: ts(),
                  cursorColor: lk.acc,
                  onChanged: (v) => _later({'notes': v}),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: tk.field,
                    hintText: 'Policy numbers, how to cancel, phone numbers…',
                    hintStyle: ts(c: tk.faint),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: tk.line)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(lk.rControl), borderSide: BorderSide(color: tk.line)),
                  ),
                ),
                SectionTitle('Documents', trailing: Btn('Attach', icon: Icons.attach_file, dense: true, onTap: () async {
                  final r = await FilePicker.pickFiles();
                  if (r.isNotEmpty) await _addFiles([for (final f in r) if (f.path != null) f.path!]);
                })),
                DropTarget(
                  onDragEntered: (_) => setState(() => dragging = true),
                  onDragExited: (_) => setState(() => dragging = false),
                  onDragDone: (d) {
                    setState(() => dragging = false);
                    _addFiles([for (final f in d.files) f.path]);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: tk.field, borderRadius: BorderRadius.circular(lk.rControl), border: Border.all(color: dragging ? lk.acc : tk.line)),
                    child: x.files.isEmpty
                        ? Text('Drop files here (contracts, policies, receipts).', style: ts(c: tk.faint))
                        : Column(children: [
                            for (final f in x.files)
                              Row(children: [
                                Icon(Icons.insert_drive_file_outlined, size: 15 * sc, color: tk.sec),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => openPath(attachmentPath(f)),
                                    child: MouseRegion(cursor: SystemMouseCursors.click, child: Text(f['name'] as String? ?? 'file', style: ts(c: lk.acc), overflow: TextOverflow.ellipsis)),
                                  ),
                                ),
                                IconBtn(Icons.close, size: 14, box: 24, tooltip: 'Remove', onTap: () async {
                                  final ok = await confirm(context, 'Remove ${f['name']}?', 'The copy Docket keeps goes to the Recycle Bin.', confirmLabel: 'Send to Recycle Bin', danger: true);
                                  if (!ok) return;
                                  try {
                                    final pth = attachmentPath(f);
                                    if (File(pth).existsSync()) await sendToRecycleBin(pth);
                                    st.update(x, {'files': x.files.where((e) => e != f).toList()});
                                  } catch (e) {
                                    toast('$e', ToastKind.error);
                                  }
                                }),
                              ]),
                          ]),
                  ),
                ),
                SectionTitle('History'),
                for (final o in ops)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(opIcon(o).$1, size: 14 * sc, color: opIcon(o).$2),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          o.kind == 'paid' ? 'Paid${o.extra['amount'] == null ? '' : ' ${o.extra['amount']}'} for ${valueText('next', o.extra['for'])}' : '${describeOp(o).$1} ${describeOp(o).$3}'.trim(),
                          style: ts(size: 12, c: tk.sec),
                        ),
                      ),
                      Text(whenText(o.ts), style: ts(size: 12, c: tk.faint, tab: true)),
                    ]),
                  ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}
