import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

/// Pantau split budget [trip] dari server selama layar terbuka (pelunasan dikonfirmasi anggota lain langsung
/// terlihat). Tanpa Firebase (mode demo) tidak melakukan apa-apa.
mixin SplitWatch<T extends StatefulWidget> on State<T> {
  Trip get splitTrip;
  void Function()? _stopWatch;

  @override
  void initState() {
    super.initState();
    _stopWatch = AppScope.read(context).onWatchSplit?.call(splitTrip);
  }

  @override
  void dispose() {
    _stopWatch?.call();
    super.dispose();
  }
}

/// Nama tampilan peserta: nama depan, ditambah keterangan "mantan anggota" / "peserta tambahan".
String personText(SplitPerson p, {bool full = false}) => '${full ? p.name : p.first}${p.label == null ? '' : ' (${p.label})'}';

/// "Ani", "Ani dan Budi", "Ani, Budi, dan 2 lainnya".
String namesText(List<String> names) => switch (names.length) {
  0 => '-',
  1 => names[0],
  2 => '${names[0]} dan ${names[1]}',
  _ => '${names[0]}, ${names[1]}, dan ${names.length - 2} lainnya',
};

/// Minta nominal rupiah (pelunasan, boleh sebagian): 1 sampai [max].
Future<int?> askAmount(BuildContext context, {required String title, String? sub, required int initial, required int max, required String action}) {
  final c = TextEditingController(text: thousands(initial));
  return showNgSheet<int>(
    context,
    title: title,
    sub: sub,
    dispose: [c],
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final n = parseRupiah(c.text);
        final err = n <= 0 ? 'Isi nominal' : (n > max ? 'Paling banyak ${rp(max)}' : null);
        return Gap(
          14,
          children: [
            NgField(
              label: 'Nominal',
              controller: c,
              prefixText: 'Rp',
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsFormatter()],
              helper: n < max && err == null ? 'Sebagian: sisa ${rp(max - n)} tetap tercatat sebagai utang.' : null,
              error: err,
              autofocus: true,
              onChanged: (_) => set(() {}),
            ),
            NgButton(action, expand: true, onPressed: err == null ? () => Navigator.pop(ctx, n) : null),
          ],
        );
      },
    ),
  );
}

/// Minta nama peserta tambahan (baru atau ganti nama).
Future<String?> askGuestName(BuildContext context, {String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showNgSheet<String>(
    context,
    title: initial.isEmpty ? 'Tambah peserta' : 'Ganti nama peserta',
    sub: 'Peserta tambahan hanya ada di split budget, bukan anggota trip.',
    dispose: [c],
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Gap(
        14,
        children: [
          NgField(label: 'Nama', controller: c, hint: 'Misal: Pak Sopir', maxLength: 60, autofocus: true, onChanged: (_) => set(() {})),
          NgButton('Simpan', expand: true, onPressed: c.text.trim().isEmpty ? null : () => Navigator.pop(ctx, c.text.trim())),
        ],
      ),
    ),
  );
}

/// 7.1 Split budget: saldo per orang, saran transfer, pelunasan (dengan konfirmasi), dan peserta tambahan.
class SplitBudgetPage extends StatefulWidget {
  const SplitBudgetPage({super.key, required this.trip});
  final Trip trip;

  @override
  State<SplitBudgetPage> createState() => _SplitBudgetPageState();
}

class _SplitBudgetPageState extends State<SplitBudgetPage> with SplitWatch {
  @override
  Trip get splitTrip => widget.trip;

  Future<void> _settle(AppState app, SplitBook book, Transfer tr, {required bool claim}) async {
    final from = book.person(tr.from), to = book.person(tr.to);
    final n = await askAmount(
      context,
      title: claim ? 'Saya sudah transfer' : 'Catat pelunasan',
      sub: claim
          ? 'Ke ${personText(to, full: true)}. Menunggu konfirmasi ${to.canConfirm ? 'penerima atau ' : ''}pemilik/editor trip.'
          : '${personText(from, full: true)} ke ${personText(to, full: true)}. Langsung dikonfirmasi.',
      initial: tr.amount,
      max: tr.amount,
      action: claim ? 'Kirim untuk dikonfirmasi' : 'Catat lunas',
    );
    if (n == null || !mounted) return;
    final ok = claim ? app.claimTransfer(widget.trip, tr.to, n) != null : app.recordSettlement(widget.trip, tr.from, tr.to, n) != null;
    showNgSnack(
      context,
      !ok ? 'Pelunasan tidak bisa dicatat.' : (claim ? 'Tercatat, menunggu konfirmasi.' : 'Pelunasan ${rp(n)} tercatat.'),
      kind: ok ? SnackKind.success : SnackKind.error,
    );
  }

  Future<void> _deleteSettlement(AppState app, SplitBook book, Settlement s) async {
    final r = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus catatan pelunasan?',
      body: '${book.person(s.from).first} ke ${book.person(s.to).first} ${rp(s.amount)}. Saldo dihitung ulang tanpa catatan ini.',
      actions: const [
        DialogAction('Hapus', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r == true) app.deleteSettlement(widget.trip, s);
  }

  Future<void> _guest(AppState app, {SplitGuest? edit}) async {
    final name = await askGuestName(context, initial: edit?.name ?? '');
    if (name == null) return;
    app.saveGuest(widget.trip, name, edit: edit);
  }

  /// "Hubungkan ke anggota": pilih anggota trip yang punya akun, konfirmasi (menyebut kedua nama), lalu semua
  /// catatan [p] (peserta tambahan, mantan anggota, atau akun dihapus) pindah ke anggota itu.
  Future<void> _link(AppState app, SplitPerson p) async {
    final t = widget.trip;
    final guest = p.kind == PersonKind.guest;
    final members = [
      for (final m in app.linkableMembers(t))
        if (m.uid != p.id) m,
    ];
    final m = await showNgSheet<Member>(
      context,
      title: 'Hubungkan ${p.name} ke anggota',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            guest
                ? 'Pilih anggota trip yang sebenarnya adalah ${p.name}.'
                : 'Pilih akun anggota trip yang sekarang dipakai ${p.name} (${p.label}), misalnya akun barunya.',
            style: AppText.small.muted,
          ),
          const SizedBox(height: 8),
          for (final m in members)
            ListRow(
              lead: Avatar(m.name, size: 32, tint: m.tint, uid: m.uid),
              title: m.name,
              sub: shownHandle(m.uid!, m.handle),
              padH: 0,
              onTap: () => Navigator.pop(ctx, m),
            ),
        ],
      ),
    );
    if (m == null || !mounted) return;
    final ok = await showNgDialog(
      context,
      icon: 'link',
      title: guest ? 'Hubungkan ke ${m.name}?' : 'Pindahkan semua catatan ${personText(p, full: true)} ke ${m.name}?',
      body: guest
          ? 'Semua pengeluaran dan pelunasan atas nama ${p.name} dipindah ke ${m.name}, lalu ${p.name} dihapus dari peserta '
                'tambahan. Tidak bisa dibatalkan.'
          : 'Semua pengeluaran dan pelunasan atas nama ${p.name} (${p.label}) dipindah ke akun ${m.name}. Pastikan orangnya '
                'sama. Tidak bisa dibatalkan.',
      actions: [
        DialogAction(guest ? 'Hubungkan' : 'Pindahkan', kind: BtnKind.primary, value: true),
        const DialogAction('Batal'),
      ],
    );
    if (ok != true || !mounted) return;
    final err = app.linkToMember(t, p.id, m.uid!);
    showNgSnack(context, err ?? '${p.name} sekarang tercatat sebagai ${m.name}.', kind: err == null ? SnackKind.success : SnackKind.error);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = widget.trip;
    final book = SplitBook.of(t);
    final manage = app.canManageSplit(t);
    final me = app.splitMe;
    final people = [
      for (final p in book.people.values)
        if (p.kind == PersonKind.member || p.kind == PersonKind.guest || (book.paid[p.id] ?? 0) != 0 || (book.owed[p.id] ?? 0) != 0 || (book.balance[p.id] ?? 0) != 0) p,
    ];
    final guests = t.split.guests.values.toList()..sort((a, b) => a.name.compareTo(b.name));

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: 'Split budget', sub: t.title),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              FactStrip([
                ('Total pengeluaran', rp(book.total)),
                ('Peserta', '${people.length} orang'),
                ('Menunggu konfirmasi', '${book.pending.length}'),
              ]),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Saldo per orang', style: AppText.h2),
                  const SizedBox(height: 4),
                  Text('Dibayar dikurangi bagian, ditambah pelunasan yang sudah dikonfirmasi.', style: AppText.small.muted),
                  const SizedBox(height: 8),
                  BoxList(
                    inset: 56,
                    children: [
                      for (final p in people)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: _BalanceRow(
                            p: p,
                            book: book,
                            me: p.id == me,
                            // Mantan anggota / akun dihapus: pemilik/editor memindah catatannya ke akun anggota.
                            onLink: manage && (p.kind == PersonKind.former || p.kind == PersonKind.deleted) && app.linkableMembers(t).isNotEmpty
                                ? () => _link(app, p)
                                : null,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Saran transfer', style: AppText.h2),
                  const SizedBox(height: 8),
                  if (book.suggestions.isEmpty)
                    Text(
                      book.total == 0 ? 'Belum ada pengeluaran yang dicatat.' : 'Semua sudah pas, tidak ada yang perlu transfer.',
                      style: AppText.body.muted,
                    )
                  else
                    BoxList(
                      inset: 14,
                      children: [
                        for (final tr in book.suggestions)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            child: _TransferRow(
                              tr: tr,
                              book: book,
                              waiting: book.pending.where((s) => s.from == tr.from && s.to == tr.to).fold(0, (a, s) => a + s.amount),
                              // Utang sendiri ke anggota: "Saya sudah transfer" (menunggu konfirmasi), juga untuk
                              // pemilik/editor. "Catat lunas" (langsung dikonfirmasi): pemilik/editor untuk utang orang
                              // lain, atau utang sendiri ke peserta tambahan.
                              action: app.canRecordSettlement(t, tr.from, tr.to)
                                  ? NgButton('Catat lunas', kind: BtnKind.secondary, size: BtnSize.md, onPressed: () => _settle(app, book, tr, claim: false))
                                  : tr.from == me
                                  ? NgButton('Saya sudah transfer', kind: BtnKind.secondary, size: BtnSize.md, onPressed: () => _settle(app, book, tr, claim: true))
                                  : null,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              if (book.settlements.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pelunasan', style: AppText.h2),
                    const SizedBox(height: 4),
                    Text('Hanya pelunasan yang dikonfirmasi yang mengurangi saldo.', style: AppText.small.muted),
                    const SizedBox(height: 8),
                    BoxList(
                      inset: 14,
                      children: [
                        for (final s in book.settlements)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            child: _SettlementRow(
                              s: s,
                              book: book,
                              onDecide: app.canDecide(t, s) ? (ok) => app.decideSettlement(t, s, ok) : null,
                              onDelete: manage && !s.legacy ? () => _deleteSettlement(app, book, s) : null,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              if (manage || guests.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('Peserta tambahan', style: AppText.h2)),
                        if (manage) TextLink('Tambah', icon: 'add', style: AppText.smallStrong, onTap: () => _guest(app)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('Ikut patungan tapi bukan anggota trip, misalnya sopir atau teman yang tidak punya akun.', style: AppText.small.muted),
                    if (guests.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      BoxList(
                        inset: 56,
                        children: [
                          for (final g in guests)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              child: Row(
                                children: [
                                  Avatar(g.name, size: 32, tint: book.person(g.id).tint),
                                  const SizedBox(width: 12),
                                  Expanded(child: Text(g.name, style: AppText.body)),
                                  if (manage) ...[
                                    if (app.linkableMembers(t).isNotEmpty)
                                      IconBtn('link', label: 'Hubungkan ${g.name} ke anggota', size: 40, iconSize: 20, onTap: () => _link(app, book.person(g.id))),
                                    IconBtn('edit', label: 'Ganti nama ${g.name}', size: 40, iconSize: 20, onTap: () => _guest(app, edit: g)),
                                    IconBtn(
                                      'delete',
                                      label: 'Hapus ${g.name}',
                                      size: 40,
                                      iconSize: 20,
                                      onTap: () {
                                        final err = app.deleteGuest(t, g);
                                        if (err != null) showNgSnack(context, err, kind: SnackKind.error);
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              Text('Dihitung otomatis dari ${book.expenses.length} transaksi di menu Pengeluaran.', style: AppText.small.muted),
            ],
          ),
        ],
      ),
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.p, required this.book, required this.me, this.onLink});
  final SplitPerson p;
  final SplitBook book;
  final bool me;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    final bal = book.balance[p.id] ?? 0;
    final settled = book.settledNet[p.id] ?? 0;
    return Row(
      children: [
        Avatar(p.name, size: 36, tint: p.tint, uid: p.hasAccount ? p.id : null),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${p.first}${me ? ' (kamu)' : ''}', style: AppText.bodyStrong),
              if (p.label != null) Text(p.label!, style: AppText.small.muted),
              const SizedBox(height: 2),
              Text(
                'Dibayar ${rp(book.paid[p.id] ?? 0)}, bagian ${rp(book.owed[p.id] ?? 0)}'
                '${settled == 0 ? '' : ', pelunasan ${settled > 0 ? 'dikirim' : 'diterima'} ${rp(settled.abs())}'}',
                style: AppText.small.muted,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(bal > 0 ? '+${rp(bal)}' : rp(bal), style: AppText.bodyStrong.c(bal >= 0 ? AppColors.positive : AppColors.negative)),
            const SizedBox(height: 2),
            Text(bal > 0 ? 'menerima' : (bal < 0 ? 'berutang' : 'pas'), style: AppText.small.muted),
          ],
        ),
        if (onLink != null) IconBtn('link', label: 'Hubungkan ${p.name} ke anggota', size: 40, iconSize: 20, onTap: onLink),
      ],
    );
  }
}

class _TransferRow extends StatelessWidget {
  const _TransferRow({required this.tr, required this.book, required this.waiting, this.action});
  final Transfer tr;
  final SplitBook book;
  final int waiting;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                style: AppText.body,
                children: [
                  TextSpan(text: personText(book.person(tr.from)), style: AppText.bodyStrong),
                  const TextSpan(text: ' transfer ke '),
                  TextSpan(text: personText(book.person(tr.to)), style: AppText.bodyStrong),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(rp(tr.amount), style: AppText.small.muted),
            // Teks biasa (bukan Pill): kolom ini bisa sempit di samping tombol, jadi harus bisa membungkus.
            if (waiting > 0) ...[const SizedBox(height: 2), Text('${rp(waiting)} menunggu konfirmasi', style: AppText.smallStrong)],
          ],
        ),
      ),
      if (action != null) ...[const SizedBox(width: 8), action!],
    ],
  );
}

class _SettlementRow extends StatelessWidget {
  const _SettlementRow({required this.s, required this.book, this.onDecide, this.onDelete});
  final Settlement s;
  final SplitBook book;
  final void Function(bool accept)? onDecide;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final at = DateTime.fromMillisecondsSinceEpoch(s.at);
    final kind = switch (s.status) {
      SettleStatus.confirmed => PillKind.positive,
      SettleStatus.pending => PillKind.warning,
      SettleStatus.rejected => PillKind.negative,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      style: AppText.body,
                      children: [
                        TextSpan(text: personText(book.person(s.from)), style: AppText.bodyStrong),
                        const TextSpan(text: ' ke '),
                        TextSpan(text: personText(book.person(s.to)), style: AppText.bodyStrong),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${rp(s.amount)}${s.at == 0 ? '' : ', ${at.day} ${monthsShort[at.month - 1]} ${fromMinutes(at.hour * 60 + at.minute)}'}',
                    style: AppText.small.muted,
                  ),
                  const SizedBox(height: 4),
                  Pill(s.status.label, kind: kind, icon: s.status == SettleStatus.confirmed ? 'check' : null),
                ],
              ),
            ),
            if (onDelete != null) IconBtn('delete', label: 'Hapus catatan pelunasan', size: 40, iconSize: 20, onTap: onDelete),
          ],
        ),
        if (onDecide != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              NgButton('Konfirmasi', size: BtnSize.md, onPressed: () => onDecide!(true)),
              const SizedBox(width: 8),
              NgButton('Tolak', kind: BtnKind.secondary, size: BtnSize.md, onPressed: () => onDecide!(false)),
            ],
          ),
        ],
      ],
    );
  }
}
