// Tes check-in GPS: titik tempat tersimpan, pemilih lokasi, dan halaman check-in dengan posisi palsu.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/widgets/motion.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/create/add_stop_page.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/data/services.dart';
import 'package:ngikutaja/features/service/location_service.dart';
import 'package:ngikutaja/features/travel/checkin_history_page.dart';
import 'package:ngikutaja/features/travel/checkin_page.dart';
import 'package:ngikutaja/features/travel/travel_mode_page.dart';
import 'package:ngikutaja/features/trips/trip_forms.dart';
import 'package:ngikutaja/widgets/basics.dart';
import 'package:ngikutaja/widgets/feedback.dart';

/// Titik tempat uji (Medan).
const lat = 3.5952, lng = 98.6722;

class FakeLocation implements LocationSource {
  FakeLocation(this.fix);
  LocFix fix;
  int calls = 0;
  bool openedSettings = false;

  @override
  Future<LocFix> current() async {
    calls++;
    return fix;
  }

  @override
  Future<void> openAppSettings() async => openedSettings = true;

  @override
  Future<void> openLocationSettings() async => openedSettings = true;
}

Trip tripWith(Stop s) => Trip(
  id: 'gps',
  title: 'Trip GPS',
  city: 'Medan',
  region: 'Sumatera Utara',
  start: DateTime(2026, 11, 4),
  cover: null,
  plan: [
    [s],
  ],
);

Stop place({bool point = true}) =>
    Stop(start: '10.00', end: '11.00', name: 'Masjid Raya', cat: Category.budaya, lat: point ? lat : null, lng: point ? lng : null);

Future<AppState> pumpPage(WidgetTester tester, Trip t, Widget page) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final app = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
    ..onboarded = true
    ..loggedIn = true;
  app.trips.add(t);
  await tester.pumpWidget(
    AppScope(
      state: app,
      child: MaterialApp(theme: buildTheme(), home: page),
    ),
  );
  await tester.pump();
  return app;
}

Future<AppState> pumpCheckin(WidgetTester tester, Trip t) => pumpPage(tester, t, CheckinPage(trip: t, day: 0, i: 0));

NgButton button(WidgetTester tester, String label) => tester.widget<NgButton>(find.widgetWithText(NgButton, label));

void main() {
  tearDown(() => locationSource = GeoLocationSource());

  group('Titik tempat', () {
    test('lat dan lng ikut tersimpan ke Firestore, ikut disalin saat adopsi', () {
      final s = place();
      final back = stopFromMap(stopToMap(s));
      expect((back.lat, back.lng), (lat, lng));
      expect(s.copy().hasPoint, true);
      final old = stopFromMap({'name': 'Tempat lama', 'start': '08.00', 'end': '09.00'});
      expect(old.hasPoint, false);
      expect(stopToMap(old).containsKey('lat'), false);
    });
  });

  group('Halaman check-in', () {
    testWidgets('dalam radius 100 m: check-in tercatat', (tester) async {
      locationSource = FakeLocation(const LocFix.ok(lat + 0.00036, lng, accuracy: 8));
      final t = tripWith(place());
      await pumpCheckin(tester, t);
      expect(find.text('Kamu sudah di lokasi'), findsOneWidget);
      expect(find.textContaining('Posisimu 40 m dari titik Masjid Raya'), findsOneWidget);
      await tester.tap(find.widgetWithText(NgButton, 'Check-in sekarang'));
      await tester.pump();
      expect(t.isChecked(0, 0), true);
      expect(find.textContaining('Check-in berhasil'), findsOneWidget);
    });

    testWidgets('di luar radius: tombol mati, bisa cek lagi', (tester) async {
      final fake = FakeLocation(const LocFix.ok(lat + 0.011, lng, accuracy: 120));
      locationSource = fake;
      final t = tripWith(place());
      await pumpCheckin(tester, t);
      expect(find.text('Masih jauh dari lokasi'), findsOneWidget);
      expect(find.textContaining('1,2 km'), findsOneWidget);
      expect(find.textContaining('Sinyal GPS kurang teliti'), findsOneWidget);
      expect(button(tester, 'Check-in sekarang').onPressed, isNull);

      fake.fix = const LocFix.ok(lat, lng + 0.0003, accuracy: 6);
      await tester.tap(find.text('Cek lagi'));
      await tester.pump();
      expect(fake.calls, 2);
      expect(find.text('Kamu sudah di lokasi'), findsOneWidget);
      expect(button(tester, 'Check-in sekarang').onPressed, isNotNull);
    });

    testWidgets('tempat tanpa titik: check-in manual, GPS tidak dibaca', (tester) async {
      final fake = FakeLocation(const LocFix(LocStatus.error));
      locationSource = fake;
      final t = tripWith(place(point: false));
      await pumpCheckin(tester, t);
      expect(fake.calls, 0);
      expect(find.text('Check-in tanpa GPS'), findsWidgets);
      await tester.tap(find.widgetWithText(NgButton, 'Check-in tanpa GPS'));
      await tester.pump();
      expect(t.isChecked(0, 0), true);
      // Banner berhasil memakai centang yang tergambar, lalu tombol kembali ke Travel Mode.
      await tester.pumpAndSettle();
      expect(find.textContaining('Check-in berhasil pukul'), findsOneWidget);
      expect(find.byType(DrawnCheck), findsOneWidget);
      expect(find.text('Kembali ke Travel Mode'), findsOneWidget);
    });

    testWidgets('izin diblokir: buka halaman izin, lalu pengaturan HP', (tester) async {
      final fake = FakeLocation(const LocFix(LocStatus.deniedForever));
      locationSource = fake;
      await pumpCheckin(tester, tripWith(place()));
      expect(find.text('Izin lokasi diblokir'), findsOneWidget);
      expect(button(tester, 'Check-in sekarang').onPressed, isNull);
      await tester.tap(find.text('Cara mengaktifkan'));
      await tester.pumpAndSettle();
      expect(find.text('Izin lokasi dibutuhkan'), findsOneWidget);
      await tester.tap(find.widgetWithText(NgButton, 'Buka pengaturan HP'));
      expect(fake.openedSettings, true);
    });

    testWidgets('lokasi HP mati', (tester) async {
      locationSource = FakeLocation(const LocFix(LocStatus.serviceOff));
      await pumpCheckin(tester, tripWith(place()));
      expect(find.text('Lokasi HP mati'), findsOneWidget);
      expect(find.byType(NgBanner), findsOneWidget);
    });
  });

  group('Pilih titik di peta', () {
    testWidgets('pakai lokasi saya lalu pilih: titik dikembalikan ke form', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      locationSource = FakeLocation(const LocFix.ok(lat, lng));
      final app = AppState(null, now: DateTime(2026, 11, 4), watchNetwork: false);
      PickedPoint? result;
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            theme: buildTheme(),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await Navigator.push<PickedPoint>(
                  context,
                  MaterialPageRoute(builder: (_) => const PickLocationPage(query: 'Masjid Raya', city: 'Medan')),
                ),
                child: const Text('buka'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await tester.pumpAndSettle();
      expect(button(tester, 'Pilih lokasi ini').onPressed, isNull);

      await tester.tap(find.bySemanticsLabel('Pakai lokasi saya sekarang'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Titik 3.59520, 98.67220'), findsOneWidget);
      await tester.tap(find.widgetWithText(NgButton, 'Pilih lokasi ini'));
      await tester.pumpAndSettle();
      expect(result, (address: 'Masjid Raya, Medan', lat: lat, lng: lng));
    });
  });
  group('Riwayat, navigasi, dan peta tempat', () {
    Trip twoDays() {
      final t = tripWith(place());
      t.plan.add([Stop(start: '09.00', end: '10.00', name: 'Istana Maimun', cat: Category.budaya)]);
      t.checkins['0-0'] = '10.05';
      t.checkins['1-0'] = '09.12';
      return t;
    }

    testWidgets('riwayat check-in semua hari, dibuka dari halaman check-in', (tester) async {
      locationSource = FakeLocation(const LocFix.ok(lat, lng));
      final t = twoDays();
      await pumpPage(tester, t, CheckinPage(trip: t, day: 1, i: 0));
      await tester.tap(find.text('Semua hari'));
      await tester.pumpAndSettle();
      expect(find.text('2 dari 2 tempat sudah di-check-in.'), findsOneWidget);
      expect(find.text('Hari 1, Rabu 4 Nov'), findsOneWidget);
      expect(find.text('Hari 2, Kamis 5 Nov'), findsOneWidget);
      expect(find.text('Check-in pukul 09.12'), findsOneWidget);
    });

    testWidgets('riwayat kosong', (tester) async {
      final t = tripWith(place());
      await pumpPage(tester, t, CheckinHistoryPage(trip: t));
      expect(find.text('Belum ada check-in'), findsOneWidget);
    });

    testWidgets('navigasi memakai titik tempat dan jarak dari posisi HP', (tester) async {
      locationSource = FakeLocation(const LocFix.ok(lat + 0.00036, lng));
      final t = tripWith(place());
      await pumpPage(tester, t, NavigationPage(trip: t, day: 0, i: 0));
      await tester.pump();
      expect(find.text('Jarak garis lurus'), findsOneWidget);
      expect(find.text('40 m'), findsOneWidget);
    });

    testWidgets('detail tempat menampilkan peta kalau ada titik', (tester) async {
      final t = tripWith(place());
      await pumpPage(tester, t, TravelStopPage(trip: t, day: 0, i: 0));
      expect(find.text('Lokasi'), findsOneWidget);
      final noPoint = tripWith(place(point: false));
      await pumpPage(tester, noPoint, TravelStopPage(trip: noPoint, day: 0, i: 0));
      expect(find.text('Lokasi'), findsNothing);
    });

    test('Google Maps memakai titik kalau ada, nama tempat kalau tidak', () {
      expect(mapsUrl('Masjid Raya, Medan', directions: true, lat: lat, lng: lng), 'https://www.google.com/maps/dir/?api=1&destination=3.5952,98.6722');
      expect(mapsUrl('Masjid Raya, Medan'), 'https://www.google.com/maps/search/?api=1&query=Masjid%20Raya%2C%20Medan');
    });

    testWidgets('form ubah trip: titik dipilih di peta ikut tersimpan', (tester) async {
      locationSource = FakeLocation(const LocFix.ok(lat, lng));
      final t = tripWith(place(point: false));
      StopEditResult? result;
      await pumpPage(
        tester,
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.push<StopEditResult>(
              context,
              MaterialPageRoute(builder: (_) => EditStopPage(stop: t.plan[0][0].copy(), dayLabel: 'Hari 1', city: 'Medan')),
            ),
            child: const Text('buka'),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await tester.pumpAndSettle();
      expect(find.text('Tanpa titik, check-in di tempat ini tidak dicek GPS.'), findsOneWidget);
      await tester.ensureVisible(find.text('Pilih titik di peta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih titik di peta'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Pakai lokasi saya sekarang'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NgButton, 'Pilih lokasi ini'));
      await tester.pumpAndSettle();
      expect(find.text('Masjid Raya, Medan'), findsOneWidget);
      await tester.tap(find.widgetWithText(NgButton, 'Simpan perubahan'));
      await tester.pumpAndSettle();
      expect((result!.stop!.lat, result!.stop!.lng, result!.stop!.address), (lat, lng, 'Masjid Raya, Medan'));
    });
  });
}
