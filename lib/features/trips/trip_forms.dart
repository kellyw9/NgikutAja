import 'package:flutter/cupertino.dart' show CupertinoPicker, FixedExtentScrollController;
import 'package:flutter/material.dart';

import '../../data/places.dart';
import '../../widgets/ui.dart';
import '../places/place_page.dart';
import '../create/add_stop_page.dart' show PickLocationPage, PickedPoint, PlacePointCard;

class StopEditResult {
  StopEditResult({this.stop, this.deleted = false});
  final Stop? stop;
  final bool deleted;
}

/// Pilihan di dialog keluar tanpa simpan.
enum LeaveChoice { save, keep, discard }

/// Dialog keluar tanpa simpan, dipakai Customize, form aktivitas, dan Edit informasi trip.
/// [changes] = jumlah perubahan (kalau dihitung). Menutup dialog di luar tombol = lanjut mengedit.
/// [title] dan [body] opsional untuk mengganti teks bawaan. Tiga pilihannya, urutan, dan gayanya selalu
/// sama; labelnya bisa diganti lewat [saveLabel], [keepLabel], [discardLabel] (mis. dialog halaman stop).
Future<LeaveChoice> confirmLeave(
  BuildContext context, {
  int? changes,
  String? title,
  String? body,
  String saveLabel = 'Simpan dan keluar',
  String keepLabel = 'Lanjut mengedit',
  String discardLabel = 'Buang perubahan',
}) async {
  final r = await showNgDialog(
    context,
    title: title ?? 'Buang perubahan?',
    body: body ?? (changes == null ? 'Ada perubahan yang belum disimpan.' : 'Ada $changes perubahan yang belum disimpan.'),
    actions: [
      DialogAction(saveLabel, kind: BtnKind.primary, value: LeaveChoice.save),
      DialogAction(keepLabel, value: LeaveChoice.keep),
      DialogAction(discardLabel, kind: BtnKind.dangerText, value: LeaveChoice.discard),
    ],
  );
  return r is LeaveChoice ? r : LeaveChoice.keep;
}

/// Menit terakhir dalam sehari (23.59). Jadwal tidak boleh melewati jam ini.
const _lastMinute = 24 * 60 - 1;

/// Batas pemilih durasi: 12 jam 55 menit, kelipatan 5 menit.
const _maxPickHours = 12;
const _minuteStep = 5;
const _maxPickMinutes = _maxPickHours * 60 + 55;

Future<String?> pickTime(BuildContext context, String current) async {
  final m = toMinutes(current);
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    helpText: 'Pilih jam',
    cancelText: 'Batal',
    confirmText: 'Pilih',
    builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
  );
  return t == null ? null : fromMinutes(t.hour * 60 + t.minute);
}

/// 5.5 Tambah / Edit aktivitas pada trip.
class EditStopPage extends StatefulWidget {
  const EditStopPage({super.key, this.stop, required this.dayLabel, this.defaultStart = '09.00', this.city = '', this.dayStops = const []});
  final Stop? stop;
  final String dayLabel;

  /// Stop lain di hari yang sama: katalog diurutkan dari yang terdekat dengan tempat-tempat ini.
  final List<Stop> dayStops;

  /// Kota trip, untuk tampilan awal peta dan alamat.
  final String city;
  final String defaultStart;

  @override
  State<EditStopPage> createState() => _EditStopPageState();
}

class _EditStopPageState extends State<EditStopPage> {
  late final s = widget.stop;
  late final name = TextEditingController(text: s?.name ?? '');
  late final cost = TextEditingController(text: s == null || s!.cost == 0 ? '' : thousands(s!.cost));
  late final desc = TextEditingController(text: s?.desc ?? '');
  late final note = TextEditingController(text: s?.note ?? '');
  late Category cat = s?.cat ?? Category.budaya;
  late String start = s?.start ?? widget.defaultStart;
  late int duration = s?.duration ?? 60;
  late String? photo = s?.photo;
  late String? address = s?.address;
  late double? lat = s?.lat, lng = s?.lng;
  late String? placeId = s?.placeId;
  bool tried = false;

  /// Jam selesai yang dipilih pengguna tapi tidak setelah jam mulai.
  /// Ditampilkan apa adanya (dengan error) sampai diperbaiki; durasi tidak diubah.
  String? badEnd;

  /// Isian saat halaman dibuka. Dialog keluar hanya muncul kalau isian berbeda dari ini.
  late final Object _initial;

  Object _snapshot() => (
    name.text.trim(),
    parseRupiah(cost.text),
    desc.text.trim(),
    note.text.trim(),
    cat,
    start,
    duration,
    badEnd,
    photo,
    address,
    lat,
    lng,
  );

  bool get _dirty => _snapshot() != _initial;

  @override
  void initState() {
    super.initState();
    _initial = _snapshot();
  }

  /// Tutup / back / gesture: tanya dulu kalau ada perubahan.
  /// "Simpan dan keluar" memakai [_save]; kalau validasi gagal, tetap di halaman dengan error di field.
  Future<void> _leave() async {
    if (!_dirty) {
      Navigator.pop(context);
      return;
    }
    switch (await confirmLeave(context)) {
      case LeaveChoice.save:
        if (mounted) _save();
      case LeaveChoice.discard:
        if (mounted) Navigator.pop(context);
      case LeaveChoice.keep:
        break;
    }
  }

  // Sinkron: jam mulai + durasi -> jam selesai. Jam selesai yang valid -> durasi.
  int get _endMin => toMinutes(start) + duration;
  String get end => badEnd ?? (_endMin > _lastMinute ? '–' : fromMinutes(_endMin));

  /// Error jam/durasi. Selama tidak null, tombol simpan tertahan.
  String? get _timeError {
    if (badEnd != null) return 'Jam selesai harus setelah jam mulai';
    if (duration <= 0) return 'Durasi harus lebih dari 0 menit';
    if (_endMin > _lastMinute) return 'Jadwal tidak boleh melewati pukul 23.59';
    return null;
  }

  /// Peringatan (tidak menahan simpan): durasi dari jam selesai melewati batas pemilih.
  bool get _longDuration => _timeError == null && duration > _maxPickMinutes;

  /// Ubah jam mulai: durasi tetap, jam selesai ikut bergeser.
  void _setStart(String t) => setState(() {
    start = t;
    badEnd = null;
  });

  /// Ubah jam selesai: durasi dihitung ulang. Jam yang tidak setelah jam mulai ditandai error.
  void _setEnd(String t) => setState(() {
    final d = toMinutes(t) - toMinutes(start);
    if (d > 0) {
      duration = d;
      badEnd = null;
    } else {
      badEnd = t;
    }
  });

  /// Isi form dari katalog. Jam dan catatan pribadi tidak diubah.
  void _fromCatalog(Place p) => setState(() {
    name.text = p.name;
    cat = p.cat;
    cost.text = p.entryPrice == 0 ? '' : thousands(p.entryPrice);
    desc.text = p.desc;
    photo = p.photo ?? photo;
    address = p.address ?? '${p.name}, ${p.city}';
    lat = p.lat;
    lng = p.lng;
    placeId = p.id;
  });

  void _save() {
    setState(() => tried = true);
    if (name.text.trim().isEmpty || _timeError != null) return;
    final out = (s ?? Stop(start: start, end: end, name: '', cat: cat))
      ..name = name.text.trim()
      ..cat = cat
      ..start = start
      ..end = end
      ..cost = parseRupiah(cost.text)
      ..desc = desc.text.trim().isEmpty ? null : desc.text.trim()
      ..note = note.text.trim().isEmpty ? null : note.text.trim()
      ..photo = photo
      ..address = address
      ..lat = lat
      ..lng = lng
      ..placeId = placeById(placeId)?.name == name.text.trim() ? placeId : null;
    Navigator.pop(context, StopEditResult(stop: out));
  }

  Future<void> _pickPoint() async {
    final r = await push<PickedPoint>(
      context,
      PickLocationPage(query: name.text.trim(), city: widget.city, photo: photo, lat: lat, lng: lng),
      fullscreen: true,
    );
    if (r != null) {
      setState(() {
        address = r.address;
        lat = r.lat;
        lng = r.lng;
      });
    }
  }

  /// Ketuk Durasi: langsung pemilih jam (0–12) dan menit (0–55, kelipatan 5).
  /// Ubah durasi: jam selesai dihitung ulang.
  Future<void> _pickDuration() async {
    final d = await showNgSheet<int>(context, title: 'Durasi aktivitas', builder: (ctx) => _DurationSheet(current: duration));
    if (d == null || !mounted) return;
    setState(() {
      duration = d;
      badEnd = null;
    });
  }

  Future<void> _delete() async {
    final r = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus ${s!.name}?',
      body: 'Aktivitas ini dihapus dari ${widget.dayLabel.split(',').first}. Jam aktivitas setelahnya tidak ikut bergeser.',
      actions: const [
        DialogAction('Hapus aktivitas', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r == true && mounted) Navigator.pop(context, StopEditResult(deleted: true));
  }

  @override
  void dispose() {
    for (final c in [name, cost, desc, note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = s != null;
    // canPop false: semua cara keluar (tombol tutup, back Android, gesture) lewat [_leave].
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: _buildPage(context, editing),
    );
  }

  Widget _buildPage(BuildContext context, bool editing) {
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: editing ? 'Edit aktivitas' : 'Tambah aktivitas',
        sub: widget.dayLabel,
        back: 'close',
        actions: [NgButton('Simpan', kind: BtnKind.text, size: BtnSize.md, onPressed: _timeError == null ? _save : null)],
      ),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              CatalogButton(city: widget.city, day: widget.dayStops, onPicked: _fromCatalog),
              NgField(
                label: 'Nama tempat',
                controller: name,
                hint: 'Misal: Istana Maimun',
                error: tried && name.text.trim().isEmpty ? 'Nama tempat wajib diisi' : null,
                onChanged: (_) => setState(() {}),
              ),
              NgField(
                label: 'Kategori',
                icon: cat.icon,
                value: cat.label,
                trailing: 'expand_more',
                onTap: () async {
                  final c = await pickCategory(context, cat);
                  if (c != null) setState(() => cat = c);
                },
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: NgField(
                      label: 'Jam mulai',
                      icon: 'schedule',
                      value: start,
                      onTap: () async {
                        final t = await pickTime(context, start);
                        if (t != null && mounted) _setStart(t);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: NgField(
                      label: 'Durasi',
                      icon: 'timer',
                      value: durationText(duration),
                      trailing: 'expand_more',
                      onTap: _pickDuration,
                    ),
                  ),
                ],
              ),
              // Peringatan saja: tidak menahan tombol simpan.
              if (_longDuration) const NgBanner(kind: BannerKind.warning, text: 'Durasi lebih dari 12 jam. Pastikan jamnya sudah benar.'),
              NgField(
                label: 'Jam selesai',
                icon: 'schedule',
                value: end,
                error: _timeError,
                helper: 'Isi langsung, atau dihitung dari jam mulai + durasi.',
                onTap: () async {
                  final t = await pickTime(context, badEnd ?? (_endMin > _lastMinute ? start : end));
                  if (t != null && mounted) _setEnd(t);
                },
              ),
              NgField(
                label: 'Biaya per orang',
                controller: cost,
                hint: '0 kalau gratis',
                prefixText: 'Rp',
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsFormatter()],
              ),
              NgField(label: 'Deskripsi', controller: desc, area: true, hint: 'Ceritakan tempatnya dalam satu atau dua kalimat.'),
              NgField(label: 'Catatan', controller: note, area: true, hint: 'Tips untuk yang mengikuti jadwal ini.'),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Foto tempat', style: AppText.bodyStrong),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (photo != null) ...[
                        Stack(
                          children: [
                            Photo(photo, width: 80, height: 80, radius: AppRadius.inner, semantic: 'Foto ${name.text}'),
                            Positioned(
                              right: 2,
                              top: 2,
                              child: IconBtn(
                                'close',
                                label: 'Hapus foto',
                                size: 28,
                                iconSize: 16,
                                bg: AppColors.surface,
                                onTap: () => setState(() => photo = null),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 10),
                      ],
                      // Satu foto per tempat (model Stop hanya punya satu `photo`):
                      // kalau sudah ada, kotak ini mengganti foto, bukan menambah.
                      if (photo == null)
                        AddPhotoTile(
                          onTap: () async {
                            final p = await pickPhotoSheet(context, title: 'Foto tempat');
                            if (p != null && p.isNotEmpty) setState(() => photo = p);
                          },
                        )
                      else
                        AddPhotoTile(
                          label: 'Ganti foto',
                          icon: 'photo_camera',
                          onTap: () async {
                            final p = await pickPhotoSheet(context, title: 'Ganti foto tempat', canRemove: true);
                            // '' = "Hapus foto" dipilih di sheet.
                            if (p != null) setState(() => photo = p.isEmpty ? null : p);
                          },
                        ),
                    ],
                  ),
                ],
              ),
              PlacePointCard(address: address, hasPoint: lat != null, onTap: _pickPoint),
              NgButton(editing ? 'Simpan perubahan' : 'Tambah aktivitas', expand: true, onPressed: _timeError == null ? _save : null),
              if (editing) NgButton('Hapus aktivitas', kind: BtnKind.dangerText, icon: 'delete', expand: true, onPressed: _delete),
            ],
          ),
        ],
      ),
    );
  }
}

/// Isi sheet "Durasi aktivitas": roda jam (0–12) dan menit (0–55, kelipatan 5).
/// Durasi sekarang yang tidak bisa dipilih di roda (misalnya 47 menit dari jam selesai)
/// tidak diubah kecuali pengguna menekan "Pilih". Durasi 0 tidak bisa dipilih.
class _DurationSheet extends StatefulWidget {
  const _DurationSheet({required this.current});
  final int current;

  @override
  State<_DurationSheet> createState() => _DurationSheetState();
}

class _DurationSheetState extends State<_DurationSheet> {
  static const _itemExtent = 40.0;

  late final bool _over = widget.current > _maxPickMinutes;
  late final bool _fits = !_over && widget.current % _minuteStep == 0;
  late int h = _over ? _maxPickHours : (widget.current ~/ 60).clamp(0, _maxPickHours);
  late int m = _over ? 55 : (widget.current % 60) ~/ _minuteStep * _minuteStep;

  // Dibuang di dispose, setelah sheet benar-benar tertutup.
  late final _hours = FixedExtentScrollController(initialItem: h);
  late final _minutes = FixedExtentScrollController(initialItem: m ~/ _minuteStep);

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Widget _wheel({required FixedExtentScrollController controller, required int count, required String Function(int) label, required ValueChanged<int> onChanged}) =>
      SizedBox(
        height: _itemExtent * 4,
        child: CupertinoPicker(
          scrollController: controller,
          itemExtent: _itemExtent,
          onSelectedItemChanged: (i) => setState(() => onChanged(i)),
          children: [for (var i = 0; i < count; i++) Center(child: Text(label(i), style: AppText.body))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final total = h * 60 + m;
    final cur = durationText(widget.current);
    return Gap(
      16,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: 'Jam',
                child: _wheel(controller: _hours, count: _maxPickHours + 1, label: (i) => '$i jam', onChanged: (i) => h = i),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Semantics(
                label: 'Menit',
                child: _wheel(controller: _minutes, count: 60 ~/ _minuteStep, label: (i) => '${i * _minuteStep} menit', onChanged: (i) => m = i * _minuteStep),
              ),
            ),
          ],
        ),
        if (!_fits)
          Text(
            _over
                ? 'Durasi sekarang $cur. Pilihan di sini paling lama 12 jam 55 menit, jadi menekan Pilih akan mengubahnya.'
                : 'Durasi sekarang $cur. Menekan Pilih akan mengubahnya ke kelipatan $_minuteStep menit.',
            style: AppText.small.muted,
          ),
        Text(
          total == 0 ? 'Durasi harus lebih dari 0 menit.' : 'Durasi ${durationText(total)}.',
          style: total == 0 ? AppText.small.c(AppColors.negative) : AppText.bodyStrong,
        ),
        NgButton('Pilih', expand: true, onPressed: total == 0 ? null : () => Navigator.pop(context, total)),
      ],
    );
  }
}

/// 5.8 Edit Informasi Trip.
class EditTripInfoPage extends StatefulWidget {
  const EditTripInfoPage({super.key, required this.trip});
  final Trip trip;

  @override
  State<EditTripInfoPage> createState() => _EditTripInfoPageState();
}

class _EditTripInfoPageState extends State<EditTripInfoPage> {
  late final t = widget.trip;
  late final title = TextEditingController(text: t.title);
  late final region = TextEditingController(text: t.region);
  late final desc = TextEditingController(text: t.desc);
  late DateTime? start = t.start;
  late String? cover = t.cover;
  bool tried = false;

  /// Isian saat halaman dibuka. Dialog keluar hanya muncul kalau isian berbeda dari ini.
  late final Object _initial;

  Object _snapshot() => (title.text.trim(), region.text.trim(), desc.text.trim(), start, cover);

  bool get _dirty => _snapshot() != _initial;

  @override
  void initState() {
    super.initState();
    _initial = _snapshot();
  }

  /// Tutup / back / gesture: tanya dulu kalau ada perubahan.
  /// "Simpan dan keluar" memakai [_save]; kalau judul kosong, tetap di halaman dengan error di field.
  Future<void> _leave() async {
    if (!_dirty) {
      Navigator.pop(context);
      return;
    }
    switch (await confirmLeave(context)) {
      case LeaveChoice.save:
        if (mounted) _save();
      case LeaveChoice.discard:
        if (mounted) Navigator.pop(context);
      case LeaveChoice.keep:
        break;
    }
  }

  void _save() {
    setState(() => tried = true);
    if (title.text.trim().isEmpty) return;
    AppScope.read(context).updateTrip(t, () {
      t
        ..title = title.text.trim()
        ..region = region.text.trim()
        ..city = region.text.split(',').first.trim()
        ..desc = desc.text.trim()
        ..start = start
        ..cover = cover;
    });
    Navigator.pop(context);
    showNgSnack(context, 'Informasi trip tersimpan.', kind: SnackKind.success);
  }

  @override
  void dispose() {
    title.dispose();
    region.dispose();
    desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // canPop false: semua cara keluar (tombol tutup, back Android, gesture) lewat [_leave].
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: 'Edit informasi trip',
        back: 'close',
        actions: [NgButton('Simpan', kind: BtnKind.text, size: BtnSize.md, onPressed: _save)],
      ),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              SizedBox(
                height: 180,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Photo(cover, radius: AppRadius.card, semantic: 'Foto sampul trip'),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: NgButton(
                        'Ganti foto sampul',
                        kind: BtnKind.secondary,
                        size: BtnSize.md,
                        icon: 'photo_camera',
                        onPressed: () async {
                          final p = await pickPhotoSheet(context, title: 'Foto sampul', canRemove: cover != null);
                          if (p != null) setState(() => cover = p.isEmpty ? null : p);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              NgField(
                label: 'Judul',
                controller: title,
                error: tried && title.text.trim().isEmpty ? 'Judul wajib diisi' : null,
                onChanged: (_) => setState(() {}),
              ),
              NgField(label: 'Destinasi', icon: 'location_on', controller: region),
              NgField(
                label: 'Tanggal keberangkatan',
                icon: 'calendar_month',
                value: start == null ? '' : dateLong(start!),
                hint: 'Pilih tanggal',
                trailing: 'expand_more',
                helper: start == null ? null : 'Trip selesai ${dateLong(start!.add(Duration(days: t.days - 1)))}.',
                onTap: () async {
                  final d = await pickDate(context, initial: start ?? app.today, days: t.days);
                  if (d != null) setState(() => start = d);
                },
              ),
              NgField(label: 'Deskripsi', controller: desc, area: true, hint: 'Catatan untuk anggota trip.'),
              NgButton('Simpan perubahan', expand: true, onPressed: _save),
            ],
          ),
        ],
      ),
    );
  }
}
