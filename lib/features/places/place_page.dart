import 'package:flutter/material.dart';

import '../../data/places.dart';
import '../../widgets/ui.dart';
import '../purchase/purchase_pages.dart';
import '../trips/schedule_logic.dart';

/// Buka halaman tempat. Rute diberi nama 'place' supaya alur bayar bisa kembali ke sini.
/// [trip] dan [day]: dibuka dari jadwal trip, tanggal kunjungan mengikuti hari itu.
void openPlace(BuildContext context, Place p, {Trip? trip, int? day}) => Navigator.of(context).push(
  MaterialPageRoute(
    settings: const RouteSettings(name: 'place'),
    builder: (_) => PlacePage(place: p, trip: trip, day: day),
  ),
);

/// "Buka 08.00 sampai 17.00" atau "Buka setiap saat".
String hoursText(Place p) => p.hours == null ? 'Buka setiap saat' : 'Buka ${p.hours!.$1} sampai ${p.hours!.$2}';

/// Ketukan pada stop di jadwal: buka halaman tempat kalau stop itu ada di katalog, null kalau tidak.
VoidCallback? placeTap(BuildContext context, Stop stop, {Trip? trip, int? day}) {
  final p = placeForStop(stop);
  return p == null ? null : () => openPlace(context, p, trip: trip, day: day);
}

/// Stop ini tempat yang menjual tiket masuk di NgikutAja.
bool sellsTickets(Stop stop) => placeForStop(stop)?.offers.isNotEmpty ?? false;

/// Detail tempat wisata: info, jam buka, tiket yang bisa dibeli, dan hal lain di tempat itu
/// (sewa, pemandu, souvenir) sebagai keterangan saja.
class PlacePage extends StatefulWidget {
  const PlacePage({super.key, required this.place, this.trip, this.day});
  final Place place;
  final Trip? trip;
  final int? day;

  @override
  State<PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends State<PlacePage> {
  Place get p => widget.place;
  final Map<String, int> qty = {};
  DateTime? date;

  /// Trip yang memuat tempat ini: dari halaman trip, atau trip mendatang milik akun ini.
  late final (Trip, int)? visit = widget.trip != null && widget.day != null ? (widget.trip!, widget.day!) : AppScope.read(context).tripVisit(p.id);

  @override
  void initState() {
    super.initState();
    final v = visit;
    if (v != null) date = v.$1.dayDate(v.$2);
  }

  List<OrderLine> get lines => [
    for (final o in p.offers)
      if ((qty[o.id] ?? 0) > 0) OrderLine(o, qty[o.id]!),
  ];

  Future<void> _pickDate() async {
    final app = AppScope.read(context);
    final picked = await pickDate(context, initial: date ?? app.today, title: 'Tanggal kunjungan');
    if (picked != null) setState(() => date = picked);
  }

  void _next() {
    if (!requireLogin(context)) return;
    final v = visit;
    final usesTrip = v != null && date != null && v.$1.dayDate(v.$2) != null && sameDay(v.$1.dayDate(v.$2)!, date!);
    push(
      context,
      OrderConfirmPage(
        draft: OrderDraft(place: p, lines: lines, visitDate: date, trip: usesTrip ? v.$1 : null),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ls = lines;
    final total = ls.fold<int>(0, (a, l) => a + l.total);
    final count = ls.fold<int>(0, (a, l) => a + l.qty);
    final missingDate = count > 0 && date == null;
    final v = visit;
    final paid = app.paidAt(p.id, on: date);

    final info = Padding(
      padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
      child: Gap(
        12,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Pill(p.cat.label, kind: PillKind.teal, icon: p.cat.icon),
          ),
          Text(p.name, style: AppText.h1),
          MetaRow([('location_on', '${p.city}, ${p.region}'), ('schedule', hoursText(p))]),
          Text(p.desc, style: AppText.body),
          if (p.address != null || p.hasPoint)
            Row(
              children: [
                Expanded(child: Text(p.address ?? p.name, style: AppText.small.muted)),
                const SizedBox(width: 12),
                TextLink(
                  'Buka di Maps',
                  icon: 'north_east',
                  style: AppText.smallStrong,
                  onTap: () => openMaps('${p.name}, ${p.city}', lat: p.lat, lng: p.lng),
                ),
              ],
            ),
          if (v != null)
            NgBanner(
              kind: BannerKind.info,
              icon: 'luggage',
              text:
                  'Ada di trip "${v.$1.title}", Hari ${v.$2 + 1}'
                  '${v.$1.dayDate(v.$2) == null ? '' : ' (${dateShort(v.$1.dayDate(v.$2)!)})'}.'
                  '${p.offers.isEmpty ? '' : ' Tanggal tiket mengikuti hari itu.'}',
            ),
          if (paid.isNotEmpty)
            NgBanner(
              kind: BannerKind.success,
              icon: 'local_activity',
              text: 'Kamu sudah punya pesanan di sini: ${paid.first.summary}.',
              action: 'Lihat',
              onAction: () => push(context, TransactionDetailPage(tx: paid.first)),
            ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: p.photo == null ? NgAppBar(title: p.city) : const HeroScrim(),
      extendBodyBehindAppBar: p.photo != null,
      body: ListView(
        // Tanpa tiket tidak ada bar bawah: isi terakhir harus bisa digulir sampai di atas navigasi HP.
        padding: p.offers.isEmpty ? withNavInset(context, const EdgeInsets.only(bottom: 24)) : const EdgeInsets.only(bottom: 24),
        children: [
          if (p.photo != null) HeroPhoto(p.photo, height: 220, semantic: 'Foto ${p.name}'),
          info,
          const SizedBox(height: 24),
          if (p.offers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: NgCard(
                child: Row(
                  children: [
                    const AppIcon('local_activity', color: AppColors.muted),
                    const SizedBox(width: 12),
                    Expanded(child: Text('Belum ada tiket untuk tempat ini di NgikutAja.', style: AppText.body.muted)),
                  ],
                ),
              ),
            )
          else ...[
            const SectionHead('Tiket'),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: BoxList(
                children: [for (final o in p.offers) _OfferRow(o, qty: qty[o.id] ?? 0, onChanged: (n) => setState(() => qty[o.id] = n))],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: NgField(
                label: 'Tanggal kunjungan',
                icon: 'calendar_today',
                value: date == null ? 'Pilih tanggal' : dateLong(date!),
                trailing: 'expand_more',
                onTap: _pickDate,
                helper: 'Tiket berlaku di tanggal ini.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 0),
              child: Text(
                app.gatewayReady ? 'Harga dari katalog NgikutAja. Pembayaran lewat Midtrans.' : 'Harga dari katalog NgikutAja. Pembayaran masih simulasi.',
                style: AppText.small.muted,
              ),
            ),
          ],
          if (p.extras.isNotEmpty) ...[
            const SizedBox(height: 24),
            const SectionHead('Juga ada di sini'),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: BoxList(
                children: [
                  for (final e in p.extras)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: SizedBox(width: double.infinity, child: Text(e, style: AppText.body)),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
              child: Text('Dibayar langsung di lokasi, tidak lewat NgikutAja.', style: AppText.small.muted),
            ),
          ],
        ],
      ),
      bottomNavigationBar: p.offers.isEmpty
          ? null
          : BottomBar(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rp(total), style: AppText.h2),
                      const SizedBox(height: 2),
                      Text(
                        count == 0
                            ? 'Belum ada yang dipilih'
                            : missingDate
                            ? 'Pilih tanggal kunjungan dulu'
                            : '$count tiket',
                        style: AppText.small.muted,
                      ),
                    ],
                  ),
                ),
                NgButton('Lanjut', onPressed: count == 0 || missingDate ? null : _next),
              ],
            ),
    );
  }
}

class _OfferRow extends StatelessWidget {
  const _OfferRow(this.o, {required this.qty, required this.onChanged});
  final Offer o;
  final int qty;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(o.name, style: AppText.bodyStrong),
              const SizedBox(height: 2),
              Text('${rp(o.price)} per ${o.unit}', style: AppText.small),
              if (o.desc != null) ...[const SizedBox(height: 2), Text(o.desc!, style: AppText.small.muted)],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Semantics(
          label: '${o.name}, jumlah $qty',
          child: NgStepper(value: qty, min: 0, max: 20, onChanged: onChanged),
        ),
      ],
    ),
  );
}

/// Katalog tempat wisata per kota. Dibuka dari Explore dan pencarian.
class PlacesPage extends StatefulWidget {
  const PlacesPage({super.key, this.city = ''});
  final String city;

  @override
  State<PlacesPage> createState() => _PlacesPageState();
}

class _PlacesPageState extends State<PlacesPage> {
  late String city = widget.city;

  @override
  Widget build(BuildContext context) {
    final cities = <String>{for (final p in placeCatalog) p.city}.toList();
    final list = city.isEmpty ? placeCatalog : placeCatalog.where((p) => p.city == city).toList();
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Tempat wisata'),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.only(bottom: 24)),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 12),
            child: Row(
              children: [
                NgChip('Semua kota', selected: city.isEmpty, onTap: () => setState(() => city = '')),
                for (final c in cities) ...[const SizedBox(width: 8), NgChip(c, selected: city == c, onTap: () => setState(() => city = c))],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: BoxList(inset: 78, children: [for (final p in list) PlaceRow(p, onTap: () => openPlace(context, p))]),
          ),
        ],
      ),
    );
  }
}

/// Baris tempat: foto, nama, kota, dan harga tiket termurah kalau ada.
class PlaceRow extends StatelessWidget {
  const PlaceRow(this.p, {super.key, required this.onTap, this.trailing});
  final Place p;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Tap(
      onTap: onTap,
      label: p.name,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Photo(p.photo, width: 52, height: 52, radius: AppRadius.inner, placeholderIcon: p.cat.icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: AppText.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(p.city, style: AppText.small.muted),
                  if (p.offers.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text('Tiket mulai ${rp(p.entryPrice)}', style: AppText.small.c(AppColors.primaryStrong)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing ?? const AppIcon('chevron_right', color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

/// Pilih tempat dari katalog untuk mengisi stop.
/// Kalau stop lain di hari itu punya titik, tempat terdekat tampil lebih dulu (wilayah mengikuti hari kunjungan).
/// Kalau belum, tempat di [city] tampil lebih dulu.
Future<Place?> pickCatalogPlace(BuildContext context, String city, {List<Stop> day = const []}) {
  final c = dayCenter(day);
  final List<(String, List<Place>)> groups;
  if (c != null) {
    final sorted = nearestFirst(placeCatalog, day);
    bool near(Place p) => p.hasPoint && kmBetween(p.lat!, p.lng!, c.$1, c.$2) <= regionKm;
    groups = [('Dekat tempat lain di hari ini', sorted.where(near).toList()), ('Lebih jauh', sorted.where((p) => !near(p)).toList())];
  } else {
    final inCity = placesIn(city);
    final split = city.trim().isNotEmpty && inCity.length < placeCatalog.length;
    groups = split ? [('Di $city', inCity), ('Kota lain', placeCatalog.where((p) => !inCity.contains(p)).toList())] : [('Semua tempat', placeCatalog)];
  }
  return showNgSheet<Place>(
    context,
    title: 'Pilih dari katalog',
    scroll: true,
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, list) in groups)
          if (list.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Text(label, style: AppText.bodyStrong),
            ),
            BoxList(inset: 78, children: [for (final p in list) PlaceRow(p, onTap: () => Navigator.pop(ctx, p))]),
          ],
      ],
    ),
  );
}

/// Tombol di form stop: isi nama, kategori, biaya, foto, dan titik dari katalog.
class CatalogButton extends StatelessWidget {
  const CatalogButton({super.key, required this.city, this.day = const [], required this.onPicked});
  final String city;
  final List<Stop> day;
  final ValueChanged<Place> onPicked;

  @override
  Widget build(BuildContext context) => DashedAction(
    'Pilih dari katalog',
    icon: 'local_activity',
    onTap: () async {
      final p = await pickCatalogPlace(context, city, day: day);
      if (p != null) onPicked(p);
    },
  );
}

/// Di halaman stop saat trip berjalan: tiket yang sudah dibeli untuk hari itu, atau tautan untuk membeli.
class PlaceTickets extends StatelessWidget {
  const PlaceTickets({super.key, required this.stop, required this.trip, required this.day});
  final Stop stop;
  final Trip trip;
  final int day;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = placeForStop(stop);
    if (p == null || p.offers.isEmpty) return const SizedBox.shrink();
    final paid = app.paidAt(p.id, on: trip.dayDate(day));
    if (paid.isNotEmpty) {
      return NgBanner(
        kind: BannerKind.success,
        icon: 'local_activity',
        text: 'Sudah dibeli: ${paid.first.summary}. Tunjukkan kode ${paid.first.id} di loket.',
        action: 'Lihat pesanan',
        onAction: () => push(context, TransactionDetailPage(tx: paid.first)),
      );
    }
    final from = p.offers.map((o) => o.price).reduce((a, b) => a < b ? a : b);
    return NgCard(
      padding: const EdgeInsets.all(12),
      onTap: () => openPlace(context, p, trip: trip, day: day),
      child: Row(
        children: [
          const IconTile('local_activity', size: 44, iconSize: 22, fill: AppColors.tealPale),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tiket masuk', style: AppText.bodyStrong),
                const SizedBox(height: 2),
                Text('Mulai ${rp(from)} di ${p.name}', style: AppText.small.muted),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const AppIcon('chevron_right', color: AppColors.muted),
        ],
      ),
    );
  }
}
