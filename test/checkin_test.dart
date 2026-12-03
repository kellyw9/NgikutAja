// Tes check-in GPS: titik tempat tersimpan, pemilih lokasi, dan halaman check-in dengan posisi palsu.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/create/add_stop_page.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/service/location_service.dart';
import 'package:ngikutaja/features/travel/checkin_page.dart';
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

Future<AppState> pumpCheckin(WidgetTester tester, Trip t) async {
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
      child: MaterialApp(theme: buildTheme(), home: CheckinPage(trip: t, day: 0, i: 0)),
    ),
  );
  await tester.pump();
  return app;
}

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
}
