import 'package:flutter/material.dart';

import '../../widgets/live_map.dart';
import '../../widgets/ui.dart';
import '../places/place_page.dart';
import '../service/location_service.dart';
import 'checkin_history_page.dart';
import 'checkin_page.dart';
import 'expenses_page.dart';
import 'photo_pages.dart';

/// Jarak dan waktu tempuh dari data contoh (belum ada layanan rute).
const travelInfo = {'Bukit Holbung': ('6,4 km', '18 menit', 'Naik motor')};

/// 6.1 Travel Mode (dan 6.7 saat offline).
class TravelModePage extends StatelessWidget {
  const TravelModePage({super.key, required this.trip});
  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = trip;
    final day = app.currentDay(t);
    final stops = t.plan[day];
    final next = app.nextIndex(t, day);
    final date = t.dayDate(day);
    final done = t.visited();
    final total = t.places();

    return AnnotatedRegion(
      value: kLightIcons.copyWith(systemNavigationBarColor: AppColors.surface, systemNavigationBarIconBrightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: AppColors.ground,
        body: Column(
          children: [
            Container(
              color: AppColors.ink,
              child: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    if (!app.online)
                      const NgBanner(
                        kind: BannerKind.offline,
                        text: 'Kamu sedang offline. Jadwal dan catatan tetap bisa dibuka, check-in disimpan dulu di HP.',
                      ),
                    SizedBox(
                      height: 56,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4, right: 12),
                        child: Row(
                          children: [
                            IconBtn('close', label: 'Tutup Travel Mode', color: AppColors.white, onTap: () => Navigator.pop(context)),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Semantics(header: true, child: Text('Travel Mode', style: AppText.h2.white)),
                            ),
                            Container(
                              height: 28,
                              padding: const EdgeInsets.only(left: 6, right: 10),
                              decoration: BoxDecoration(color: AppColors.inkRaised, borderRadius: BorderRadius.circular(AppRadius.tag)),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppIcon(!app.online ? 'cloud_off' : (t.offline ? 'cloud_done' : 'cloud_off'), size: 16, color: AppColors.white),
                                  const SizedBox(width: 6),
                                  Text(
                                    !app.online ? 'Offline' : (t.offline ? 'Tersimpan offline' : 'Belum tersimpan offline'),
                                    style: AppText.smallStrong.white,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hari ${day + 1}${date != null ? ', ${weekdaysLong[date.weekday - 1]} ${date.day} ${monthsShort[date.month - 1]}' : ''}',
                            style: AppText.bodyStrong.c(AppColors.yellow),
                          ),
                          const SizedBox(height: 6),
                          Text(t.title, style: AppText.h1.white),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Text('$done dari $total tempat selesai', style: AppText.small.white),
                              const Spacer(),
                              Text('${total == 0 ? 0 : (done / total * 100).round()}%', style: AppText.smallStrong.white),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Progress(total == 0 ? 0 : done / total, track: AppColors.inkRaised),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(kMargin, 14, kMargin, 16),
                children: [
                  if (next != null)
                    _NextCard(trip: t, day: day, i: next)
                  else
                    NgCard(
                      child: Row(
                        children: [
                          const AppIcon('task_alt', color: AppColors.positive),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(stops.isEmpty ? 'Tidak ada aktivitas hari ini.' : 'Semua aktivitas hari ini sudah selesai.', style: AppText.bodyStrong),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: Text('Jadwal hari ini', style: AppText.h2)),
                      Text('${stops.length} aktivitas', style: AppText.small.muted),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < stops.length; i++)
                    StopRow(
                      stops[i],
                      n: i + 1,
                      last: i == stops.length - 1,
                      note: false,
                      thumb: false,
                      state: t.isChecked(day, i) ? MarkerState.done : (i == next ? MarkerState.next : MarkerState.todo),
                      line: t.isChecked(day, i) ? AppColors.teal : AppColors.rule,
                      onTap: () => push(context, TravelStopPage(trip: t, day: day, i: i)),
                      extra: t.isChecked(day, i) ? Text('Check-in ${t.checkins['$day-$i']}', style: AppText.smallStrong.c(AppColors.positive)) : null,
                    ),
                  const SizedBox(height: 16),
                  BoxList(
                    children: [
                      ListRow(
                        icon: 'history',
                        title: 'Riwayat check-in',
                        sub: '$done dari $total tempat di semua hari',
                        padH: 14,
                        onTap: () => push(context, CheckinHistoryPage(trip: t)),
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
              child: NgButton(
                'Pengeluaran',
                kind: BtnKind.secondary,
                size: BtnSize.md,
                icon: 'payments',
                expand: true,
                onPressed: () => push(context, ExpensesPage(trip: t)),
              ),
            ),
            Expanded(
              child: NgButton(
                'Tambah foto',
                kind: BtnKind.secondary,
                size: BtnSize.md,
                icon: 'add_a_photo',
                expand: true,
                onPressed: () => addTripPhoto(context, t, day),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NextCard extends StatelessWidget {
  const _NextCard({required this.trip, required this.day, required this.i});
  final Trip trip;
  final int day;
  final int i;

  @override
  Widget build(BuildContext context) {
    final st = trip.plan[day][i];
    final info = travelInfo[st.name];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.yellow, width: 2),
      ),
      child: Column(
        children: [
          Tap(
            onTap: () => push(context, TravelStopPage(trip: trip, day: day, i: i)),
            radius: 6,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Marker(i + 1, state: MarkerState.next, size: 22),
                          const SizedBox(width: 6),
                          Text('Berikutnya pukul ${st.start}', style: AppText.smallStrong.muted),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(st.name, style: AppText.h2),
                      const SizedBox(height: 6),
                      MetaRow([(st.cat.icon, st.cat.label), if (info != null) ('near_me', info.$1), if (info != null) ('timer', info.$2)]),
                    ],
                  ),
                ),
                if (st.photo != null) ...[const SizedBox(width: 12), Photo(st.photo, width: 68, height: 68, radius: AppRadius.inner)],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: NgButton(
                  'Navigasi',
                  icon: 'directions',
                  expand: true,
                  onPressed: () => push(context, NavigationPage(trip: trip, day: day, i: i)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NgButton(
                  'Check-in',
                  kind: BtnKind.secondary,
                  icon: 'pin_drop',
                  expand: true,
                  onPressed: () => push(context, CheckinPage(trip: trip, day: day, i: i)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 6.2 Detail Stop Saat Perjalanan.
class TravelStopPage extends StatelessWidget {
  const TravelStopPage({super.key, required this.trip, required this.day, required this.i});
  final Trip trip;
  final int day;
  final int i;

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    final st = trip.plan[day][i];
    final checked = trip.isChecked(day, i);
    final photos = [?st.photo, if (trip.cover != null && trip.cover != st.photo) trip.cover!];
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const HeroScrim(),
      extendBodyBehindAppBar: true,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          HeroPhoto(st.photo ?? trip.cover, height: 220, semantic: st.name),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 24),
            child: Gap(
              14,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    checked
                        ? Pill('Check-in ${trip.checkins['$day-$i']}', kind: PillKind.positive, icon: 'check')
                        : const Pill('Belum dikunjungi', kind: PillKind.warning),
                    Pill('Aktivitas ${i + 1} dari ${trip.plan[day].length}'),
                  ],
                ),
                Text(st.name, style: AppText.h1),
                MetaRow([('schedule', '${st.start}–${st.end}'), (st.cat.icon, st.cat.label), ('payments', st.cost > 0 ? rp(st.cost) : 'Gratis')]),
                if (st.desc != null) Text(st.desc!, style: AppText.body),
                if (st.note != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.yellowPale, borderRadius: BorderRadius.circular(AppRadius.card)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const AppIcon('lightbulb', size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Catatan creator', style: AppText.bodyStrong),
                              const SizedBox(height: 2),
                              Text(st.note!, style: AppText.body),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                PlaceTickets(stop: st, trip: trip, day: day),
                if (st.hasPoint) _PlaceMap(stop: st),
                if (photos.isNotEmpty)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Foto tempat', style: AppText.h2),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (var k = 0; k < photos.length; k++) ...[
                            if (k > 0) const SizedBox(width: 10),
                            Expanded(child: Photo(photos[k], height: 110, radius: AppRadius.inner)),
                          ],
                          if (photos.length == 1) ...[const SizedBox(width: 10), const Expanded(child: SizedBox())],
                        ],
                      ),
                    ],
                  ),
                Row(
                  children: [
                    Expanded(
                      child: NgButton(
                        'Navigasi',
                        icon: 'directions',
                        expand: true,
                        onPressed: () => push(context, NavigationPage(trip: trip, day: day, i: i)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: NgButton(
                        checked ? 'Sudah check-in' : 'Check-in',
                        kind: BtnKind.secondary,
                        icon: 'pin_drop',
                        expand: true,
                        onPressed: checked ? null : () => push(context, CheckinPage(trip: trip, day: day, i: i)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Peta kecil titik tempat (dari halaman detail stop Travel Mode). Saat offline cukup koordinatnya.
class _PlaceMap extends StatelessWidget {
  const _PlaceMap({required this.stop});
  final Stop stop;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = LatLng(stop.lat!, stop.lng!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Lokasi', style: AppText.h2),
        const SizedBox(height: 8),
        if (app.online)
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: SizedBox(
              height: 180,
              child: LiveMap(center: p, target: p),
            ),
          )
        else
          Text('Peta butuh internet. Titik ${stop.lat!.toStringAsFixed(5)}, ${stop.lng!.toStringAsFixed(5)}.', style: AppText.small.muted),
      ],
    );
  }
}

/// 6.3 Navigasi. Kalau tempat punya titik, peta asli dan jarak dari posisi HP dipakai.
class NavigationPage extends StatefulWidget {
  const NavigationPage({super.key, required this.trip, required this.day, required this.i});
  final Trip trip;
  final int day;
  final int i;

  @override
  State<NavigationPage> createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  LocFix? fix;

  Stop get st => widget.trip.plan[widget.day][widget.i];

  @override
  void initState() {
    super.initState();
    if (st.hasPoint) {
      locationSource.current().then((f) {
        if (mounted) setState(() => fix = f);
      });
    }
  }

  LatLng? get _me {
    final f = fix;
    return f != null && f.status == LocStatus.ok ? LatLng(f.lat!, f.lng!) : null;
  }

  Widget _box(List<(String, String)> cells) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(color: AppColors.ground, borderRadius: BorderRadius.circular(AppRadius.card)),
    child: IntrinsicHeight(
      child: Row(
        children: [
          for (var k = 0; k < cells.length; k++) ...[
            if (k > 0) Container(width: 1, color: AppColors.line),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cells[k].$1, style: AppText.small.muted),
                    const SizedBox(height: 2),
                    Text(cells[k].$2, style: AppText.h2),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final trip = widget.trip;
    final day = widget.day;
    final i = widget.i;
    final info = travelInfo[st.name];
    final prev = i > 0 ? i - 1 : null;
    final me = _me;
    final live = st.hasPoint && app.online;
    final target = st.hasPoint ? LatLng(st.lat!, st.lng!) : null;
    final straight = me != null && target != null ? distanceMeters(me.latitude, me.longitude, target.latitude, target.longitude) : null;
    return Scaffold(
      backgroundColor: AppColors.mapLand,
      body: Stack(
        children: [
          Positioned.fill(
            child: live
                ? LiveMap(center: target!, zoom: 15, target: target, me: me)
                : MapView(
                    height: null,
                    kind: MapKind.lake,
                    radius: 0,
                    pins: [
                      if (prev != null) MapPin(.8, .33, n: prev + 1, state: trip.isChecked(day, prev) ? MarkerState.done : MarkerState.todo),
                      MapPin(.55, .5, n: i + 1, state: MarkerState.next),
                    ],
                    me: const Offset(.72, .38),
                    label: false,
                  ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: IconBtn('arrow_back', label: 'Kembali', bg: AppColors.surface, size: 40, onTap: () => Navigator.pop(context)),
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
            padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 12),
            child: Gap(
              14,
              children: [
                Row(
                  children: [
                    Marker(i + 1, state: MarkerState.next),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(st.name, style: AppText.h2),
                          const SizedBox(height: 2),
                          Text(st.address ?? trip.region, style: AppText.small.muted),
                        ],
                      ),
                    ),
                  ],
                ),
                if (straight != null) ...[
                  _box([('Jarak garis lurus', meterText(straight))]),
                  Text('Rute dan waktu tempuh dibuka di Google Maps.', style: AppText.small.muted),
                ] else if (info != null)
                  _box([('Jarak', info.$1), (info.$3, '± ${info.$2}')])
                else
                  Text(
                    st.hasPoint
                        ? 'Rute dan jarak tempuh dibuka di Google Maps.'
                        : 'Peta di atas masih gambar sementara. Rute dan jarak asli dibuka di Google Maps.',
                    style: AppText.small.muted,
                  ),
                NgButton(
                  'Buka Google Maps',
                  icon: 'map',
                  expand: true,
                  onPressed: () async {
                    final ok = await openMaps('${st.name}, ${st.address ?? trip.region}', directions: true, lat: st.lat, lng: st.lng);
                    if (!ok && context.mounted) showNgSnack(context, 'Google Maps tidak bisa dibuka.', kind: SnackKind.error);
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
