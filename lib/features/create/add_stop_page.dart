import 'package:flutter/material.dart';

import '../../widgets/live_map.dart';
import '../../data/places.dart';
import '../../widgets/ui.dart';
import '../places/place_page.dart';
import '../service/geo_api.dart';
import '../service/location_service.dart';
import '../trips/trip_forms.dart';

export '../trips/trip_forms.dart' show StopEditResult;

/// Langkah 3: Tambah Stop.
class AddStopPage extends StatefulWidget {
  const AddStopPage({super.key, this.stop, required this.city, this.defaultStart = '08.00', this.dayStops = const []});
  final Stop? stop;
  final String city;

  /// Stop lain di hari yang sama: katalog diurutkan dari yang terdekat dengan tempat-tempat ini.
  final List<Stop> dayStops;
  final String defaultStart;

  @override
  State<AddStopPage> createState() => _AddStopPageState();
}

class _AddStopPageState extends State<AddStopPage> {
  late final s = widget.stop;
  late final name = TextEditingController(text: s?.name ?? '');
  late final cost = TextEditingController(text: s == null || s!.cost == 0 ? '' : thousands(s!.cost));
  late final note = TextEditingController(text: s?.note ?? '');
  late Category cat = s?.cat ?? Category.makan;
  late String start = s?.start ?? widget.defaultStart;
  late String end = s?.end ?? fromMinutes(toMinutes(widget.defaultStart) + 60);
  late String? photo = s?.photo;
  late String? address = s?.address;
  late double? lat = s?.lat, lng = s?.lng;
  late String? placeId = s?.placeId;
  late String? desc = s?.desc;
  bool tried = false;

  /// Isi form dari katalog. Jam tidak diubah.
  void _fromCatalog(Place p) => setState(() {
    name.text = p.name;
    cat = p.cat;
    cost.text = p.entryPrice == 0 ? '' : thousands(p.entryPrice);
    photo = p.photo ?? photo;
    address = p.address ?? '${p.name}, ${p.city}';
    lat = p.lat;
    lng = p.lng;
    desc = p.desc;
    placeId = p.id;
  });

  String? get timeErr => toMinutes(end) <= toMinutes(start) ? 'Jam selesai harus setelah jam mulai' : null;

  void _save() {
    setState(() => tried = true);
    if (name.text.trim().isEmpty || timeErr != null) return;
    final out = (s ?? Stop(start: start, end: end, name: '', cat: cat))
      ..name = name.text.trim()
      ..cat = cat
      ..start = start
      ..end = end
      ..cost = parseRupiah(cost.text)
      ..note = note.text.trim().isEmpty ? null : note.text.trim()
      ..photo = photo
      ..address = address
      ..lat = lat
      ..lng = lng
      ..desc = desc
      // Nama diganti setelah memilih dari katalog: tidak lagi dianggap tempat katalog itu.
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

  @override
  void dispose() {
    name.dispose();
    cost.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = s != null;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: editing ? 'Ubah stop' : 'Tambah stop', back: 'close'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24),
        children: [
          Gap(
            16,
            children: [
              CatalogButton(city: widget.city, day: widget.dayStops, onPicked: _fromCatalog),
              NgField(
                label: 'Nama tempat',
                icon: 'storefront',
                controller: name,
                hint: 'Misal: Soto Kesawan',
                error: tried && name.text.trim().isEmpty ? 'Nama tempat wajib diisi' : null,
                onChanged: (_) => setState(() {}),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Kategori', style: AppText.bodyStrong),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final c in Category.values) ...[
                          NgChip(c.label, selected: c == cat, icon: c.icon, onTap: () => setState(() => cat = c)),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                            if (t == null) return;
                            setState(() {
                              final dur = toMinutes(end) - toMinutes(start);
                              start = t;
                              if (dur > 0) end = fromMinutes(toMinutes(t) + dur);
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: NgField(
                          label: 'Jam selesai',
                          icon: 'schedule',
                          value: end,
                          error: timeErr == null ? null : '',
                          onTap: () async {
                            final t = await pickTime(context, end);
                            if (t != null) setState(() => end = t);
                          },
                        ),
                      ),
                    ],
                  ),
                  if (timeErr != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const AppIcon('error', size: 16, color: AppColors.negative),
                        const SizedBox(width: 6),
                        Text(timeErr!, style: AppText.small.c(AppColors.negative)),
                      ],
                    ),
                  ],
                ],
              ),
              NgField(
                label: 'Biaya',
                controller: cost,
                prefixText: 'Rp',
                hint: '0 kalau gratis',
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsFormatter()],
              ),
              NgField(
                label: 'Catatan / local tip',
                icon: 'notes',
                controller: note,
                area: true,
                hint: 'Misal: datang lebih pagi agar dapat tempat duduk.',
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Foto referensi', style: AppText.bodyStrong),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, c) {
                      final w = (c.maxWidth - 12) / 2;
                      return Row(
                        children: [
                          if (photo != null) ...[
                            SizedBox(
                              width: w,
                              height: 94,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Photo(photo, radius: AppRadius.card, semantic: 'Foto referensi'),
                                  Positioned(
                                    left: 8,
                                    bottom: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.tag)),
                                      child: Text('Terpasang', style: AppText.smallStrong),
                                    ),
                                  ),
                                  Positioned(
                                    right: 4,
                                    top: 4,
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
                            ),
                            const SizedBox(width: 12),
                          ],
                          Tap(
                            onTap: () async {
                              final p = await pickPhotoSheet(context, title: 'Foto referensi');
                              if (p != null && p.isNotEmpty) setState(() => photo = p);
                            },
                            radius: AppRadius.card,
                            label: 'Tambah foto',
                            child: DashedBox(
                              radius: AppRadius.card,
                              fill: AppColors.surfaceSoft,
                              child: SizedBox(
                                width: w,
                                height: 94,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const AppIcon('add_a_photo', size: 22),
                                    const SizedBox(height: 6),
                                    Text(photo == null ? 'Tambah foto' : 'Ganti foto', style: AppText.smallStrong),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
              PlacePointCard(address: address, hasPoint: lat != null, onTap: _pickPoint),
              if (editing)
                NgButton(
                  'Hapus stop',
                  kind: BtnKind.dangerText,
                  icon: 'delete',
                  expand: true,
                  onPressed: () async {
                    final r = await showNgDialog(
                      context,
                      icon: 'delete',
                      title: 'Hapus ${s!.name}?',
                      body: 'Stop ini dihapus dari hari ini. Jam stop lain tidak ikut bergeser.',
                      actions: const [
                        DialogAction('Hapus stop', kind: BtnKind.danger, value: true),
                        DialogAction('Batal'),
                      ],
                    );
                    if (r == true && context.mounted) Navigator.pop(context, StopEditResult(deleted: true));
                  },
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
          child: NgButton('Simpan stop', expand: true, onPressed: _save),
        ),
      ),
    );
  }
}

/// Hasil Pilih Titik di Peta.
typedef PickedPoint = ({String address, double lat, double lng});

/// Kartu "Pilih titik di peta" di form tempat (buat itinerary dan ubah trip).
class PlacePointCard extends StatelessWidget {
  const PlacePointCard({super.key, required this.address, required this.hasPoint, required this.onTap});
  final String? address;
  final bool hasPoint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => NgCard(
    padding: const EdgeInsets.all(12),
    onTap: onTap,
    child: Row(
      children: [
        const IconTile('location_on', size: 40, iconSize: 22, fill: AppColors.tealPale),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pilih titik di peta', style: AppText.bodyStrong),
              const SizedBox(height: 2),
              Text(
                hasPoint ? address ?? 'Titik sudah dipilih' : (address == null ? 'Belum dipilih' : '$address (belum ada titik GPS)'),
                style: AppText.small.muted,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (!hasPoint) ...[
                const SizedBox(height: 2),
                Text('Tanpa titik, check-in di tempat ini tidak dicek GPS.', style: AppText.small.muted),
              ],
            ],
          ),
        ),
        const AppIcon('chevron_right', size: 20, color: AppColors.muted),
      ],
    ),
  );
}

/// Pusat kota untuk tampilan awal peta (bukan titik check-in).
const _cityCenters = {
  'Medan': LatLng(3.5952, 98.6722),
  'Samosir': LatLng(2.6274, 98.7922),
  'Yogyakarta': LatLng(-7.7956, 110.3695),
  'Bandung': LatLng(-6.9175, 107.6191),
  'Jakarta': LatLng(-6.2088, 106.8456),
  'Denpasar': LatLng(-8.6705, 115.2126),
};

/// Langkah 4: Pilih Titik di Peta. Ketuk peta, atau pakai lokasi HP saat ini.
/// Titik ini dipakai check-in GPS di Travel Mode. Alamat diisi dari nama tempat dan kota.
class PickLocationPage extends StatefulWidget {
  const PickLocationPage({super.key, required this.query, required this.city, this.photo, this.lat, this.lng});
  final String query;
  final String city;
  final String? photo;
  final double? lat, lng;

  @override
  State<PickLocationPage> createState() => _PickLocationPageState();
}

class _PickLocationPageState extends State<PickLocationPage> {
  late final q = TextEditingController(text: widget.query);
  final map = MapController();
  late LatLng? pin = widget.lat != null && widget.lng != null ? LatLng(widget.lat!, widget.lng!) : null;
  bool locating = false;

  /// Hasil pencarian nama tempat (Nominatim). Null = tidak sedang menampilkan hasil.
  List<PlaceHit>? hits;
  bool searching = false;
  String? searchNote;

  @override
  void initState() {
    super.initState();
    // Dibuka dari nama tempat tanpa titik: cari sekali otomatis, supaya creator tidak menggeser peta dari nol.
    if (pin == null && widget.query.trim().length >= 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final app = AppScope.read(context);
        if (mounted && app.liveApis && app.online) _search();
      });
    }
  }

  Future<void> _search() async {
    final text = q.text.trim();
    if (text.length < 3) {
      setState(() => searchNote = 'Ketik minimal 3 huruf nama tempat.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      searching = true;
      searchNote = null;
      hits = null;
    });
    try {
      final found = await searchPlaces(text, city: widget.city);
      if (!mounted) return;
      setState(() {
        hits = found;
        searchNote = found.isEmpty ? 'Tempat tidak ditemukan. Coba nama lain, atau ketuk peta di posisinya.' : null;
      });
    } catch (e) {
      debugPrint('Cari tempat gagal: $e');
      if (mounted) setState(() => searchNote = 'Pencarian belum bisa dilakukan. Cek internet, atau ketuk peta di posisinya.');
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  void _pick(PlaceHit h) {
    final p = LatLng(h.lat, h.lng);
    setState(() {
      pin = p;
      hits = null;
      searchNote = null;
    });
    map.move(p, 17);
  }

  LatLng get _start => pin ?? _cityCenters[widget.city] ?? const LatLng(-2.5, 118);
  double get _zoom => pin != null ? 17 : (_cityCenters.containsKey(widget.city) ? 13 : 5);

  Future<void> _useMyLocation() async {
    setState(() => locating = true);
    final fix = await locationSource.current();
    if (!mounted) return;
    setState(() => locating = false);
    if (fix.status != LocStatus.ok) {
      showNgSnack(
        context,
        switch (fix.status) {
          LocStatus.serviceOff => 'Lokasi HP sedang mati. Nyalakan dulu, lalu coba lagi.',
          LocStatus.denied || LocStatus.deniedForever => 'Izin lokasi ditolak. Ketuk peta untuk memilih titik.',
          _ => 'Lokasi belum terbaca. Coba lagi di tempat terbuka.',
        },
        kind: SnackKind.error,
        action: fix.status == LocStatus.deniedForever ? 'Pengaturan' : null,
        onAction: fix.status == LocStatus.deniedForever ? locationSource.openAppSettings : null,
      );
      return;
    }
    final p = LatLng(fix.lat!, fix.lng!);
    setState(() => pin = p);
    map.move(p, 17);
  }

  @override
  void dispose() {
    q.dispose();
    map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final online = AppScope.of(context).online;
    final label = q.text.trim().isEmpty ? 'Titik terpilih' : q.text.trim();
    final p = pin;
    return Scaffold(
      backgroundColor: AppColors.mapLand,
      body: Stack(
        children: [
          Positioned.fill(
            child: LiveMap(center: _start, zoom: _zoom, target: p, controller: map, onTap: (x) => setState(() => pin = x)),
          ),
          Positioned(
            right: kMargin,
            bottom: 16,
            child: Material(
              color: AppColors.surface,
              shape: const CircleBorder(),
              elevation: 2,
              child: locating
                  ? const SizedBox.square(dimension: 48, child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2)))
                  : IconBtn('my_location', label: 'Pakai lokasi saya sekarang', size: 48, onTap: _useMyLocation),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 0),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.only(left: 4, right: 4),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: AppColors.control),
                    boxShadow: kFloatShadow,
                  ),
                  child: Row(
                    children: [
                      IconBtn('arrow_back', label: 'Kembali', size: 44, iconSize: 20, onTap: () => Navigator.pop(context)),
                      const SizedBox(width: 2),
                      Expanded(
                        child: TextField(
                          controller: q,
                          style: AppText.body,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _search(),
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration.collapsed(hintText: 'Nama tempat', hintStyle: AppText.body.muted),
                        ),
                      ),
                      if (q.text.isNotEmpty)
                        IconBtn('close', label: 'Hapus teks', size: 44, iconSize: 18, color: AppColors.muted, onTap: () => setState(q.clear)),
                      searching
                          ? const SizedBox.square(dimension: 44, child: Padding(padding: EdgeInsets.all(13), child: CircularProgressIndicator(strokeWidth: 2)))
                          : IconBtn('search', label: 'Cari tempat di peta', size: 44, iconSize: 20, onTap: _search),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (hits != null && hits!.isNotEmpty || searchNote != null)
            Positioned(
              left: kMargin,
              right: kMargin,
              top: MediaQuery.paddingOf(context).top + 66,
              child: Material(
                color: AppColors.surface,
                elevation: 2,
                borderRadius: BorderRadius.circular(AppRadius.control),
                clipBehavior: Clip.antiAlias,
                child: searchNote != null
                    ? Padding(padding: const EdgeInsets.all(14), child: Text(searchNote!, style: AppText.small))
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var k = 0; k < hits!.length; k++) ...[
                            if (k > 0) const NgDivider(inset: 14),
                            InkWell(
                              onTap: () => _pick(hits![k]),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                child: Row(
                                  children: [
                                    const AppIcon('location_on', size: 20, color: AppColors.muted),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(hits![k].name, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                                          Text(hits![k].address, style: AppText.small.muted, maxLines: 2, overflow: TextOverflow.ellipsis),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
          boxShadow: kFloatShadow,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.control, borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(height: 14),
                if (!online) ...[
                  const NgBanner(
                    kind: BannerKind.offline,
                    title: 'Peta butuh internet',
                    text: 'Kamu tetap bisa memakai lokasimu sekarang lewat tombol di kanan bawah peta.',
                  ),
                  const SizedBox(height: 14),
                ],
                Row(
                  children: [
                    if (widget.photo != null) ...[Photo(widget.photo, width: 76, height: 76, radius: AppRadius.card), const SizedBox(width: 12)],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: AppText.h2),
                          const SizedBox(height: 4),
                          Text(
                            p == null
                                ? 'Cari nama tempat di atas, atau ketuk peta di posisinya. Titiknya dipakai untuk check-in GPS saat trip berjalan.'
                                : 'Titik ${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}. Ketuk peta untuk memindahkannya.',
                            style: AppText.small.muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                NgButton(
                  'Pilih lokasi ini',
                  trailingIcon: 'arrow_forward',
                  expand: true,
                  onPressed: p == null
                      ? null
                      : () => Navigator.pop<PickedPoint>(context, (
                          address: widget.city.isEmpty ? label : '$label, ${widget.city}',
                          lat: p.latitude,
                          lng: p.longitude,
                        )),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
