// Pemberitahuan di halaman Notifikasi saat akun ini tidak lagi punya akses ke trip atau tripnya dihapus pemiliknya.
// Kalimat "mengeluarkanmu" / "dihapus pemiliknya" hanya kalau pasti; ditolak (permission-denied) = kalimat netral.
// Dibuat di HP ini (jalur TripStore._drop/_gone), disimpan per akun di HP, tidak dobel, dan tidak menulis
// ke users/{uid}/notifications (koleksi itu dibuat backend).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/features/notifications/notifications_page.dart';
import 'package:ngikutaja/features/service/trip_notices.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_store_test.dart' show TripsDb, account, firestoreError, member, owner, settle, sharedTrip;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(TripStore.stop);

  Future<List<String>> serverNotifications(FakeFirebaseFirestore db) async =>
      (await db.collection('users/$member/notifications').get()).docs.map((d) => d.id).toList();

  test('muat ulang ditolak (tidak pasti dikeluarkan): entri netral belum dibaca, tersimpan di HP', () async {
    var denied = false;
    final db = TripsDb(read: (d) => denied ? Future.error(firestoreError('permission-denied')) : d.get());
    await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
    final app = account(member);
    await TripStore.start(app, member, db: db);
    await settle();

    denied = true;
    await app.reloadTrip(app.trips.single);
    await settle();

    expect(app.trips, isEmpty);
    final n = app.tripNotices.single;
    expect(n.kind, TripNotices.kindNoAccess, reason: 'permission-denied bisa dikeluarkan, keluar dari HP lain, atau dihapus');
    expect(n.actorName, 'Pemilik Uji');
    expect(n.actorId, owner);
    expect(n.text, 'Liburan bareng');
    expect(n.read, isFalse);
    expect(app.hasUnread, isTrue);
    expect(app.allActivity.map((a) => a.id), contains(n.id));
    expect(await serverNotifications(db), isEmpty, reason: 'users/{uid}/notifications hanya ditulis backend');

    // Dibuka ulang: masih ada, dibaca dari HP.
    TripStore.stop();
    final again = account(member);
    await TripStore.start(again, member, db: FakeFirebaseFirestore());
    expect(again.tripNotices.map((a) => a.id), [n.id]);
    expect(again.tripNotices.single.read, isFalse);
  });

  test('trip dihapus pemiliknya: entri "Trip ... dihapus pemiliknya"', () async {
    final db = FakeFirebaseFirestore();
    await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
    final app = account(member);
    await TripStore.start(app, member, db: db);
    await settle();

    await db.doc('trips/t1').delete();
    await app.reloadTrip(app.trips.single);

    expect(app.tripNotices.single.kind, 'trip_deleted');
    expect(app.tripNotices.single.text, 'Liburan bareng');
  });

  test('kejadian yang sama terdeteksi lagi saat start (salinan offline) tidak dobel', () async {
    var denied = false;
    final db = TripsDb(read: (d) => denied ? Future.error(firestoreError('permission-denied')) : d.get());
    await db.doc('trips/t1').set({...sharedTrip('Liburan bareng'), 'offline': true});
    final app = account(member);
    await TripStore.start(app, member, db: db);
    await settle();
    final prefs = await SharedPreferences.getInstance();
    final copy = prefs.getString('offlineTrips_$member');
    expect(copy, isNotNull);

    denied = true;
    await app.reloadTrip(app.trips.single);
    await settle();
    expect(app.tripNotices, hasLength(1));

    // Salinan offline lama masih ada (mis. tulisannya belum sempat selesai), lalu start lagi: server tidak
    // lagi mengembalikan trip ini.
    TripStore.stop();
    await prefs.setString('offlineTrips_$member', copy!);
    final removed = FakeFirebaseFirestore();
    await removed.doc('trips/t1').set({...sharedTrip('Liburan bareng'), 'memberIds': [owner], 'roles': {owner: 'owner'}});
    final again = account(member);
    await TripStore.start(again, member, db: removed);
    await settle();

    expect(again.trips, isEmpty);
    expect(again.tripNotices, hasLength(1), reason: 'id sama: trip dan version sama');
    expect(again.tripNotices.single.kind, TripNotices.kindNoAccess, reason: 'query tidak lagi mengembalikan trip: tidak pasti');
  });

  test('dikeluarkan lagi setelah diundang ulang (version lain) tercatat lagi', () {
    final at = DateTime(2026, 12, 14, 10);
    final one = TripNotices.add([], tripId: 't1', version: 3, title: 'T', kind: TripNotices.kindNoAccess, ownerId: owner, ownerName: 'P', at: at)!;
    expect(TripNotices.add(one, tripId: 't1', version: 3, title: 'T', kind: TripNotices.kindDeleted, ownerId: owner, ownerName: 'P', at: at), isNull);
    expect(TripNotices.add(one, tripId: 't1', version: 6, title: 'T', kind: TripNotices.kindNoAccess, ownerId: owner, ownerName: 'P', at: at), hasLength(2));
  });

  test('halaman Notifikasi dibuka: ditandai dibaca dan tersimpan', () async {
    final db = FakeFirebaseFirestore();
    await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
    final app = account(member);
    await TripStore.start(app, member, db: db);
    await settle();
    await db.doc('trips/t1').delete();
    await app.reloadTrip(app.trips.single);

    app.markActivityRead();
    await settle();
    expect(app.hasUnread, isFalse);
    final stored = TripNotices.read(await SharedPreferences.getInstance(), member);
    expect(stored.single.read, isTrue);
  });

  testWidgets('baris di halaman Notifikasi seperti notifikasi follow: netral, dihapus, dan dikeluarkan (pasti)', (tester) async {
    final app = AppState(null, now: DateTime(2026, 12, 14, 9), watchNetwork: false)
      ..onboarded = true
      ..signInExternal(uid: member, name: 'Anggota', handle: '@anggota');
    app.applyTripNotices(member, [
      ...TripNotices.add([], tripId: 't1', version: 3, title: 'Toba', kind: TripNotices.kindNoAccess, ownerId: owner, ownerName: 'Pemilik Uji', at: DateTime.now())!,
      ...TripNotices.add([], tripId: 't2', version: 1, title: 'Bali', kind: TripNotices.kindDeleted, ownerId: owner, ownerName: 'Pemilik Uji', at: DateTime.now())!,
      // Dari backend (pasti): kalimat "mengeluarkanmu".
      ...TripNotices.add([], tripId: 't3', version: 2, title: 'Medan', kind: TripNotices.kindRemoved, ownerId: owner, ownerName: 'Pemilik Uji', at: DateTime.now())!,
    ]);
    await tester.pumpWidget(AppScope(state: app, child: MaterialApp(theme: buildTheme(), home: const NotificationsPage())));
    await tester.pump();

    expect(find.textContaining('Kamu tidak lagi punya akses ke trip "Toba".', findRichText: true), findsOneWidget);
    expect(find.textContaining('mengeluarkanmu dari trip "Toba"', findRichText: true), findsNothing);
    expect(find.textContaining('Pemilik Uji mengeluarkanmu dari trip "Medan"', findRichText: true), findsOneWidget);
    expect(find.textContaining('Trip "Bali" dihapus pemiliknya', findRichText: true), findsOneWidget);
    expect(find.text('Hari ini'), findsOneWidget);
  });
}
