// Tes simpan offline: trip yang ditandai offline punya salinan di HP dan tetap muncul
// walau Firestore tidak bisa dihubungi dan cache-nya kosong.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/offline_trips.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const uid = 'ujiOffline001';

AppState account() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: 'Uji Offline', handle: '@ujioffline');

Trip trip(String id, {bool offline = false}) => Trip(
  id: id,
  title: 'Trip $id',
  city: 'Medan',
  region: 'Sumatera Utara',
  start: DateTime(2026, 11, 20),
  cover: null,
  offline: offline,
  syncedAt: offline ? '09.41' : null,
  plan: [
    [Stop(start: '08.00', end: '09.00', name: 'Masjid Raya', cat: Category.budaya)],
  ],
);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    OfflineTrips.bytes.clear();
  });
  tearDown(TripStore.stop);

  test('ukuran ditulis dalam KB atau MB', () {
    expect(sizeLabel(2000), '2 KB');
    expect(sizeLabel(1536 * 1024), '1,5 MB');
  });

  test('hanya trip yang ditandai offline yang disalin ke HP', () async {
    final app = account();
    app.trips.addAll([trip('toba', offline: true), trip('jogja')]);
    await TripStore.start(app, uid, db: FakeFirebaseFirestore());
    await settle();
    final prefs = await SharedPreferences.getInstance();
    expect(OfflineTrips.read(prefs, uid).keys, ['toba']);
    expect(offlineSizeOf(app.trips.firstWhere((t) => t.id == 'toba')), endsWith('KB'));
    expect(offlineSizeOf(app.trips.firstWhere((t) => t.id == 'jogja')), isNull);
  });

  test('trip offline tetap muncul saat Firestore kosong (offline, cache dibersihkan)', () async {
    final first = account()..trips.add(trip('toba', offline: true));
    await TripStore.start(first, uid, db: FakeFirebaseFirestore());
    await settle();
    TripStore.stop();

    final again = account();
    expect(again.trips, isEmpty);
    await TripStore.start(again, uid, db: FakeFirebaseFirestore());
    final t = again.trips.single;
    expect(t.title, 'Trip toba');
    expect(t.plan.single.single.name, 'Masjid Raya');
    expect(t.offline, true);
  });

  test('versi di Firestore lebih diutamakan daripada salinan di HP', () async {
    final db = FakeFirebaseFirestore();
    final first = account()..trips.add(trip('toba', offline: true));
    await TripStore.start(first, uid, db: db);
    await settle();
    TripStore.stop();
    await db.collection('users').doc(uid).collection('trips').doc('toba').update({'title': 'Toba dari server'});

    final again = account();
    await TripStore.start(again, uid, db: db);
    expect(again.trips.single.title, 'Toba dari server');
  });

  test('mematikan simpan offline menghapus salinannya', () async {
    final app = account()..trips.add(trip('toba', offline: true));
    await TripStore.start(app, uid, db: FakeFirebaseFirestore());
    await settle();
    app.trips.single.offline = false;
    app.touch();
    await settle();
    final prefs = await SharedPreferences.getInstance();
    expect(OfflineTrips.read(prefs, uid), isEmpty);
    expect(prefs.getString('offlineTrips_$uid'), isNull);
  });

  test('setelah logout tidak ada lagi yang ditulis atas nama akun itu', () async {
    final db = FakeFirebaseFirestore();
    final app = account()..trips.add(trip('toba', offline: true));
    await TripStore.start(app, uid, db: db);
    await settle();
    app.logout();
    app.trips.single.title = 'Diubah setelah logout';
    app.touch();
    await settle();
    final doc = await db.collection('users').doc(uid).collection('trips').doc('toba').get();
    expect(doc.data()!['title'], 'Trip toba');
  });

  test('hapus akun menghapus salinan offline di HP', () async {
    final app = account()..trips.add(trip('toba', offline: true));
    await TripStore.start(app, uid, db: FakeFirebaseFirestore());
    await settle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('offlineTrips_$uid'), isNotNull);
    TripStore.stop();
    await OfflineTrips.forget(uid);
    expect(prefs.getString('offlineTrips_$uid'), isNull);
    expect(OfflineTrips.bytes, isEmpty);
  });

  test('saklar Pengaturan tersimpan dan terbaca lagi saat aplikasi dibuka ulang', () async {
    final prefs = await SharedPreferences.getInstance();
    final first = AppState(prefs, now: DateTime(2026, 11, 4), watchNetwork: false);
    expect(first.settings['remindEach'], true);
    first.setSetting('remindEach', false);
    first.setSetting('social', true);
    final reopened = AppState(prefs, now: DateTime(2026, 11, 4), watchNetwork: false);
    expect(reopened.settings['remindEach'], false);
    expect(reopened.settings['social'], true);
    expect(reopened.settings['payments'], true);
  });
}
