import 'dart:convert';

import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../trips/schedule_logic.dart';
import '../trips/trip_forms.dart';
import 'create_itinerary_page.dart';
import 'publish_page.dart';

/// Langkah 2: Editor Hari & Stop (+ state error: jam bentrok, hari tanpa stop).
class DayEditorPage extends StatefulWidget {
  const DayEditorPage({super.key, required this.d, this.editOf});
  final Itinerary d;

  /// Mode ubah (lihat CreateItineraryPage.editOf): [d] adalah salinan itinerary ini.
  final Itinerary? editOf;

  @override
  State<DayEditorPage> createState() => _DayEditorPageState();
}

class _DayEditorPageState extends State<DayEditorPage> {
  late final d = widget.d;
  int day = 0;
  late final dayTitle = TextEditingController(text: _title(0));

  /// Deretan tab hari: digulir ke ujung setelah tambah hari supaya tab baru terlihat.
  final _dayTabs = ScrollController();

  /// Keadaan saat halaman ini dibuka, untuk "Batalkan perubahan" di dialog kembali.
  late final _plan0 = copyPlan(d.plan);
  late final _titles0 = [...d.dayTitles];
  late final _days0 = d.days;
  late final _key0 = _scheduleKey();

  String _title(int k) => k < d.dayTitles.length ? d.dayTitles[k] : '';

  /// Isi yang diubah di halaman ini: jumlah hari, judul hari, dan stop.
  /// Bagian jadwal diambil dari [contentKey] (elemen terakhirnya), jadi kolom stop yang dibandingkan sama.
  String _scheduleKey() => jsonEncode([
    d.days,
    [for (var k = 0; k < d.plan.length; k++) _title(k).trim()],
    (jsonDecode(contentKey(d)) as List).last,
  ]);

  @override
  void initState() {
    super.initState();
    // Ambil patokan sekarang, sebelum ada perubahan (late final baru dihitung saat pertama dibaca).
    _plan0;
    _titles0;
    _days0;
    _key0;
  }

  /// Kembali (tombol back app bar atau back HP). Tanpa perubahan sejak halaman dibuka: langsung kembali.
  /// Ada perubahan: Simpan (draft disimpan; mode ubah: perubahan tetap di salinan), Batalkan perubahan
  /// (stop, judul hari, dan jumlah hari kembali seperti saat dibuka), atau Lanjut edit.
  Future<bool> _confirmBack() async {
    _saveTitle();
    if (_scheduleKey() == _key0) {
      _touch();
      return true;
    }
    final r = await showNgDialog(
      context,
      title: 'Simpan perubahan stop?',
      body: 'Ada perubahan stop yang belum disimpan.',
      actions: const [
        DialogAction('Simpan', kind: BtnKind.primary, value: LeaveChoice.save),
        DialogAction('Batalkan perubahan', kind: BtnKind.dangerText, value: LeaveChoice.discard),
        DialogAction('Lanjut edit', value: LeaveChoice.keep),
      ],
    );
    if (!mounted) return false;
    switch (r) {
      case LeaveChoice.save:
        // Mode ubah: salinan bukan draft dan tidak boleh masuk Trip Saya. Perubahan tetap di salinan,
        // disimpan ke server dari halaman Ubah itinerary.
        if (widget.editOf == null) {
          AppScope.read(context).saveDraft(d);
          showNgSnack(context, 'Draft tersimpan di Trip Saya.', kind: SnackKind.success);
        }
        _touch();
        return true;
      case LeaveChoice.discard:
        setState(() {
          d
            ..plan = copyPlan(_plan0)
            ..dayTitles = [..._titles0]
            ..days = _days0;
          day = 0;
          dayTitle.text = _title(0);
        });
        _touch();
        return true;
      default:
        return false;
    }
  }

  /// Tambah hari di ujung, lalu gulir deretan tab ke ujung supaya tab baru terlihat.
  void _addDay() {
    _saveTitle();
    setState(() {
      d.plan.add([]);
      d.dayTitles.add('');
      d.days = d.plan.length;
      day = d.plan.length - 1;
      dayTitle.text = '';
    });
    _touch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_dayTabs.hasClients) {
        _dayTabs.animateTo(_dayTabs.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  void _selectDay(int k) {
    _saveTitle();
    setState(() {
      day = k;
      dayTitle.text = _title(k);
    });
    _touch();
  }

  void _saveTitle() {
    while (d.dayTitles.length < d.plan.length) {
      d.dayTitles.add('');
    }
    d.dayTitles[day] = dayTitle.text.trim();
  }

  /// Beri tahu AppState: draft yang sudah ada di Trip Saya ikut tersimpan otomatis (TripStore menyimpan
  /// saat AppState berubah). Draft baru belum ada di app.drafts, jadi belum ditulis ke mana pun.
  void _touch() {
    if (mounted) AppScope.read(context).touch();
  }

  bool _dayHasError(int k) => d.plan[k].isEmpty || conflictsIn(d.plan[k]).isNotEmpty;

  Future<void> _editStop([int? i]) async {
    final r = await push<StopEditResult>(
      context,
      EditStopPage(
        stop: i == null ? null : d.plan[day][i].copy(),
        dayLabel: 'Hari ${day + 1}',
        city: d.city,
        dayStops: [
          for (var k = 0; k < d.plan[day].length; k++)
            if (k != i) d.plan[day][k],
        ],
        defaultStart: d.plan[day].isEmpty ? '08.00' : fromMinutes(d.plan[day].map((s) => s.endMin).reduce((a, b) => a > b ? a : b) + 15),
      ),
      fullscreen: true,
    );
    if (r == null) return;
    setState(() {
      if (i == null) {
        if (r.stop != null) d.plan[day].add(r.stop!);
      } else if (r.deleted) {
        d.plan[day].removeAt(i);
      } else {
        d.plan[day][i] = r.stop!;
      }
    });
    _touch();
  }

  /// Drag and drop: jam stop ikut urutan baru, sama seperti Customize (lihat [reorderWithTimes]).
  void _reorder(int from, int to) {
    if (from == to) return;
    final r = reorderWithTimes(d.plan[day], from, to);
    if (r == null) {
      showNgSnack(context, 'Jadwal tidak muat, akan melewati pukul 23.59.', kind: SnackKind.error);
      return;
    }
    setState(() => d.plan[day] = r.day);
    _touch();
    final s = r.stop;
    final more = switch (r.moved.length) {
      0 => '',
      1 => ' ${r.moved.first}.',
      final n => ' $n stop lain ikut mundur.',
    };
    showNgSnack(context, '${s.name} sekarang ${s.start}–${s.end}.$more');
  }

  /// Pindahkan stop ke urutan terakhir hari lain, mulai 15 menit setelah stop terakhirnya ([appendToDay]).
  Future<void> _move(int i) async {
    final st = d.plan[day][i];
    final target = await showNgSheet<int>(
      context,
      title: 'Pindahkan ${st.name}',
      sub: 'Masuk di urutan terakhir hari tujuan. Jam bisa disesuaikan kembali.',
      scroll: true,
      builder: (ctx) => Column(
        children: [
          for (var k = 0; k < d.plan.length; k++)
            if (k != day)
              RadioRow(
                title: 'Hari ${k + 1}',
                sub: d.plan[k].isEmpty ? 'Belum ada stop' : '${d.plan[k].length} stop',
                selected: false,
                height: 56,
                onTap: () => Navigator.pop(ctx, k),
              ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    final ok = await showNgDialog(
      context,
      icon: 'drive_file_move',
      title: 'Pindahkan ke Hari ${target + 1}?',
      body: '${st.name} pindah dari Hari ${day + 1} ke urutan terakhir Hari ${target + 1}.',
      actions: const [
        DialogAction('Pindahkan sekarang', kind: BtnKind.primary, value: true),
        DialogAction('Batal'),
      ],
    );
    if (ok != true || !mounted) return;
    setState(() => appendToDay(d.plan[target], d.plan[day].removeAt(i)));
    _touch();
    showNgSnack(context, '${st.name} dipindah ke Hari ${target + 1}, ${st.start}–${st.end}.');
  }

  Future<void> _delete(int i) async {
    final st = d.plan[day][i];
    final r = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus ${st.name}?',
      body: 'Stop ini dihapus dari Hari ${day + 1}. Jam stop lain tidak ikut bergeser.',
      actions: const [
        DialogAction('Hapus stop', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r != true || !mounted) return;
    setState(() => d.plan[day].remove(st));
    _touch();
  }

  /// Menu hari (⋮ di ujung deretan hari).
  void _dayMenu() {
    final k = day;
    showNgSheet<void>(
      context,
      title: 'Hari ${k + 1}',
      builder: (ctx) => ListRow(
        icon: 'delete',
        title: 'Hapus Hari ${k + 1}',
        danger: true,
        padH: 0,
        trailing: null,
        onTap: () {
          Navigator.pop(ctx);
          _deleteDay(k);
        },
      ),
    );
  }

  /// Hapus hari beserta stopnya; hari sesudahnya maju satu nomor. Minimal 1 hari.
  /// Draft tidak punya check-in atau pengeluaran, jadi tidak ada yang perlu diblokir.
  Future<void> _deleteDay(int k) async {
    if (d.plan.length <= 1) return;
    final count = d.plan[k].length;
    final ok = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus Hari ${k + 1}?',
      body:
          '${count == 0 ? 'Hari ${k + 1}' : 'Hari ${k + 1} beserta $count stop'} akan dihapus.'
          '${k == d.plan.length - 1 ? '' : ' Hari setelahnya maju satu nomor.'}',
      actions: const [
        DialogAction('Hapus hari', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (ok != true || !mounted) return;
    _saveTitle();
    final defaultTitle = RegExp(r'^Hari \d+$');
    setState(() {
      d.plan.removeAt(k);
      d.dayTitles.removeAt(k);
      // Judul bawaan "Hari N" ikut dinomori ulang; judul buatan pengguna tetap.
      for (var j = 0; j < d.dayTitles.length; j++) {
        if (defaultTitle.hasMatch(d.dayTitles[j])) d.dayTitles[j] = 'Hari ${j + 1}';
      }
      d.days = d.plan.length;
      day = k.clamp(0, d.plan.length - 1);
      dayTitle.text = _title(day);
    });
    _touch();
    showNgSnack(context, 'Hari ${k + 1} dihapus.');
  }

  @override
  void dispose() {
    dayTitle.dispose();
    _dayTabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stops = d.plan[day];
    final conflicts = conflictsIn(stops);
    final warns = dayWarnings(stops);
    final anyError = [for (var k = 0; k < d.plan.length; k++) _dayHasError(k)].any((x) => x);
    final cost = stops.fold<int>(0, (a, s) => a + s.cost);

    // Pesan error pertama di seluruh hari, supaya pengguna tahu harus ke hari mana.
    String? conflictMsg;
    for (var k = 0; k < d.plan.length && conflictMsg == null; k++) {
      final c = conflictsIn(d.plan[k]);
      if (c.isNotEmpty) {
        final a = d.plan[k][c.first.$1];
        conflictMsg = 'Jam ${a.name} di Hari ${k + 1} bentrok dengan stop berikutnya.';
      }
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        // Ditutup dari kode (mis. selesai publish): simpan judul hari seperti biasa, tanpa dialog.
        if (didPop) {
          _saveTitle();
          _touch();
          return;
        }
        if (await _confirmBack() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: NgAppBar(
          title: d.title,
          sub: widget.editOf != null ? 'Ubah itinerary' : 'Editor hari & stop',
          trailingTitle: widget.editOf != null ? null : draftPill,
        ),
        body: ListView(
          padding: const EdgeInsets.only(top: 4, bottom: 24),
          children: [
            if (conflictMsg != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 12),
                child: NgBanner(kind: BannerKind.error, title: conflictMsg, text: 'Periksa kembali jadwal waktu kunjungan atau atur ulang durasi.'),
              ),
            // Tab hari bisa digulir; tombol tambah hari dan menu hari menempel di ujung kanan.
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    controller: _dayTabs,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(left: kMargin, right: 8),
                    child: Row(
                      children: [
                        for (var k = 0; k < d.plan.length; k++) ...[
                          if (k > 0) const SizedBox(width: 8),
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              NgChip('Hari ${k + 1}', selected: k == day, onTap: () => _selectDay(k)),
                              if (_dayHasError(k))
                                Positioned(
                                  right: -2,
                                  top: -2,
                                  child: Semantics(
                                    label: 'Hari ${k + 1} perlu diperbaiki',
                                    child: Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: AppColors.negative,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppColors.ground, width: 2),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // Tambah hari: tanpa batas atas.
                IconBtn(
                  'add',
                  label: 'Tambah hari',
                  size: 36,
                  iconSize: 20,
                  stroke: AppColors.control,
                  bg: AppColors.surface,
                  onTap: _addDay,
                ),
                // Menu hari: "Hapus Hari N". Nonaktif kalau tinggal 1 hari.
                IconBtn('more_vert', label: 'Menu hari', size: 36, iconSize: 20, onTap: d.plan.length > 1 ? _dayMenu : null),
                const SizedBox(width: kMargin - 6),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
              child: Gap(
                12,
                children: [
                  NgField(label: 'Judul hari', icon: 'event_note', controller: dayTitle, hint: 'Misal: Istana dan kota tua', onChanged: (_) => _saveTitle()),
                  if (stops.isEmpty) ...[
                    Text('Hari ${day + 1} belum punya stop.', style: AppText.body.muted),
                    NgCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: AppColors.yellowPale, borderRadius: BorderRadius.circular(AppRadius.card)),
                            child: const AppIcon('location_on', size: 30),
                          ),
                          const SizedBox(height: 12),
                          Text('Belum ada stop', style: AppText.h2),
                          const SizedBox(height: 6),
                          Text('Hari ini belum punya stop. Tambahkan minimal 1 stop.', style: AppText.body.muted, textAlign: TextAlign.center),
                          const SizedBox(height: 14),
                          DashedAction('Tambah stop dari peta', icon: 'add_location_alt', color: AppColors.teal, onTap: () => _editStop()),
                        ],
                      ),
                    ),
                  ] else ...[
                    MetaRow([('pin_drop', '${stops.length} tempat'), ('payments', rp(cost))], color: AppColors.ink),
                    Row(
                      children: [
                        const AppIcon('drag_indicator', size: 16, color: AppColors.muted),
                        const SizedBox(width: 4),
                        Expanded(child: Text('Geser ikon di kiri kartu untuk mengubah urutan', style: AppText.small.muted)),
                      ],
                    ),
                    ReorderableListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      padding: EdgeInsets.zero,
                      proxyDecorator: (child, _, _) => Material(
                        color: Colors.transparent,
                        child: DecoratedBox(
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.card), boxShadow: kFloatShadow),
                          child: child,
                        ),
                      ),
                      onReorderItem: _reorder,
                      children: [
                        for (var i = 0; i < stops.length; i++)
                          Padding(
                            key: ObjectKey(stops[i]),
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _StopCard(
                              stop: stops[i],
                              index: i,
                              conflict: conflictIndexes(stops).contains(i),
                              warnings: warns[i] ?? const [],
                              onEdit: () => _editStop(i),
                              onMove: d.plan.length > 1 ? () => _move(i) : null,
                              onDelete: () => _delete(i),
                            ),
                          ),
                      ],
                    ),
                    if (conflicts.isNotEmpty)
                      Text('Stop bertanda merah jamnya tumpang tindih. Ubah jam lewat ikon pensil.', style: AppText.small.c(AppColors.negative)),
                    DashedAction('Tambah stop dari peta', icon: 'add_location_alt', color: AppColors.teal, onTap: () => _editStop()),
                  ],
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (anyError) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const AppIcon('warning', size: 16, color: AppColors.negative),
                      const SizedBox(width: 6),
                      Text('Selesaikan error sebelum lanjut', style: AppText.small.c(AppColors.negative)),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                NgButton(
                  widget.editOf != null ? 'Lanjut' : 'Lanjut ke publish',
                  trailingIcon: 'arrow_forward',
                  expand: true,
                  onPressed: anyError
                      ? null
                      : () {
                          _saveTitle();
                          _touch();
                          push(context, PublishPage(d: d, editOf: widget.editOf));
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StopCard extends StatelessWidget {
  const _StopCard({required this.stop, required this.index, required this.conflict, this.warnings = const [], required this.onEdit, this.onMove, required this.onDelete});
  final Stop stop;
  final int index;
  final bool conflict;
  final List<String> warnings;
  final VoidCallback onEdit;
  final VoidCallback? onMove;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(color: conflict ? AppColors.negative : AppColors.line, width: conflict ? 2 : 1),
    ),
    child: Row(
      children: [
        ReorderableDragStartListener(
          index: index,
          child: Semantics(
            label: 'Geser untuk mengurutkan ${stop.name}',
            child: const MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox(
                width: 36,
                height: 52,
                child: Center(child: AppIcon('drag_indicator', size: 20, color: AppColors.muted)),
              ),
            ),
          ),
        ),
        stop.photo != null ? Photo(stop.photo, width: 52, height: 52, radius: AppRadius.inner) : IconTile(stop.cat.icon, size: 52, iconSize: 24),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(stop.name, style: AppText.title),
                  Pill(stop.cat.label, kind: PillKind.teal),
                ],
              ),
              const SizedBox(height: 4),
              MetaRow([
                ('schedule', '${stop.start}–${stop.end}'),
                ('payments', stop.cost > 0 ? rp(stop.cost) : 'Gratis'),
              ], color: conflict ? AppColors.negative : AppColors.muted),
              for (final w in warnings) WarningNote(w),
              const SizedBox(height: 4),
              Wrap(
                spacing: 16,
                children: [
                  if (onMove != null) TextLink('Pindahkan', style: AppText.smallStrong, onTap: onMove),
                  TextLink('Hapus', style: AppText.smallStrong, color: AppColors.negative, onTap: onDelete),
                ],
              ),
            ],
          ),
        ),
        IconBtn('edit', label: 'Ubah ${stop.name}', iconSize: 20, onTap: onEdit),
      ],
    ),
  );
}
