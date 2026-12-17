import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../shell/home_shell.dart';
import '../trips/trip_delete.dart' show confirmDeleteDraft;
import '../trips/trip_forms.dart' show LeaveChoice, confirmLeave;
import 'day_editor_page.dart';
import 'post_music_picker.dart';
import 'publish_page.dart' show kSizeCheckLabel, publishChecks;

const tagOptions = ['Alam', 'Kuliner', 'Budaya', 'Sejarah', 'Hemat', 'Keluarga', 'Petualangan'];

/// Penanda "Draft" di app bar alur Create.
const draftPill = Pill('Draft', kind: PillKind.warning);

/// Simpan draft lalu tutup alur Create dan buka Trip Saya > Draft.
void saveDraftAndClose(BuildContext context, Itinerary d) {
  AppScope.read(context).saveDraft(d);
  goTab(context, tabTrips, trips: TripStatus.draft);
  showNgSnack(context, 'Draft tersimpan di Trip Saya.', kind: SnackKind.success);
}

/// Langkah 1: Buat Itinerary (+ state validasi error).
class CreateItineraryPage extends StatefulWidget {
  const CreateItineraryPage({super.key, this.draft, this.editOf});
  final Itinerary? draft;

  /// Mode ubah: itinerary terbit yang diubah. [draft] berisi salinannya (Itinerary.copyForEdit).
  final Itinerary? editOf;

  @override
  State<CreateItineraryPage> createState() => _CreateItineraryPageState();
}

class _CreateItineraryPageState extends State<CreateItineraryPage> {
  late final Itinerary d = widget.draft ?? AppScope.read(context).newDraft();
  late final title = TextEditingController(text: d.title);
  late final desc = TextEditingController(text: d.desc);
  late final city = TextEditingController(text: d.region);
  bool tried = false;
  bool touched = false;

  /// Mode ubah: sedang menyimpan lewat "Simpan dan keluar". Selama itu back diabaikan.
  bool saving = false;

  /// Draft yang sudah ada (dibuka dari Trip Saya, bukan mode ubah): isinya saat halaman dibuka, untuk
  /// mengetahui ada perubahan dan untuk "Buang perubahan".
  late final Itinerary? _draft0 = widget.draft != null && widget.editOf == null ? widget.draft!.copyForEdit() : null;

  @override
  void initState() {
    super.initState();
    _draft0; // ambil sekarang, sebelum ada perubahan
  }

  bool get titleOk => title.text.trim().isNotEmpty;

  void _apply() {
    d
      ..title = title.text.trim()
      ..desc = desc.text.trim()
      ..region = city.text.trim()
      ..city = city.text.split(',').first.trim();
  }

  void _setDays(int n) {
    setState(() {
      touched = true;
      d.days = n;
      while (d.plan.length < n) {
        d.plan.add([]);
      }
      while (d.dayTitles.length < n) {
        d.dayTitles.add('');
      }
      if (d.plan.length > n) d.plan.removeRange(n, d.plan.length);
      if (d.dayTitles.length > n) d.dayTitles.removeRange(n, d.dayTitles.length);
    });
  }

  /// Mengurangi durasi memotong hari terakhir beserta stopnya: minta konfirmasi kalau ada stop yang ikut terhapus.
  Future<bool> _confirmCut(int n) async {
    if (!mounted) return false;
    final cut = d.plan.length > n ? d.plan.sublist(n) : const <List<Stop>>[];
    final count = cut.fold<int>(0, (a, day) => a + day.length);
    if (count == 0) return true;
    final days = cut.length == 1 ? 'Hari ${n + 1}' : 'Hari ${n + 1}–${d.plan.length}';
    final ok = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Kurangi jadi $n hari?',
      body: '$days beserta $count stop akan dihapus.',
      actions: const [
        DialogAction('Hapus hari', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    return ok == true && mounted;
  }

  void _next() {
    setState(() => tried = true);
    if (!titleOk) return;
    _apply();
    // Draft yang sudah ada: perubahan stop ditanyakan sekali saat keluar dari alur, bukan di editor hari.
    push(context, DayEditorPage(d: d, editOf: widget.editOf, askOnBack: _draft0 == null));
  }

  Future<void> _addTag() async {
    final input = TextEditingController();
    final r = await showNgSheet<String>(
      context,
      title: 'Tambah tag',
      sub: 'Maksimal 5 tag per itinerary.',
      dispose: [input],
      builder: (ctx) => Gap(
        16,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final t in tagOptions.where((t) => !d.tags.contains(t))) NgChip(t, onTap: () => Navigator.pop(ctx, t))],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: NgField(label: 'Tag lain', controller: input, hint: 'Misal: Pantai', onSubmitted: (v) => Navigator.pop(ctx, v.trim())),
              ),
              const SizedBox(width: 8),
              IconBtn(
                'check',
                label: 'Tambahkan tag',
                bg: AppColors.ink,
                color: AppColors.white,
                size: 48,
                onTap: () => Navigator.pop(ctx, input.text.trim()),
              ),
            ],
          ),
        ],
      ),
    );
    if (r != null && r.isNotEmpty && !d.tags.contains(r)) setState(() => d.tags = [...d.tags, r]);
  }

  /// Mode ubah: keluar dari salinan itinerary terbit. Perubahan dihitung dari isi salinan dibanding aslinya.
  /// Tiga pilihan sama dengan Customize. "Simpan dan keluar" menyimpan ke server, bukan ke draft:
  /// salinan ini bukan draft dan tidak boleh masuk Trip Saya.
  Future<bool> _confirmDiscardEdit(Itinerary original) async {
    _apply();
    final app = AppScope.read(context);
    if (contentKey(d) != contentKey(original)) {
      final choice = await confirmLeave(context, body: 'Perubahan pada itinerary ini belum disimpan.');
      switch (choice) {
        case LeaveChoice.keep:
          return false;
        case LeaveChoice.save:
          if (mounted) await _saveEditAndClose(original);
          return false;
        case LeaveChoice.discard:
          break;
      }
    }
    if (identical(app.editing, d)) app.editing = null;
    return true;
  }

  /// "Simpan dan keluar" di mode ubah: syarat sama dengan tombol "Simpan perubahan" di Publish
  /// ([publishChecks]). Syarat belum terpenuhi: snack alasan pertama, tetap di halaman.
  /// Gagal atau offline: snack "Coba lagi", perubahan tetap ada di salinan.
  Future<void> _saveEditAndClose(Itinerary original) async {
    final failed = publishChecks(d, app: AppScope.read(context), editOf: original).where((c) => !c.$2).firstOrNull;
    if (failed != null) {
      showNgSnack(
        context,
        failed.$1 == kSizeCheckLabel
            ? 'Perubahan belum tersimpan. ${DocumentTooLargeException.message}'
            : 'Belum bisa disimpan. Syarat belum terpenuhi: ${failed.$1}.',
        kind: SnackKind.error,
      );
      return;
    }
    setState(() => saving = true);
    try {
      await AppScope.read(context).saveItineraryEdit(original, d);
    } catch (e) {
      debugPrint('Gagal menyimpan perubahan itinerary: $e');
      if (!mounted) return;
      setState(() => saving = false);
      showNgSnack(
        context,
        e is OfflineException
            ? 'Tidak ada koneksi. Perubahan belum disimpan dan masih ada di layar.'
            : e is DocumentTooLargeException
                ? 'Perubahan belum tersimpan. ${DocumentTooLargeException.message}'
                : 'Gagal menyimpan. Perubahanmu masih ada di layar.',
        kind: SnackKind.error,
        action: e is DocumentTooLargeException ? null : 'Coba lagi',
        onAction: e is DocumentTooLargeException ? null : () => _saveEditAndClose(original),
      );
      return;
    }
    if (!mounted) return;
    showNgSnack(context, 'Perubahan itinerary tersimpan.', kind: SnackKind.success);
    Navigator.of(context).popUntil((r) => r.settings.name == 'itinerary' || r.isFirst);
  }

  /// Isi [x] seperti setelah [_apply] (judul dan deskripsi dirapikan, kota dari wilayah), supaya draft
  /// yang belum diubah tidak dianggap berubah hanya karena cara isian langkah 1 disalin.
  static Itinerary _asApplied(Itinerary x) => x.copyForEdit()
    ..title = x.title.trim()
    ..desc = x.desc.trim()
    ..region = x.region.trim()
    ..city = x.region.split(',').first.trim();

  /// Keluar dari draft yang sudah ada. Draft disimpan otomatis selama diedit (setiap perubahan AppState
  /// ikut ditulis TripStore), jadi "Buang perubahan" mengembalikan isinya ke [before] lalu menyimpannya lagi.
  Future<bool> _confirmLeaveDraft(Itinerary before) async {
    _apply();
    final app = AppScope.read(context);
    if (contentKey(d) == contentKey(_asApplied(before))) {
      app.touch();
      return true;
    }
    switch (await confirmLeave(
      context,
      title: 'Simpan perubahan draft?',
      body: 'Draft ini sudah diubah sejak dibuka. Buang perubahan mengembalikan draft seperti semula.',
      saveLabel: 'Simpan perubahan',
    )) {
      case LeaveChoice.save:
        app.touch();
        if (mounted) showNgSnack(context, 'Perubahan draft tersimpan.', kind: SnackKind.success);
        return true;
      case LeaveChoice.discard:
        d.applyEditFrom(before);
        app.touch();
        return true;
      case LeaveChoice.keep:
        return false;
    }
  }

  /// Draft sudah dihapus lewat [_deleteDraft]: halaman ditutup tanpa dialog simpan.
  bool _deleted = false;

  /// "Hapus draft" di app bar (draft yang sudah ada di Trip Saya), dengan konfirmasi.
  Future<void> _deleteDraft() async {
    if (!await confirmDeleteDraft(context, d) || !mounted) return;
    _deleted = true;
    Navigator.pop(context);
  }

  Future<bool> _confirmClose() async {
    if (_deleted) return true;
    if (widget.editOf case final original?) return _confirmDiscardEdit(original);
    if (_draft0 case final before?) return _confirmLeaveDraft(before);
    // Sampul, video, atau musik yang sudah dipilih juga dihitung, supaya tidak hilang diam-diam.
    // Jadwal dari day editor (stop di hari mana pun, atau lebih dari 1 hari) juga dihitung.
    final dirty = touched || title.text.trim() != d.title || desc.text.trim() != d.desc || d.cover != null || d.hasVideo || d.music != null
        || d.plan.length > 1 || d.plan.any((day) => day.isNotEmpty);
    final app = AppScope.read(context);
    // Draft baru yang sudah masuk Trip Saya (mis. "Simpan" di dialog halaman stop): draft yang sudah ada.
    // Dialognya tetap sama; "Simpan dan keluar" tidak membuat salinan, "Buang perubahan" menghapusnya dari Trip Saya.
    final saved = widget.draft == null && app.drafts.contains(d);
    if (!dirty && saved) {
      _apply();
      app.touch();
      return true;
    }
    if (!dirty) return true;
    // Draft baru: tiga pilihan sama dengan Customize; "Simpan dan keluar" = simpan sebagai draft.
    switch (await confirmLeave(
      context,
      title: 'Simpan sebagai draft?',
      body: 'Itinerary ini belum disimpan. Draft bisa dilanjutkan dari Trip Saya.',
    )) {
      case LeaveChoice.save:
        if (mounted) {
          _apply();
          saveDraftAndClose(context, d);
        }
        return false;
      case LeaveChoice.discard:
        if (saved) app.deleteDraft(d);
        return true;
      case LeaveChoice.keep:
        return false;
    }
  }

  @override
  void dispose() {
    title.dispose();
    desc.dispose();
    city.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showErr = tried && !titleOk;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || saving) return;
        if (await _confirmClose() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: NgAppBar(
          title: widget.editOf != null ? 'Ubah itinerary' : 'Buat itinerary',
          onBack: () => Navigator.maybePop(context),
          trailingTitle: widget.editOf != null ? null : draftPill,
          actions: [
            if (widget.editOf == null && AppScope.of(context).drafts.contains(d))
              IconBtn('delete', label: 'Hapus draft', onTap: _deleteDraft),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24),
          children: [
            Gap(
              16,
              children: [
                if (showErr)
                  const NgBanner(
                    kind: BannerKind.error,
                    title: 'Lengkapi data yang wajib diisi.',
                    text: 'Pastikan judul itinerary sudah terisi sebelum melanjutkan.',
                  ),
                _cover(),
                _music(),
                NgField(
                  label: 'Judul itinerary',
                  icon: 'notes',
                  controller: title,
                  hint: 'Misal: Kuliner Jogja 3 Hari',
                  error: showErr ? 'Judul wajib diisi' : null,
                  onChanged: (_) => setState(() => touched = true),
                ),
                NgField(
                  label: 'Deskripsi',
                  controller: desc,
                  area: true,
                  hint: 'Ceritakan rute ini dalam dua atau tiga kalimat.',
                  onChanged: (_) => touched = true,
                ),
                NgField(
                  label: 'Kota / destinasi',
                  icon: 'location_on',
                  controller: city,
                  hint: 'Misal: Medan, Sumatera Utara',
                  onChanged: (_) => touched = true,
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NgField(
                      label: 'Durasi',
                      icon: 'schedule',
                      value: '${d.days} hari',
                      trailing: 'expand_more',
                      onTap: () async {
                        // Tanpa batas atas; minimal 1 hari.
                        var pick = d.days;
                        final n = await showNgSheet<int>(
                          context,
                          title: 'Durasi itinerary',
                          builder: (ctx) => StatefulBuilder(
                            builder: (ctx, set) => Gap(
                              16,
                              children: [
                                Center(child: NgStepper(value: pick, unit: ' hari', max: null, onChanged: (v) => set(() => pick = v))),
                                NgButton('Pakai $pick hari', expand: true, onPressed: () => Navigator.pop(ctx, pick)),
                              ],
                            ),
                          ),
                        );
                        if (n != null && await _confirmCut(n)) _setDays(n);
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const AppIcon('info', size: 16, color: AppColors.muted),
                        const SizedBox(width: 6),
                        Expanded(child: Text('Budget dihitung otomatis dari biaya tiap stop', style: AppText.small.muted)),
                      ],
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('Tag kategori', style: AppText.bodyStrong)),
                        Text('Maksimal 5 tag', style: AppText.small.muted),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final t in d.tags) NgChip(t, selected: true, close: true, onTap: () => setState(() => d.tags = [...d.tags]..remove(t))),
                        if (d.tags.length < 5) NgChip('Tag', icon: 'add', onTap: _addTag),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
            child: Gap(
              12,
              children: [
                // Panah menandai langkah berikutnya dalam alur bertahap (form, hari & stop, publish).
                NgButton('Lanjut ke hari & stop', trailingIcon: 'arrow_forward', expand: true, onPressed: _next),
                if (widget.editOf == null)
                NgButton(
                  'Simpan draft',
                  kind: BtnKind.secondary,
                  expand: true,
                  onPressed: () {
                    _apply();
                    saveDraftAndClose(context, d);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Pilih foto atau video sampul. Foto dipakai di grid dan feed; video diputar saat postingan dibuka.
  Future<void> _pickMedia() async {
    final hasPhoto = d.cover != null && d.cover!.isNotEmpty;
    Widget row(String icon, String title, String value, {String? sub, bool danger = false}) => Builder(
      builder: (ctx) => ListRow(icon: icon, title: title, sub: sub, danger: danger, trailing: null, padH: 0, onTap: () => Navigator.pop(ctx, value)),
    );
    const line = NgDivider(inset: 36, color: AppColors.line);
    final choice = await showNgSheet<String>(
      context,
      title: 'Foto atau video sampul',
      builder: (ctx) => Column(
        children: [
          row('photo_camera', 'Ambil foto', 'photo-camera'),
          line,
          row('photo_library', 'Pilih foto dari galeri', 'photo-gallery'),
          line,
          row('videocam', 'Rekam video', 'video-camera', sub: 'Paling lama $maxVideoSeconds detik'),
          line,
          row('video_library', 'Pilih video dari galeri', 'video-gallery', sub: 'Paling lama $maxVideoSeconds detik, maksimal ${maxVideoBytes ~/ (1024 * 1024)} MB'),
          if (d.hasVideo) ...[line, row('delete', 'Hapus video', 'video-remove', danger: true)],
          if (hasPhoto) ...[line, row('delete', 'Hapus foto', 'photo-remove', danger: true)],
        ],
      ),
    );
    if (choice == null || !mounted) return;
    try {
      switch (choice) {
        case 'photo-camera' || 'photo-gallery':
          final k = await pickPhoto(choice == 'photo-camera' ? PhotoSource.camera : PhotoSource.gallery);
          if (k != null && mounted) setState(() => d.cover = k);
        case 'video-camera' || 'video-gallery':
          final k = await pickVideo(choice == 'video-camera' ? PhotoSource.camera : PhotoSource.gallery);
          if (k != null && mounted) {
            setState(() {
              // Sampul lama yang diambil dari video sebelumnya ikut diganti.
              if (d.video != null && d.cover == videoThumbUrl(d.video!)) d.cover = null;
              d.video = k;
            });
          }
        case 'video-remove':
          setState(() {
            if (d.video != null && d.cover == videoThumbUrl(d.video!)) d.cover = null;
            d.video = null;
          });
        case 'photo-remove':
          setState(() => d.cover = null);
      }
    } on VideoTooLarge catch (e) {
      if (mounted) {
        showNgSnack(
          context,
          'Video ${(e.bytes / (1024 * 1024)).ceil()} MB, maksimal ${maxVideoBytes ~/ (1024 * 1024)} MB. Pilih video yang lebih pendek.',
          kind: SnackKind.error,
        );
      }
    } catch (_) {
      if (mounted) showNgSnack(context, choice.endsWith('camera') ? 'Kamera tidak bisa dibuka di perangkat ini.' : 'Galeri tidak bisa dibuka.', kind: SnackKind.error);
    }
  }

  /// Video dari galeri bisa lebih dari batas (rekaman kamera sudah dibatasi saat merekam).
  void _checkLength(Duration length) {
    if (length.inMilliseconds <= (maxVideoSeconds + 1) * 1000 || !mounted) return;
    setState(() => d.video = null);
    showNgSnack(context, 'Video ${length.inSeconds} detik, paling lama $maxVideoSeconds detik. Potong dulu atau pilih video lain.', kind: SnackKind.error);
  }

  Future<void> _pickMusic() async {
    final m = await pickPostMusic(context);
    if (m != null && mounted) setState(() => d.music = m);
  }

  /// Musik latar postingan (opsional): lagu Jamendo, diputar saat postingan dibuka.
  Widget _music() {
    final m = d.music;
    if (m == null) {
      return Tap(
        onTap: _pickMusic,
        radius: AppRadius.card,
        label: 'Tambah musik postingan',
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.card), border: Border.all(color: AppColors.line)),
          child: Row(
            children: [
              const AppIcon('music_note', size: 22, color: AppColors.primaryStrong),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tambah musik', style: AppText.bodyStrong),
                    Text('Opsional. Lagu berlisensi bebas, diputar saat postingan dibuka.', style: AppText.small.muted),
                  ],
                ),
              ),
              const AppIcon('chevron_right', size: 20, color: AppColors.muted),
            ],
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.card), border: Border.all(color: AppColors.line)),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox.square(
              dimension: 44,
              child: m.image.isEmpty
                  ? const ColoredBox(color: AppColors.sunk, child: Center(child: AppIcon('music_note', color: AppColors.muted)))
                  : Image.network(m.image, fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.sunk)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.title, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('${m.artist}, ${mmss(m.start)} sampai ${mmss(m.end)}', style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          IconBtn('edit', label: 'Ganti musik', onTap: _pickMusic),
          IconBtn('delete', label: 'Hapus musik', onTap: () => setState(() => d.music = null)),
        ],
      ),
    );
  }

  /// Video: kotak tetap berlatar hitam (video tampil utuh). Foto: bingkai mengikuti bentuk foto.
  Widget _previewFrame(Widget child) => d.hasVideo ? SizedBox(height: 240, child: child) : AspectFrame(src: d.cover, child: child);

  Widget _cover() {
    if (d.hasVideo || d.cover != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Pratinjau memakai bingkai yang sama dengan feed, jadi creator melihat bagian yang tampil.
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: _previewFrame(
              Stack(
                fit: StackFit.expand,
                children: [
                  if (d.hasVideo)
                    ColoredBox(
                      color: Colors.black,
                      child: ItineraryVideo(key: ValueKey(d.video), src: d.video!, poster: d.cover, muted: true, fit: BoxFit.contain, onDuration: _checkLength),
                    )
                  else
                    Photo(d.cover, semantic: 'Foto sampul'),
                  if (d.hasVideo) const Positioned(left: 10, top: 10, child: VideoBadge()),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: NgButton('Ganti', kind: BtnKind.secondary, size: BtnSize.md, icon: 'edit', onPressed: _pickMedia),
                  ),
                ],
              ),
            ),
          ),
          if (d.hasVideo) ...[
            const SizedBox(height: 6),
            Text(
              d.cover != null && d.cover!.isNotEmpty && d.cover != videoThumbUrl(d.video!)
                  ? 'Foto sampul tampil di grid dan feed; videonya diputar saat postingan dibuka.'
                  : 'Video diputar saat postingan dibuka. Tanpa foto sampul, bingkai pertama video jadi sampulnya.',
              style: AppText.small.muted,
            ),
          ],
        ],
      );
    }
    return Tap(
      onTap: _pickMedia,
      radius: AppRadius.card,
      label: 'Tambah foto atau video sampul',
      child: DashedBox(
        radius: AppRadius.card,
        child: SizedBox(
          height: 180,
          width: double.infinity,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const IconTile('add_photo_alternate', size: 48, fill: AppColors.surface, iconSize: 24),
              const SizedBox(height: 10),
              Text('Tambah foto atau video', style: AppText.bodyStrong),
              const SizedBox(height: 2),
              Text('Foto maks. 5 MB, video maks. $maxVideoSeconds detik', style: AppText.small.muted),
            ],
          ),
        ),
      ),
    );
  }
}
