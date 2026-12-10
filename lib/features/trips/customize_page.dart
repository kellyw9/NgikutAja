import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'schedule_logic.dart';
import 'trip_forms.dart';

export 'trip_forms.dart';

/// 5.4 Customize Trip, termasuk 5.6 pindahkan, 5.7 tambah hari, 5.9 catatan jadwal, 5.10 status simpan.
class CustomizePage extends StatefulWidget {
  const CustomizePage({super.key, required this.trip, this.initialDay = 0});
  final Trip trip;
  final int initialDay;

  @override
  State<CustomizePage> createState() => _CustomizePageState();
}

class _CustomizePageState extends State<CustomizePage> {
  late Trip t = widget.trip;
  late List<List<Stop>> plan = copyPlan(t.plan);
  late List<String> titles = [for (var d = 0; d < t.days; d++) t.dayTitle(d)];
  late int day = widget.initialDay.clamp(0, t.days - 1);
  int changes = 0;
  bool saving = false;

  void _changed(VoidCallback f) => setState(() {
    f();
    changes++;
  });

  String _dayLabel(int d) {
    final date = t.dayDate(d);
    return date == null ? 'Hari ${d + 1}' : 'Hari ${d + 1}, ${weekdaysLong[date.weekday - 1]} ${date.day} ${monthsShort[date.month - 1]}';
  }

  /// Simpan jadwal. True kalau berhasil. Dipakai tombol "Simpan perubahan" dan "Simpan dan keluar".
  /// Selama menyimpan, tekan ganda diabaikan dan halaman tidak bisa ditutup.
  Future<bool> _save() async {
    if (saving) return false;
    setState(() => saving = true);
    try {
      await AppScope.read(context).saveTripPlan(t, copyPlan(plan), [...titles]);
      if (!mounted) return false;
      setState(() {
        saving = false;
        changes = 0;
      });
      showNgSnack(context, 'Perubahan tersimpan. Pengingat ikut diperbarui.', kind: SnackKind.success);
      return true;
    } on TripConflictException {
      // Trip bersama sudah diubah anggota lain: tidak disimpan supaya tidak menimpa perubahan mereka.
      if (!mounted) return false;
      setState(() => saving = false);
      showNgSnack(
        context,
        'Trip ini baru saja diubah anggota lain, jadi perubahanmu belum disimpan. Muat ulang untuk melihat versi terbaru, lalu ulangi perubahanmu.',
        kind: SnackKind.error,
        action: 'Muat ulang',
        onAction: _reload,
      );
      return false;
    } on DocumentTooLargeException {
      // Data trip melebihi batas satu dokumen: "Coba lagi" tidak akan menolong.
      if (!mounted) return false;
      setState(() => saving = false);
      showNgSnack(context, 'Perubahan belum tersimpan. ${DocumentTooLargeException.message}', kind: SnackKind.error);
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() => saving = false);
      showNgSnack(context, 'Gagal menyimpan. Perubahanmu masih ada di layar.', kind: SnackKind.error, action: 'Coba lagi', onAction: _save);
      return false;
    }
  }

  /// Muat versi terbaru trip dari server dan ganti jadwal di layar dengan versi itu
  /// (perubahan yang belum tersimpan dibuang, sesuai pesan bentrok).
  Future<void> _reload() async {
    try {
      await AppScope.read(context).reloadTrip(t);
    } catch (_) {
      if (mounted) showNgSnack(context, 'Gagal memuat ulang. Periksa koneksi lalu coba lagi.', kind: SnackKind.error);
      return;
    }
    if (!mounted) return;
    setState(() {
      plan = copyPlan(t.plan);
      titles = [for (var d = 0; d < t.days; d++) t.dayTitle(d)];
      day = day.clamp(0, t.days - 1);
      changes = 0;
    });
    showNgSnack(context, 'Trip dimuat ulang ke versi terbaru.');
  }

  /// Tutup / back / gesture saat ada perubahan. "Simpan dan keluar": dialog tertutup, loading tampil
  /// di halaman ("Menyimpan..."), keluar hanya kalau simpan berhasil.
  Future<void> _leave() async {
    if (saving) return;
    switch (await confirmLeave(context, changes: changes)) {
      case LeaveChoice.save:
        if (mounted && await _save() && mounted) Navigator.pop(context);
      case LeaveChoice.discard:
        if (mounted) Navigator.pop(context);
      case LeaveChoice.keep:
        break;
    }
  }

  /// True jika hari [d] sudah punya check-in. Check-in disimpan per urutan aktivitas ("hari-urutan"),
  /// jadi menggeser, memindahkan, atau menghapus aktivitas di hari itu akan memindahkan tanda check-in
  /// ke tempat yang salah. Hari [d] di sini sama dengan hari di trip: hari hanya bisa dihapus kalau
  /// hari itu dan sesudahnya belum punya check-in (lihat [_hasDataFrom]).
  bool _hasCheckins(int d) => t.checkins.keys.any((k) => k.split('-').first == '$d');

  /// Tampilkan alasan penolakan dan kembalikan true kalau hari [d] sudah punya check-in.
  bool _blockedByCheckins(int d, String action) {
    if (!_hasCheckins(d)) return false;
    showNgDialog(
      context,
      icon: 'lock',
      title: '$action belum bisa dilakukan',
      body: 'Hari ${d + 1} sudah punya check-in, jadi urutan aktivitasnya tidak bisa diubah. '
          'Menggeser, memindahkan, atau menghapus aktivitas akan membuat tanda check-in pindah ke tempat yang salah. '
          'Jam dan isi aktivitas tetap bisa diubah lewat Edit.',
      actions: const [DialogAction('Mengerti', kind: BtnKind.primary)],
    );
    return true;
  }

  Future<void> _edit(int i) async {
    final r = await push<StopEditResult>(context, EditStopPage(
        stop: plan[day][i].copy(),
        dayLabel: _dayLabel(day),
        city: t.city,
        dayStops: [for (var k = 0; k < plan[day].length; k++) if (k != i) plan[day][k]],
      ), fullscreen: true);
    if (r == null || !mounted) return;
    if (r.deleted && _blockedByCheckins(day, 'Hapus aktivitas')) return;
    _changed(() => r.deleted ? plan[day].removeAt(i) : plan[day][i] = r.stop!);
  }

  Future<void> _add() async {
    final last = plan[day].isEmpty ? null : plan[day].map((s) => s.endMin).reduce((a, b) => a > b ? a : b);
    final r = await push<StopEditResult>(
      context,
      EditStopPage(dayLabel: _dayLabel(day), defaultStart: last == null ? '09.00' : fromMinutes(last + 15), city: t.city, dayStops: plan[day]),
      fullscreen: true,
    );
    if (r?.stop != null) _changed(() => plan[day].add(r!.stop!));
  }

  /// Drag and drop: jam aktivitas ikut urutan baru (lihat [reorderWithTimes]).
  void _reorder(int from, int to) {
    if (from == to) return;
    if (_blockedByCheckins(day, 'Ubah urutan')) return;
    final r = reorderWithTimes(plan[day], from, to);
    if (r == null) {
      showNgSnack(context, 'Jadwal tidak muat, akan melewati pukul 23.59.', kind: SnackKind.error);
      return;
    }
    _changed(() => plan[day] = r.day);
    final s = r.stop;
    final more = switch (r.moved.length) {
      0 => '',
      1 => ' ${r.moved.first}.',
      final n => ' $n aktivitas lain ikut mundur.',
    };
    showNgSnack(context, '${s.name} sekarang ${s.start}–${s.end}.$more');
  }

  Future<void> _delete(int i) async {
    if (_blockedByCheckins(day, 'Hapus aktivitas')) return;
    final st = plan[day][i];
    final r = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus ${st.name}?',
      body: 'Aktivitas ini dihapus dari Hari ${day + 1}. Jam aktivitas setelahnya tidak ikut bergeser.',
      actions: const [
        DialogAction('Hapus aktivitas', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r == true) _changed(() => plan[day].removeAt(i));
  }

  Future<void> _move(int i) async {
    // Hari tujuan tidak dicek: aktivitas masuk di urutan terakhir, urutan yang sudah ada tidak bergeser.
    if (_blockedByCheckins(day, 'Pindahkan aktivitas')) return;
    final st = plan[day][i];
    final target = await showNgSheet<int>(
      context,
      title: 'Pindahkan aktivitas',
      scroll: true,
      builder: (ctx) {
        int? pick = plan.length > 1 ? (day == plan.length - 1 ? day - 1 : day + 1) : null;
        return StatefulBuilder(
          builder: (ctx, set) {
            final dest = pick;
            final lastEnd = dest == null || plan[dest].isEmpty ? null : plan[dest].map((s) => s.endMin).reduce((a, b) => a > b ? a : b);
            return Gap(
              16,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.ground, borderRadius: BorderRadius.circular(AppRadius.card)),
                  child: Row(
                    children: [
                      Marker(i + 1),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(st.name, style: AppText.bodyStrong),
                            const SizedBox(height: 2),
                            Text('${st.cat.label}, Hari ${day + 1} pukul ${st.start}–${st.end}', style: AppText.small.muted),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  children: [
                    for (var d = 0; d < plan.length; d++) ...[
                      if (d > 0) const NgDivider(color: AppColors.line),
                      RadioRow(
                        title: _dayLabel(d),
                        sub: d == day
                            ? 'Posisi sekarang'
                            : plan[d].isEmpty
                            ? 'Belum ada aktivitas'
                            : '${plan[d].length} aktivitas, selesai ${fromMinutes(plan[d].map((s) => s.endMin).reduce((a, b) => a > b ? a : b))}',
                        selected: d == pick,
                        enabled: d != day,
                        height: 56,
                        onTap: () => set(() => pick = d),
                      ),
                    ],
                  ],
                ),
                if (dest != null)
                  Text(
                    'Masuk di urutan terakhir Hari ${dest + 1}, mulai ${lastEnd == null ? st.start : fromMinutes(lastEnd + 15)}. Jam bisa disesuaikan kembali.',
                    style: AppText.small.muted,
                  ),
                NgButton(
                  dest == null ? 'Tambah hari dulu' : 'Pindahkan ke Hari ${dest + 1}',
                  expand: true,
                  onPressed: dest == null ? null : () => Navigator.pop(ctx, dest),
                ),
              ],
            );
          },
        );
      },
    );
    if (target == null || !mounted) return;
    final lastEnd = plan[target].isEmpty ? null : plan[target].map((s) => s.endMin).reduce((a, b) => a > b ? a : b);
    final ns = lastEnd == null ? st.start : fromMinutes(lastEnd + 15);
    final from = t.dayDate(day), to = t.dayDate(target);
    final ok = await showNgDialog(
      context,
      icon: 'drive_file_move',
      title: 'Pindahkan ke Hari ${target + 1}?',
      body: from != null && to != null
          ? '${st.name} pindah dari ${weekdaysLong[from.weekday - 1]}, ${from.day} ${monthsShort[from.month - 1]} ke ${weekdaysLong[to.weekday - 1]}, ${to.day} ${monthsShort[to.month - 1]} pukul $ns.'
          : '${st.name} pindah dari Hari ${day + 1} ke Hari ${target + 1} pukul $ns.',
      actions: const [
        DialogAction('Pindahkan sekarang', kind: BtnKind.primary, value: true),
        DialogAction('Batal'),
      ],
    );
    if (ok != true) return;
    _changed(() {
      final s = plan[day].removeAt(i);
      appendToDay(plan[target], s);
    });
    if (mounted) showNgSnack(context, '${st.name} dipindah ke Hari ${target + 1}.');
  }

  Future<void> _addDay() async {
    final n = plan.length + 1;
    final newDate = t.start?.add(Duration(days: n - 1));
    final ok = await showNgSheet<bool>(
      context,
      title: 'Tambah hari',
      sub: 'Hari baru ditaruh setelah Hari ${plan.length}.',
      builder: (ctx) => Gap(
        16,
        children: [
          NgField(label: 'Nomor hari', value: 'Hari $n', readOnly: true, fill: AppColors.surfaceSoft),
          if (newDate != null)
            NgField(
              label: 'Tanggal perjalanan',
              icon: 'calendar_month',
              value: dateLong(newDate),
              readOnly: true,
              fill: AppColors.surfaceSoft,
              helper: 'Tanggal selesai trip otomatis berubah menjadi ${newDate.day} ${monthsShort[newDate.month - 1]} ${newDate.year}.',
            ),
          NgButton('Tambah hari', expand: true, onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (ok == true) {
      _changed(() {
        plan.add([]);
        titles.add('Hari $n');
        day = plan.length - 1;
      });
    }
  }

  /// True jika hari [d] atau sesudahnya sudah punya check-in, pengeluaran, foto, atau jurnal.
  /// Data itu disimpan per nomor hari, jadi menghapus hari akan menggeser datanya ke hari yang salah.
  bool _hasDataFrom(int d) =>
      t.checkins.keys.any((k) => (int.tryParse(k.split('-').first) ?? -1) >= d) ||
      t.expenses.any((e) => e.day >= d) ||
      t.photos.any((p) => p.day >= d) ||
      t.journal.keys.any((k) => k >= d);

  /// Menu hari (⋮ di tepi kanan DayStrip).
  void _dayMenu() {
    final d = day;
    showNgSheet<void>(
      context,
      title: _dayLabel(d),
      builder: (ctx) => ListRow(
        icon: 'delete',
        title: 'Hapus Hari ${d + 1}',
        danger: true,
        padH: 0,
        trailing: null,
        onTap: () {
          Navigator.pop(ctx);
          _deleteDay(d);
        },
      ),
    );
  }

  /// Hapus Hari: aktivitas di hari itu ikut terhapus, hari sesudahnya maju satu nomor,
  /// trip selesai satu hari lebih awal. Trip minimal 1 hari. Tersimpan saat "Simpan perubahan".
  Future<void> _deleteDay(int d) async {
    if (plan.length <= 1) return;
    if (_hasDataFrom(d)) {
      await showNgDialog(
        context,
        icon: 'delete',
        title: 'Hari ${d + 1} belum bisa dihapus',
        body: 'Hari ${d + 1} belum bisa dihapus karena hari itu atau sesudahnya sudah punya check-in, pengeluaran, foto, atau jurnal.',
        actions: const [DialogAction('Mengerti', kind: BtnKind.primary)],
      );
      return;
    }
    final date = t.dayDate(d);
    final name = date == null ? 'Hari ${d + 1}' : 'Hari ${d + 1} (${weekdaysLong[date.weekday - 1]}, ${date.day} ${monthsShort[date.month - 1]})';
    final count = plan[d].length;
    final what = count == 0 ? name : '$name beserta $count aktivitas dan fotonya';
    final after = d == plan.length - 1
        ? 'Trip selesai satu hari lebih awal.'
        : 'Hari setelahnya maju satu nomor dan trip selesai satu hari lebih awal.';
    final ok = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus Hari ${d + 1}?',
      body: '$what akan dihapus setelah kamu menyimpan perubahan. $after',
      actions: const [
        DialogAction('Hapus hari', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (ok != true || !mounted) return;
    final defaultTitle = RegExp(r'^Hari \d+$');
    _changed(() {
      plan.removeAt(d);
      titles.removeAt(d);
      // Judul bawaan "Hari N" ikut dinomori ulang; judul buatan pengguna tetap.
      for (var i = 0; i < titles.length; i++) {
        if (defaultTitle.hasMatch(titles[i])) titles[i] = 'Hari ${i + 1}';
      }
      // Tetap di posisi yang sama (jadi hari berikutnya), atau hari terakhir yang baru.
      day = d.clamp(0, plan.length - 1);
    });
    showNgSnack(context, 'Hari ${d + 1} dihapus. Jangan lupa simpan.');
  }

  /// Judul hari (seperti di Create). Tersimpan bersama jadwal lewat "Simpan perubahan".
  /// Kosong = judul bawaan "Hari N".
  Future<void> _editTitle() async {
    final d = day;
    final input = TextEditingController(text: titles[d]);
    final v = await showNgSheet<String>(
      context,
      title: 'Judul Hari ${d + 1}',
      dispose: [input],
      builder: (ctx) => Gap(
        16,
        children: [
          NgField(label: 'Judul hari', controller: input, hint: 'Misal: Istana dan kota tua', onSubmitted: (v) => Navigator.pop(ctx, v.trim())),
          NgButton('Simpan judul', expand: true, onPressed: () => Navigator.pop(ctx, input.text.trim())),
        ],
      ),
    );
    if (v == null || !mounted) return;
    final title = v.isEmpty ? 'Hari ${d + 1}' : v;
    if (title != titles[d]) _changed(() => titles[d] = title);
  }

  void _notes() {
    showNgSheet<void>(
      context,
      title: 'Catatan jadwal',
      sub: 'Hanya peringatan. Perubahan tetap bisa disimpan.',
      scroll: true,
      builder: (ctx) {
        final (issues, tips) = analyze(plan);
        if (issues.isEmpty) {
          return const EmptyState(icon: 'task_alt', title: 'Jadwal aman', text: 'Tidak ada jadwal yang bertabrakan atau terlalu padat.', height: 200);
        }
        return Gap(
          16,
          children: [
            for (final iss in issues)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: iss.conflict ? AppColors.negativePale : AppColors.yellowPale,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIcon(iss.conflict ? 'error' : 'warning', size: 20, color: iss.conflict ? AppColors.negativeInk : AppColors.ink),
                        const SizedBox(width: 8),
                        Expanded(child: Text(iss.title, style: AppText.bodyStrong.c(iss.conflict ? AppColors.negativeInk : AppColors.ink))),
                      ],
                    ),
                    for (final l in iss.lines) ...[
                      const SizedBox(height: 6),
                      Text(l, style: AppText.body.c(iss.conflict ? AppColors.negativeInk : AppColors.ink)),
                    ],
                  ],
                ),
              ),
            if (tips.isNotEmpty) Text('Saran penyesuaian', style: AppText.h2),
            for (final s in tips)
              Row(
                children: [
                  AppIcon(s.icon, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.title, style: AppText.bodyStrong),
                        const SizedBox(height: 2),
                        Text(s.sub, style: AppText.small.muted),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  NgButton(
                    'Terapkan',
                    kind: BtnKind.secondary,
                    size: BtnSize.md,
                    onPressed: () {
                      Navigator.pop(ctx);
                      // Saran "Pindahkan ..." mengeluarkan aktivitas dari harinya: coba dulu di salinan.
                      final trial = copyPlan(plan);
                      s.apply(trial);
                      for (var d = 0; d < plan.length; d++) {
                        final same = d < trial.length &&
                            trial[d].length == plan[d].length &&
                            [for (var k = 0; k < plan[d].length; k++) trial[d][k].name == plan[d][k].name].every((x) => x);
                        if (!same && _blockedByCheckins(d, 'Saran ini')) return;
                      }
                      _changed(() => s.apply(plan));
                      showNgSnack(context, 'Saran diterapkan. Jangan lupa simpan.');
                    },
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final stops = plan[day];
    final conflicts = conflictsIn(stops);
    final bad = conflictIndexes(stops);
    final warns = dayWarnings(stops);
    return PopScope(
      canPop: changes == 0 && !saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: NgAppBar(
          title: 'Customize trip',
          back: 'close',
          onBack: () => Navigator.maybePop(context),
          // Satu tombol simpan saja: "Simpan perubahan" di bawah, yang juga menampilkan status menyimpan.
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: NgCard(
                padding: const EdgeInsets.all(10),
                onTap: () => push(context, EditTripInfoPage(trip: t), fullscreen: true).then((_) => setState(() {})),
                child: Row(
                  children: [
                    Photo(t.cover, width: 56, height: 56, radius: AppRadius.inner),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.title, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 2),
                          Text(
                            t.start == null ? 'Tanggal belum diatur' : dateRange(t.start!, t.start!.add(Duration(days: plan.length - 1))),
                            style: AppText.small.muted,
                          ),
                        ],
                      ),
                    ),
                    IconBtn(
                      'edit',
                      label: 'Edit informasi trip',
                      size: 40,
                      iconSize: 18,
                      onTap: () => push(context, EditTripInfoPage(trip: t), fullscreen: true).then((_) => setState(() {})),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DayStrip(
                    days: [
                      for (var d = 0; d < plan.length; d++)
                        DayItem(
                          'Hari ${d + 1}',
                          date: t.dayDate(d) == null ? null : dateShort(t.dayDate(d)!),
                          sub: '${plan[d].length} tempat',
                          alert: conflictsIn(plan[d]).isNotEmpty,
                        ),
                    ],
                    active: day,
                    onTap: (d) => setState(() => day = d),
                    onAdd: _addDay,
                  ),
                ),
                // Menu hari: "Hapus Hari N". Nonaktif kalau trip tinggal 1 hari.
                Padding(
                  padding: const EdgeInsets.only(right: kMargin - 12),
                  child: IconBtn('more_vert', label: 'Menu hari', onTap: plan.length > 1 ? _dayMenu : null),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 0),
              child: Gap(
                14,
                children: [
                  NgField(label: 'Judul hari', icon: 'event_note', value: titles[day], trailing: 'edit', onTap: _editTitle),
                  if (conflicts.isNotEmpty)
                    NgBanner(
                      kind: BannerKind.error,
                      title: 'Jadwal bertabrakan di Hari ${day + 1}',
                      text:
                          '${stops[conflicts.first.$1].name} (${stops[conflicts.first.$1].start}–${stops[conflicts.first.$1].end}) dan '
                          '${stops[conflicts.first.$2].name} (${stops[conflicts.first.$2].start}–${stops[conflicts.first.$2].end}). Tetap bisa disimpan.',
                      action: 'Lihat saran',
                      onAction: _notes,
                    )
                  else if (isPacked(stops))
                    NgBanner(
                      kind: BannerKind.warning,
                      title: 'Hari ${day + 1} terlalu padat',
                      text: '${durationText(activeMinutes(stops))} aktivitas.',
                      action: 'Lihat saran',
                      onAction: _notes,
                    ),
                  if (stops.isEmpty)
                    Text('Belum ada aktivitas di Hari ${day + 1}.', style: AppText.body.muted)
                  else
                    ReorderableListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      padding: EdgeInsets.zero,
                      proxyDecorator: (child, _, _) => Material(
                        color: AppColors.surface,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.card),
                          side: const BorderSide(color: AppColors.ink),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.card), boxShadow: kFloatShadow),
                          child: Padding(padding: const EdgeInsets.fromLTRB(10, 10, 8, 0), child: child),
                        ),
                      ),
                      onReorderItem: _reorder,
                      children: [
                        for (var i = 0; i < stops.length; i++)
                          KeyedSubtree(
                            key: ObjectKey(stops[i]),
                            child: StopRow(
                              stops[i],
                              n: i + 1,
                              last: i == stops.length - 1,
                              note: false,
                              conflict: bad.contains(i),
                              trailing: ReorderableDragStartListener(
                                index: i,
                                child: Semantics(
                                  label: 'Geser untuk mengurutkan ${stops[i].name}',
                                  child: const MouseRegion(
                                    cursor: SystemMouseCursors.grab,
                                    child: SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: Center(child: AppIcon('drag_indicator', color: AppColors.muted)),
                                    ),
                                  ),
                                ),
                              ),
                              extra: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final w in warns[i] ?? const <String>[]) WarningNote(w),
                                  Wrap(
                                    spacing: 16,
                                    children: [
                                      TextLink('Edit', style: AppText.smallStrong, onTap: () => _edit(i)),
                                      TextLink('Pindahkan', style: AppText.smallStrong, onTap: () => _move(i)),
                                      TextLink('Hapus', style: AppText.smallStrong, color: AppColors.negative, onTap: () => _delete(i)),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  DashedAction('Tambah aktivitas', onTap: _add),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Foto perjalanan', style: AppText.h2),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            AddPhotoTile(
                              size: 72,
                              onTap: () async {
                                final p = await pickPhotoSheet(context, title: 'Tambah foto perjalanan');
                                if (p == null || p.isEmpty || !context.mounted) return;
                                final now = DateTime.now();
                                AppScope.read(
                                  context,
                                ).addPhoto(t, TripPhoto(src: p, day: day, caption: t.title, time: fromMinutes(now.hour * 60 + now.minute)));
                                setState(() {});
                              },
                            ),
                            const SizedBox(width: 10),
                            if (t.photos.isEmpty)
                              Text('Belum ada foto untuk trip ini.', style: AppText.body.muted)
                            else
                              // Terbaru paling kiri (di sebelah tombol tambah), foto pertama paling kanan.
                              for (final p in t.photos.reversed) ...[
                                Photo(p.src, width: 72, height: 72, radius: AppRadius.inner, semantic: p.caption),
                                const SizedBox(width: 8),
                              ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: BottomBar(
          children: [
            Expanded(
              child: NgButton(saving ? 'Menyimpan...' : 'Simpan perubahan', expand: true, loading: saving, onPressed: _save),
            ),
          ],
        ),
      ),
    );
  }
}
