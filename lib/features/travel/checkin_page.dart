import 'package:flutter/material.dart';

import '../../widgets/live_map.dart';
import '../../widgets/ui.dart';
import '../service/location_service.dart';
import 'checkin_history_page.dart';
import 'travel_mode_page.dart' show checkInViewerText;

/// Jarak untuk ditampilkan: "40 m" atau "1,2 km".
String meterText(double m) => m < 1000 ? '${m.round()} m' : '${decimal(m / 1000)} km';

/// 6.4 Check-in GPS. Posisi HP dibandingkan dengan titik tempat; check-in terbuka dalam radius 100 m.
/// Tempat yang belum punya titik (itinerary lama atau contoh) tetap bisa di-check-in manual.
class CheckinPage extends StatefulWidget {
  const CheckinPage({super.key, required this.trip, required this.day, required this.i});
  final Trip trip;
  final int day;
  final int i;

  @override
  State<CheckinPage> createState() => _CheckinPageState();
}

class _CheckinPageState extends State<CheckinPage> {
  bool done = false;
  bool locating = false;
  LocFix? fix;

  Stop get st => widget.trip.plan[widget.day][widget.i];

  @override
  void initState() {
    super.initState();
    if (st.hasPoint) _locate();
  }

  Future<void> _locate() async {
    setState(() => locating = true);
    final f = await locationSource.current();
    if (!mounted) return;
    setState(() {
      fix = f;
      locating = false;
    });
  }

  double? get _distance {
    final f = fix;
    if (f == null || f.status != LocStatus.ok || !st.hasPoint) return null;
    return distanceMeters(f.lat!, f.lng!, st.lat!, st.lng!);
  }

  void _checkIn(AppState app) {
    app.checkIn(widget.trip, widget.day, widget.i);
    setState(() => done = true);
  }

  Widget _map(AppState app) {
    final f = fix;
    if (st.hasPoint && app.online) {
      final target = LatLng(st.lat!, st.lng!);
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: SizedBox(
          height: 210,
          child: LiveMap(
            center: target,
            zoom: 17,
            target: target,
            ring: checkInRadius,
            me: f != null && f.status == LocStatus.ok ? LatLng(f.lat!, f.lng!) : null,
          ),
        ),
      );
    }
    return NgCard(
      child: Row(
        children: [
          IconTile(st.hasPoint ? 'cloud_off' : 'location_on', size: 40, iconSize: 22, fill: AppColors.tealPale),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              st.hasPoint
                  ? 'Peta butuh internet. GPS tetap bisa dipakai untuk check-in. Titik ${st.lat!.toStringAsFixed(5)}, ${st.lng!.toStringAsFixed(5)}.'
                  : '${st.name} belum punya titik di peta.',
              style: AppText.small.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _status() {
    final f = fix;
    final d = _distance;
    if (!st.hasPoint) {
      return NgBanner(
        kind: BannerKind.info,
        title: 'Check-in tanpa GPS',
        text: 'Creator belum memilih titik ${st.name} di peta, jadi posisimu tidak bisa dicek. Kamu tetap bisa check-in manual.',
      );
    }
    if (locating || f == null) {
      return const NgBanner(
        kind: BannerKind.info,
        icon: 'my_location',
        title: 'Mencari posisimu',
        text: 'Pastikan lokasi HP menyala. Di tempat terbuka GPS lebih cepat terbaca.',
      );
    }
    return switch (f.status) {
      LocStatus.serviceOff => NgBanner(
        title: 'Lokasi HP mati',
        text: 'Nyalakan lokasi (GPS) di HP supaya posisimu bisa dicek.',
        action: 'Nyalakan lokasi',
        onAction: () async {
          await locationSource.openLocationSettings();
          if (mounted) _locate();
        },
      ),
      LocStatus.denied => NgBanner(
        title: 'Izin lokasi belum diberikan',
        text: 'Check-in memakai GPS untuk memastikan kamu ada di lokasi.',
        action: 'Minta izin lagi',
        onAction: _locate,
      ),
      LocStatus.deniedForever => NgBanner(
        title: 'Izin lokasi diblokir',
        text: 'Aktifkan izin lokasi untuk NgikutAja di pengaturan HP.',
        action: 'Cara mengaktifkan',
        onAction: () => push(context, PermissionDeniedPage(place: st.name, onOpenSettings: locationSource.openAppSettings)),
      ),
      LocStatus.error => NgBanner(title: 'Posisimu belum terbaca', text: 'Coba lagi di tempat terbuka.', action: 'Coba lagi', onAction: _locate),
      LocStatus.ok when d! <= checkInRadius => NgBanner(
        kind: BannerKind.success,
        title: 'Kamu sudah di lokasi',
        text: 'Posisimu ${meterText(d)} dari titik ${st.name}. Batas check-in ${checkInRadius.round()} m.',
      ),
      LocStatus.ok => NgBanner(
        title: 'Masih jauh dari lokasi',
        text:
            'Posisimu ${meterText(d!)} dari titik ${st.name}. Check-in terbuka saat kamu berada dalam ${checkInRadius.round()} m.'
            '${(f.accuracy ?? 0) > 50 ? ' Sinyal GPS kurang teliti (sekitar ${meterText(f.accuracy!)}).' : ''}',
        action: 'Cek lagi',
        onAction: _locate,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = widget.trip;
    final stops = t.plan[widget.day];
    final nextAfter = app.nextIndex(t, widget.day);
    final d = _distance;
    // Viewer (Hanya lihat) tidak bisa check-in.
    final viewer = !app.canEdit(t);
    final canCheckIn = !viewer && (!st.hasPoint || (d != null && d <= checkInRadius));
    final history = [
      for (var k = 0; k < stops.length; k++)
        if (t.isChecked(widget.day, k)) k,
    ];

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: 'Check-in', sub: st.name),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            14,
            children: [
              _map(app),
              if (done)
                Entrance(
                  child: NgBanner(
                    kind: BannerKind.success,
                    lead: const DrawnCheck(size: 20, color: AppColors.positiveInk),
                    title: 'Check-in berhasil pukul ${t.checkins['${widget.day}-${widget.i}']}',
                    text: nextAfter == null
                        ? '${st.name} tercatat. Semua aktivitas hari ini sudah selesai.'
                        : '${st.name} tercatat. Berikutnya ${stops[nextAfter].name} pukul ${stops[nextAfter].start}.',
                  ),
                )
              else
                _status(),
              if (done)
                NgButton('Kembali ke Travel Mode', expand: true, onPressed: () => Navigator.pop(context))
              else
                NgButton(
                  st.hasPoint ? 'Check-in sekarang' : 'Check-in tanpa GPS',
                  icon: 'pin_drop',
                  expand: true,
                  onPressed: canCheckIn ? () => _checkIn(app) : null,
                ),
              if (viewer && !done) Text(checkInViewerText, style: AppText.small.muted),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHead(
                    'Riwayat check-in hari ini',
                    padded: false,
                    action: 'Semua hari',
                    onAction: () => push(context, CheckinHistoryPage(trip: t)),
                  ),
                  const SizedBox(height: 8),
                  if (history.isEmpty)
                    Text('Belum ada check-in hari ini.', style: AppText.body.muted)
                  else
                    BoxList(
                      children: [
                        for (final k in history)
                          ListRow(
                            lead: Marker(k + 1, state: MarkerState.done, size: 22),
                            title: stops[k].name,
                            sub: 'Check-in pukul ${t.checkins['${widget.day}-$k']}',
                            trailing: null,
                            padH: 14,
                          ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 11 Permission denied: dibuka dari check-in saat izin lokasi diblokir permanen.
class PermissionDeniedPage extends StatelessWidget {
  const PermissionDeniedPage({super.key, required this.place, required this.onOpenSettings});
  final String place;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.ground,
    appBar: NgAppBar(title: 'Check-in', sub: place),
    body: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 24, kMargin, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: IconTile('location_on', size: 48, fill: AppColors.surface, iconSize: 26, border: AppColors.line),
            ),
            const SizedBox(height: 14),
            Text('Izin lokasi dibutuhkan', style: AppText.h1),
            const SizedBox(height: 14),
            Text(
              'Check-in memakai GPS untuk memastikan kamu benar-benar berada di lokasi. '
              'Izin lokasi untuk NgikutAja sedang dinonaktifkan di pengaturan perangkat.',
              style: AppText.body.muted,
            ),
            const Spacer(),
            NgButton('Buka pengaturan HP', icon: 'settings', expand: true, onPressed: onOpenSettings),
            const SizedBox(height: 14),
            NgButton('Nanti saja', kind: BtnKind.secondary, expand: true, onPressed: () => Navigator.pop(context)),
          ],
        ),
      ),
    ),
  );
}
