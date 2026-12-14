import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../extras/split_budget_page.dart';

String expenseTime(Trip t, SplitExpense e) {
  final d = t.dayDate(e.day);
  return d == null
      ? 'Hari ${e.day + 1} pukul ${e.time}'
      : 'Hari ${e.day + 1}, ${weekdaysLong[d.weekday - 1]} ${d.day} ${monthsShort[d.month - 1]} pukul ${e.time}';
}

/// "Dibayar Ani", "Dibayar Ani dan Budi".
String payersText(SplitBook book, SplitExpense e) => namesText([for (final id in e.paid.keys) book.person(id).first]);

/// 6.5 Pengeluaran: daftar + detail.
class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key, required this.trip});
  final Trip trip;

  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> with SplitWatch {
  @override
  Trip get splitTrip => widget.trip;

  Trip get trip => widget.trip;

  void _detail(BuildContext context, SplitBook book, SplitExpense e) {
    final app = AppScope.read(context);
    List<(String, String)> rows(Map<String, int> m) => [for (final x in m.entries) (personText(book.person(x.key)), rp(x.value))];
    showNgSheet<void>(
      context,
      title: e.name,
      scroll: true,
      builder: (ctx) => Gap(
        16,
        children: [
          Text(rp(e.amount), style: AppText.display),
          KeyValueBox([
            ('Kategori', e.cat.label),
            ('Waktu', expenseTime(trip, e)),
            ('Pembagian', '${e.mode.label}, ${e.shares.length} orang'),
          ]),
          Text('Dibayar oleh', style: AppText.bodyStrong),
          KeyValueBox(rows(e.paid)),
          Text('Dibagi ke', style: AppText.bodyStrong),
          KeyValueBox(rows(e.shares)),
          if (e.receipt != null) Photo(e.receipt, width: 120, height: 120, radius: AppRadius.inner, semantic: 'Foto struk'),
          if (e.legacy) Text('Catatan lama, sedang dipindahkan ke format baru. Bisa diubah setelah selesai.', style: AppText.small.muted),
          // Viewer (Hanya lihat): tanpa Hapus dan Edit.
          if (app.canManageSplit(trip) && !e.legacy)
            Row(
              children: [
                NgButton(
                  'Hapus',
                  kind: BtnKind.dangerText,
                  icon: 'delete',
                  onPressed: () async {
                    final r = await showNgDialog(
                      ctx,
                      icon: 'delete',
                      title: 'Hapus pengeluaran ini?',
                      body: '${e.name} (${rp(e.amount)}) dihapus dari catatan dan pembagian biaya.',
                      actions: const [
                        DialogAction('Hapus', kind: BtnKind.danger, value: true),
                        DialogAction('Batal'),
                      ],
                    );
                    if (r == true && ctx.mounted) {
                      Navigator.pop(ctx);
                      app.deleteExpense(trip, e);
                    }
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NgButton(
                    'Edit',
                    kind: BtnKind.secondary,
                    icon: 'edit',
                    expand: true,
                    onPressed: () {
                      Navigator.pop(ctx);
                      push(context, AddExpensePage(trip: trip, edit: e), fullscreen: true);
                    },
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final book = SplitBook.of(trip);
    final list = book.expenses;
    final manage = app.canManageSplit(trip);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: 'Pengeluaran', sub: trip.title),
      body: ListView(
        // Viewer tanpa bar bawah: isi terakhir harus bisa digulir sampai di atas navigasi HP.
        padding: manage
            ? const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16)
            : withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16)),
        children: [
          Gap(
            14,
            children: [
              NgCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total pengeluaran tercatat', style: AppText.small.muted),
                    const SizedBox(height: 4),
                    Text(rp(book.total), style: AppText.display),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(child: Text('${list.length} pengeluaran, ${book.active.length} peserta', style: AppText.small.muted)),
                        TextLink(
                          'Split budget',
                          style: AppText.smallStrong,
                          onTap: () => push(context, SplitBudgetPage(trip: trip)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (list.isEmpty)
                const EmptyState(
                  icon: 'payments',
                  title: 'Belum ada pengeluaran',
                  text: 'Catat tiket, makan, dan transportasi supaya pembagian biaya dihitung otomatis.',
                  height: 220,
                )
              else
                BoxList(
                  children: [
                    for (final e in list)
                      Tap(
                        onTap: () => _detail(context, book, e),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppIcon(e.cat.icon, size: 22, color: AppColors.muted),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Nominal sejajar judul; judul panjang membungkus, tidak dipotong.
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(child: Text(e.name, style: AppText.bodyStrong)),
                                        const SizedBox(width: 12),
                                        Text(rp(e.amount), style: AppText.bodyStrong),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Dibayar ${payersText(book, e)}, dibagi ${e.shares.length} orang. Hari ${e.day + 1} pukul ${e.time}',
                                      style: AppText.small.muted,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: !manage
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
                child: NgButton(
                  'Tambah pengeluaran',
                  icon: 'add',
                  expand: true,
                  onPressed: () => push(context, AddExpensePage(trip: trip), fullscreen: true),
                ),
              ),
            ),
    );
  }
}

/// 6.5 Tambah / edit pengeluaran: pembayar (satu atau beberapa), dibagi ke siapa (Rata atau Per orang),
/// dan pajak/servis yang dibagi sebanding bagian tiap orang.
class AddExpensePage extends StatefulWidget {
  const AddExpensePage({super.key, required this.trip, this.edit});
  final Trip trip;
  final SplitExpense? edit;

  @override
  State<AddExpensePage> createState() => _AddExpensePageState();
}

class _AddExpensePageState extends State<AddExpensePage> {
  late final e = widget.edit;
  late final name = TextEditingController(text: e?.name ?? '');
  late final amount = TextEditingController(text: e == null ? '' : thousands(e!.amount));
  late ExpenseCat cat = e?.cat ?? ExpenseCat.makan;
  late int day = e?.day ?? AppScope.read(context).currentDay(widget.trip);
  late String? receipt = e?.receipt;
  late SplitMode mode = e?.mode ?? SplitMode.equal;

  /// Pembayar dan yang ikut menanggung, urut pilihan. Nominal di controller (dipakai kalau lebih dari satu
  /// pembayar, atau mode Per orang).
  final List<String> payers = [];
  final List<String> sharers = [];
  final Map<String, TextEditingController> payCtl = {};
  final Map<String, TextEditingController> shareCtl = {};
  bool tried = false;

  TextEditingController _ctl(Map<String, TextEditingController> m, String id, [int? v]) =>
      m.putIfAbsent(id, () => TextEditingController(text: v == null || v == 0 ? '' : thousands(v)));

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    final book = SplitBook.of(widget.trip);
    if (e != null) {
      for (final x in e!.paid.entries) {
        payers.add(x.key);
        _ctl(payCtl, x.key, x.value);
      }
      for (final x in e!.shares.entries) {
        sharers.add(x.key);
        _ctl(shareCtl, x.key, x.value);
      }
    } else {
      final active = book.active;
      final me = active.where((p) => p.id == app.splitMe).firstOrNull;
      if (me != null || active.isNotEmpty) payers.add((me ?? active.first).id);
      sharers.addAll([for (final p in active) if (p.kind == PersonKind.member) p.id]);
      if (sharers.isEmpty) sharers.addAll(active.map((p) => p.id));
    }
  }

  int get total => parseRupiah(amount.text);

  Map<String, int> get paid => payers.length == 1 ? {payers.first: total} : {for (final id in payers) id: parseRupiah(_ctl(payCtl, id).text)};

  Map<String, int> get shares => mode == SplitMode.equal
      ? splitEqual(total, sharers, paid)
      : {for (final id in sharers) id: parseRupiah(_ctl(shareCtl, id).text)};

  SplitExpense _build() {
    final base = e?.copy();
    final now = DateTime.now();
    return SplitExpense(
      id: base?.id ?? AppScope.read(context).newSplitId('x'),
      name: name.text.trim(),
      cat: cat,
      amount: total,
      day: day,
      time: base?.time ?? fromMinutes(now.hour * 60 + now.minute),
      receipt: receipt,
      paid: paid,
      shares: shares,
      mode: mode,
      names: {for (final id in {...payers, ...sharers}) id: SplitBook.of(widget.trip).person(id).name},
      createdBy: base?.createdBy,
      createdAt: base?.createdAt,
    );
  }

  void _save() {
    setState(() => tried = true);
    final x = _build();
    final err = validateExpense(x);
    if (err != null) {
      showNgSnack(context, err, kind: SnackKind.error);
      return;
    }
    if (!AppScope.read(context).saveExpense(widget.trip, x)) {
      showNgSnack(context, AppState.viewOnlyText, kind: SnackKind.error);
      return;
    }
    Navigator.pop(context);
    showNgSnack(context, 'Pengeluaran tersimpan.', kind: SnackKind.success);
  }

  void _toggle(List<String> list, String id) => setState(() {
    if (list.contains(id)) {
      if (list.length > 1) list.remove(id);
    } else {
      list.add(id);
    }
  });

  Future<void> _addGuest() async {
    final n = await askGuestName(context);
    if (n == null || !mounted) return;
    final g = AppScope.read(context).saveGuest(widget.trip, n);
    if (g != null) setState(() => sharers.add(g.id));
  }

  /// Pajak/servis: persen dari jumlah bagian, atau nominal (awalnya selisih total dengan jumlah bagian),
  /// dibagi sebanding bagian tiap orang. Sisa pembulatan ke pembayar.
  Future<void> _tax() async {
    final base = shares;
    final gap = total - sumOf(base);
    final c = TextEditingController(text: gap > 0 ? thousands(gap) : '');
    var percent = gap <= 0;
    final result = await showNgSheet<Map<String, int>>(
      context,
      title: 'Pajak/servis',
      sub: 'Dibagi sebanding bagian tiap orang.',
      dispose: [c],
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final pct = double.tryParse(c.text.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
          final next = percent ? addTax(base, paid, percent: pct) : addTax(base, paid, nominal: parseRupiah(c.text));
          final extra = sumOf(next) - sumOf(base);
          return Gap(
            14,
            children: [
              Segmented(
                items: const ['Persen', 'Nominal'],
                active: percent ? 'Persen' : 'Nominal',
                onChanged: (v) => set(() {
                  percent = v == 'Persen';
                  c.clear();
                }),
              ),
              NgField(
                label: percent ? 'Persen' : 'Nominal',
                controller: c,
                prefixText: percent ? null : 'Rp',
                hint: percent ? 'Misal: 11 atau 15,5' : '',
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: percent ? null : [ThousandsFormatter()],
                helper: 'Tambahan ${rp(extra)}, jumlah bagian jadi ${rp(sumOf(next))}.',
                autofocus: true,
                onChanged: (_) => set(() {}),
              ),
              NgButton('Bagi pajak/servis', expand: true, onPressed: extra <= 0 ? null : () => Navigator.pop(ctx, next)),
            ],
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      for (final x in result.entries) {
        _ctl(shareCtl, x.key).text = thousands(x.value);
      }
      if (total == 0) amount.text = thousands(sumOf(result));
    });
  }

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    for (final c in [...payCtl.values, ...shareCtl.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _amountRow(SplitPerson p, TextEditingController c, {String? error}) => NgField(
    label: personText(p),
    controller: c,
    prefixText: 'Rp',
    keyboardType: TextInputType.number,
    inputFormatters: [ThousandsFormatter()],
    error: error,
    onChanged: (_) => setState(() {}),
  );

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = widget.trip;
    final book = SplitBook.of(t);
    final date = t.dayDate(day);
    final people = [...book.active, for (final id in {...payers, ...sharers}) if (!book.active.any((p) => p.id == id)) book.person(id)];
    final paidSum = sumOf(paid), shareSum = sumOf(shares);
    final equal = shares;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: e == null ? 'Tambah pengeluaran' : 'Edit pengeluaran', back: 'close'),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              NgField(
                label: 'Nama pengeluaran',
                controller: name,
                hint: 'Misal: Makan siang ikan mas arsik',
                error: tried && name.text.trim().isEmpty ? 'Nama pengeluaran wajib diisi' : null,
                onChanged: (_) => setState(() {}),
              ),
              NgField(
                label: 'Total',
                controller: amount,
                prefixText: 'Rp',
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsFormatter()],
                error: tried && total <= 0 ? 'Isi total pengeluaran' : null,
                onChanged: (_) => setState(() {}),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Kategori', style: AppText.bodyStrong),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final c in ExpenseCat.values) NgChip(c.label, icon: c.icon, selected: c == cat, onTap: () => setState(() => cat = c))],
                  ),
                ],
              ),
              NgField(
                label: 'Hari',
                icon: 'event',
                value: date == null ? 'Hari ${day + 1}' : 'Hari ${day + 1}, ${weekdaysLong[date.weekday - 1]} ${date.day} ${monthsShort[date.month - 1]}',
                trailing: 'expand_more',
                onTap: () async {
                  final d = await showNgSheet<int>(
                    context,
                    title: 'Pilih hari',
                    builder: (ctx) => Column(
                      children: [
                        for (var k = 0; k < t.days; k++)
                          RadioRow(
                            title: 'Hari ${k + 1}',
                            sub: t.dayDate(k) == null ? null : dateLong(t.dayDate(k)!),
                            selected: k == day,
                            onTap: () => Navigator.pop(ctx, k),
                          ),
                      ],
                    ),
                  );
                  if (d != null) setState(() => day = d);
                },
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Dibayar oleh', style: AppText.bodyStrong),
                  const SizedBox(height: 2),
                  Text('Pilih satu atau beberapa orang.', style: AppText.small.muted),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final p in people) NgChip(personText(p), selected: payers.contains(p.id), onTap: () => _toggle(payers, p.id))],
                  ),
                  if (payers.length > 1) ...[
                    const SizedBox(height: 12),
                    Gap(10, children: [for (final id in payers) _amountRow(book.person(id), _ctl(payCtl, id))]),
                    const SizedBox(height: 6),
                    Text(
                      paidSum == total ? 'Jumlah yang dibayar pas dengan total.' : 'Jumlah dibayar ${rp(paidSum)}, selisih ${rp(total - paidSum)} dari total.',
                      style: AppText.small.c(paidSum == total ? AppColors.positive : AppColors.negative),
                    ),
                  ],
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Dibagi ke', style: AppText.bodyStrong)),
                      if (app.canManageSplit(t)) TextLink('Peserta', icon: 'add', style: AppText.smallStrong, onTap: _addGuest),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Segmented(
                    items: [for (final m in SplitMode.values) m.label],
                    active: mode.label,
                    onChanged: (v) => setState(() {
                      final next = SplitMode.values.firstWhere((m) => m.label == v);
                      // Ke Per orang: bagian rata saat ini jadi isian awal.
                      if (next == SplitMode.custom && mode == SplitMode.equal) {
                        for (final x in equal.entries) {
                          _ctl(shareCtl, x.key).text = x.value == 0 ? '' : thousands(x.value);
                        }
                      }
                      mode = next;
                    }),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final p in people) NgChip(personText(p), selected: sharers.contains(p.id), onTap: () => _toggle(sharers, p.id))],
                  ),
                  const SizedBox(height: 12),
                  if (mode == SplitMode.equal)
                    KeyValueBox([for (final id in sharers) (personText(book.person(id)), rp(equal[id] ?? 0))])
                  else ...[
                    Gap(10, children: [for (final id in sharers) _amountRow(book.person(id), _ctl(shareCtl, id))]),
                    const SizedBox(height: 6),
                    Text(
                      shareSum == total ? 'Jumlah bagian pas dengan total.' : 'Jumlah bagian ${rp(shareSum)}, selisih ${rp(total - shareSum)} dari total.',
                      style: AppText.small.c(shareSum == total ? AppColors.positive : AppColors.negative),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        TextLink('Pajak/servis', icon: 'add', style: AppText.smallStrong, onTap: shareSum > 0 ? _tax : null),
                        if (shareSum != total && shareSum > 0)
                          TextLink('Samakan total dengan jumlah bagian', style: AppText.smallStrong, onTap: () => setState(() => amount.text = thousands(shareSum))),
                      ],
                    ),
                  ],
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Foto struk (opsional)', style: AppText.bodyStrong),
                  const SizedBox(height: 8),
                  receipt != null
                      ? Photo(receipt, width: 80, height: 80, radius: AppRadius.inner, semantic: 'Foto struk')
                      : AddPhotoTile(
                          icon: 'photo_camera',
                          label: 'Foto struk',
                          onTap: () async {
                            final p = await pickPhotoSheet(context, title: 'Foto struk');
                            if (p != null && p.isNotEmpty) setState(() => receipt = p);
                          },
                        ),
                ],
              ),
              NgButton('Simpan pengeluaran', expand: true, onPressed: _save),
            ],
          ),
        ],
      ),
    );
  }
}
