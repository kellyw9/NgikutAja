// Hapus draft, hapus trip (pribadi dan bersama), serahkan lalu keluar, dan pemberitahuan "dihapus pemiliknya"
// untuk anggota lain.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/features/service/offline_trips.dart';
import 'package:ngikutaja/features/service/reminder_service.dart';
import 'package:ngikutaja/features/service/trip_notices.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:ngikutaja/features/shell/home_shell.dart' show tripsTab;
import 'package:ngikutaja/features/trips/trip_detail_page.dart';
import 'package:ngikutaja/features/trips/trips_page.dart';
import 'package:ngikutaja/widgets/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_store_test.dart' show TripsDb, account, member, owner, privateTrip, settle, sharedTrip;

/// Catatan split, centang packing pemilik, dan undangan pending dari pemilik untuk trip [id].
Future<void> seedExtras(FakeFirebaseFirestore db, String id) async {
  await db.doc('trips/$id/expenses/e1').set({'name': 'Makan', 'amount': 50000});
  await db.doc('trips/$id/settlements/s1').set({'from': member, 'to': owner, 'amount': 25000});
  await db.doc('trips/$id/guests/g1').set({'name': 'Tamu'});
  await db.doc('trips/$id/splitMeta/legacy').set({'ids': <String>[], 'settled': true});
  await db.doc('trips/$id/packChecks/$owner').set({'ids': ['p1']});
  await db.doc('invites/${id}_calon').set({'tripId': id, 'fromUid': owner, 'toUid': 'calon', 'status': 'pending'});
}

Future<bool> exists(FakeFirebaseFirestore db, String path) async => (await db.doc(path).get()).exists;

const subPaths = ['expenses/e1', 'settlements/s1', 'guests/g1', 'splitMeta/legacy', 'packChecks/$owner'];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(TripStore.stop);

  test('hapus draft: dokumen users/{uid}/drafts ikut terhapus', () async {
    final db = FakeFirebaseFirestore();
    final app = account(owner);
    await TripStore.start(app, owner, db: db);
    await settle();
    final d = app.newDraft()..title = 'Draft Toba';
    app.saveDraft(d);
    await settle();
    expect(await exists(db, 'users/$owner/drafts/${d.id}'), isTrue);

    app.deleteDraft(d);
    await settle();

    expect(app.drafts, isEmpty);
    expect(await exists(db, 'users/$owner/drafts/${d.id}'), isFalse);
  });

  group('Pemilik menghapus trip', () {
    test('trip pribadi: dokumen, split, centang, undangan, salinan offline, dan pengingat hilang; angka diadopsi tetap', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('itineraries/src1').set({'title': 'Asal', 'creatorId': 'kreator', 'adopted': 5});
      await db.doc('trips/t1').set({...privateTrip('Liburan sendiri'), 'fromId': 'src1', 'offline': true});
      await seedExtras(db, 't1');
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();
      final prefs = await SharedPreferences.getInstance();
      expect(OfflineTrips.read(prefs, owner).keys, ['t1']);
      expect(remindersFor(app.trips, now: DateTime(2026, 12, 1)), isNotEmpty);

      await app.deleteTrip(app.trips.single);
      await settle();

      expect(app.trips, isEmpty);
      expect(await exists(db, 'trips/t1'), isFalse);
      for (final p in subPaths) {
        expect(await exists(db, 'trips/t1/$p'), isFalse, reason: p);
      }
      expect(await exists(db, 'invites/t1_calon'), isFalse, reason: 'undangan yang belum dijawab ikut dihapus');
      expect(OfflineTrips.read(prefs, owner), isEmpty, reason: 'salinan offline ikut hilang');
      expect(remindersFor(app.trips, now: DateTime(2026, 12, 1)), isEmpty, reason: 'pengingat lokal ikut hilang');
      expect((await db.doc('itineraries/src1').get()).data()!['adopted'], 5, reason: 'angka diadopsi tidak berkurang');
    });

    test('trip bersama, hapus untuk semua anggota: yang bisa dihapus pemilik hilang; centang anggota lain tertinggal', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
      await seedExtras(db, 't1');
      await db.doc('trips/t1/packChecks/$member').set({'ids': ['p2']});
      // Undangan dari pemilik sebelumnya (trip pernah dipindahkan): rules hanya mengizinkan pengirim/penerimanya.
      await db.doc('invites/t1_lama').set({'tripId': 't1', 'fromUid': 'pemilikLama', 'toUid': 'lama', 'status': 'pending'});
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();

      await app.deleteTrip(app.trips.single);
      await settle();

      expect(app.trips, isEmpty);
      expect(await exists(db, 'trips/t1'), isFalse);
      for (final p in subPaths) {
        expect(await exists(db, 'trips/t1/$p'), isFalse, reason: p);
      }
      expect(await exists(db, 'invites/t1_calon'), isFalse);
      expect(await exists(db, 'trips/t1/packChecks/$member'), isTrue, reason: 'rules: centang hanya dihapus pemiliknya');
      expect(await exists(db, 'invites/t1_lama'), isTrue, reason: 'rules: undangan hanya dihapus pengirim/penerimanya');
    });

    test('trip bersama butuh koneksi: offline ditolak, tidak ada yang terhapus', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();
      app.setOnline(false);

      await expectLater(app.deleteTrip(app.trips.single), throwsA(isA<OfflineException>()));
      expect(app.trips, hasLength(1));
      expect(await exists(db, 'trips/t1'), isTrue);
    });

    test('editor atau viewer tidak bisa menghapus trip', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
      final app = account(member);
      await TripStore.start(app, member, db: db);
      await settle();

      await expectLater(app.deleteTrip(app.trips.single), throwsStateError);
      expect(app.trips, hasLength(1));
      expect(await exists(db, 'trips/t1'), isTrue);
    });

    test('perubahan yang menyusul saat menghapus tidak membuat trip muncul lagi di server', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(privateTrip('Liburan sendiri'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();
      final t = app.trips.single;

      final deleting = app.deleteTrip(t);
      app.updateTrip(t, () => t.title = 'Diubah');
      await deleting;
      await settle();

      expect(await exists(db, 'trips/t1'), isFalse);
      expect(app.trips, isEmpty);
    });

    test('serahkan ke anggota lalu keluar: anggota jadi pemilik, akun ini keluar, trip tetap ada', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'viewer'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();
      final t = app.trips.single;
      expect(app.heirsOf(t).map((m) => m.uid), [member]);

      await app.handOverAndLeave(t, app.heirsOf(t).single);
      await settle();

      final d = (await db.doc('trips/t1').get()).data()!;
      expect(d['ownerId'], member);
      expect(d['memberIds'], [member]);
      expect((d['roles'] as Map).keys, [member]);
      expect(app.trips, isEmpty);
    });
  });

  group('Anggota lain: trip dihapus pemiliknya', () {
    test('tanpa salinan offline: saat start muncul pemberitahuan "dihapus pemiliknya"', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final first = account(member);
      await TripStore.start(first, member, db: db);
      await settle();
      TripStore.stop();

      await db.doc('trips/t1').delete(); // pemilik menghapus untuk semua anggota
      final again = account(member);
      await TripStore.start(again, member, db: db);
      await settle();

      expect(again.trips, isEmpty);
      final n = again.tripNotices.single;
      expect(n.kind, TripNotices.kindDeleted);
      expect(n.text, 'Liburan bareng');
      expect(n.actorName, 'Pemilik Uji');

      // Start berikutnya tidak memberi tahu lagi.
      TripStore.stop();
      final third = account(member);
      await TripStore.start(third, member, db: db);
      await settle();
      expect(third.tripNotices, hasLength(1));
    });

    test('dengan salinan offline: pemberitahuan "dihapus pemiliknya", bukan kalimat netral', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({...sharedTrip('Liburan bareng'), 'offline': true});
      final first = account(member);
      await TripStore.start(first, member, db: db);
      await settle();
      TripStore.stop();

      await db.doc('trips/t1').delete();
      final again = account(member);
      await TripStore.start(again, member, db: db);
      await settle();

      expect(again.trips, isEmpty);
      expect(again.tripNotices.single.kind, TripNotices.kindDeleted);
      expect(OfflineTrips.read(await SharedPreferences.getInstance(), member), isEmpty);
    });

    test('dikeluarkan (dokumen masih ada): kalimat netral', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final first = account(member);
      await TripStore.start(first, member, db: db);
      await settle();
      TripStore.stop();

      await db.doc('trips/t1').update({'memberIds': [owner], 'roles': {owner: 'owner'}});
      final again = account(member);
      await TripStore.start(again, member, db: db);
      await settle();

      expect(again.tripNotices.single.kind, TripNotices.kindNoAccess);
    });

    test('daftar trip dari cache: belum diberi tahu, diperiksa lagi saat start berikutnya', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final first = account(member);
      await TripStore.start(first, member, db: db);
      await settle();
      TripStore.stop();

      final cached = TripsDb(list: (q) => q.get(const GetOptions(source: Source.cache)));
      final offline = account(member);
      await TripStore.start(offline, member, db: cached);
      await settle();
      expect(offline.tripNotices, isEmpty, reason: 'belum pasti');
      TripStore.stop();

      await db.doc('trips/t1').delete();
      final again = account(member);
      await TripStore.start(again, member, db: db);
      await settle();
      expect(again.tripNotices.single.kind, TripNotices.kindDeleted);
    });
  });

  group('Tampilan', () {
    Future<void> phone(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    Widget host(AppState s, Widget home) => AppScope(state: s, child: MaterialApp(theme: buildTheme(), home: home));

    AppState state() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
      ..onboarded = true
      ..signInExternal(uid: 'sayaUji001', name: 'Saya Uji', handle: '@saya');

    Trip trip(String id, {required DateTime start, List<Member>? members, String? ownerId}) => Trip(
      id: id,
      title: 'Trip $id',
      city: 'Medan',
      region: 'Medan, Sumatera Utara',
      start: start,
      cover: null,
      plan: [[], [], []],
      dayTitles: ['', '', ''],
      ownerId: ownerId ?? 'sayaUji001',
      members: members ?? [Member(name: 'Saya Uji', handle: '@saya', role: MemberRole.owner, tint: 0, uid: 'sayaUji001')],
    );

    List<Member> bersama(MemberRole myRole) => [
      Member(name: 'Pemilik Lain', handle: '@lain', role: MemberRole.owner, tint: 1, uid: myRole == MemberRole.owner ? 'sayaUji001' : 'lainUji002'),
      Member(name: myRole == MemberRole.owner ? 'Dinda Anggota' : 'Saya Uji', handle: '@x', role: myRole == MemberRole.owner ? MemberRole.editor : myRole, tint: 2, uid: myRole == MemberRole.owner ? 'dindaUji003' : 'sayaUji001'),
    ];

    testWidgets('kartu draft: menu "Hapus draft" dengan konfirmasi menghapus draft', (tester) async {
      await phone(tester);
      final s = state();
      final d = s.newDraft()..title = 'Draft Toba';
      s.saveDraft(d);
      tripsTab.value = TripStatus.draft;
      await tester.pumpWidget(host(s, const Scaffold(body: TripsPage())));

      await tester.tap(find.byTooltip('Menu draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus draft'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus draft "Draft Toba"?'), findsOneWidget);
      await tester.tap(find.text('Hapus draft').last);
      await tester.pumpAndSettle();

      expect(s.drafts, isEmpty);
      expect(find.text('Belum ada draft'), findsOneWidget);
    });

    testWidgets('halaman draft: tombol "Hapus draft" di app bar menghapus draft dan menutup halaman tanpa dialog simpan', (tester) async {
      await phone(tester);
      final s = state();
      final d = s.newDraft()..title = 'Draft Toba';
      s.saveDraft(d);
      await tester.pumpWidget(host(
        s,
        Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => CreateItineraryPage(draft: d))),
            child: const Text('buka draft'),
          ),
        ),
      ));
      await tester.tap(find.text('buka draft'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Hapus draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus draft'));
      await tester.pumpAndSettle();

      expect(s.drafts, isEmpty);
      expect(find.byType(CreateItineraryPage), findsNothing);
      expect(find.text('Simpan perubahan draft?'), findsNothing);
      expect(find.text('buka draft'), findsOneWidget);
    });

    testWidgets('trip pribadi yang sedang berjalan: peringatan catatan perjalanan ikut hilang, lalu terhapus', (tester) async {
      // Lebih lebar: baris "Hari 2 dari 3 ... tempat" di kartu terlalu panjang dengan font uji Ahem.
      tester.view.physicalSize = const Size(430 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final s = state();
      s.trips.add(trip('jalan', start: DateTime(2026, 11, 3)));
      tripsTab.value = TripStatus.berjalan;
      await tester.pumpWidget(host(s, const Scaffold(body: TripsPage())));

      await tester.tap(find.byTooltip('Menu trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus trip'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Check-in, foto, jurnal, split budget, dan packing list ikut terhapus'), findsOneWidget);
      await tester.tap(find.text('Hapus trip').last);
      await tester.pumpAndSettle();

      expect(s.trips, isEmpty);
    });

    testWidgets('trip bersama milik akun ini: dua pilihan, konfirmasi menyebut jumlah anggota', (tester) async {
      await phone(tester);
      final s = state();
      final t = trip('bareng', start: DateTime(2026, 12, 12), members: bersama(MemberRole.owner));
      s.trips.add(t);
      tripsTab.value = TripStatus.diadopsi;
      await tester.pumpWidget(host(s, const Scaffold(body: TripsPage())));

      await tester.tap(find.byTooltip('Menu trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus trip'));
      await tester.pumpAndSettle();
      expect(find.text('Serahkan ke anggota lalu keluar'), findsOneWidget);
      await tester.tap(find.text('Hapus untuk semua anggota'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus trip untuk 1 anggota lain?'), findsOneWidget);
      await tester.tap(find.text('Ya, hapus untuk 2 orang'));
      await tester.pumpAndSettle();

      expect(s.trips, isEmpty);
    });

    testWidgets('trip bersama: serahkan ke anggota lalu keluar', (tester) async {
      await phone(tester);
      final s = state();
      final t = trip('bareng', start: DateTime(2026, 12, 12), members: bersama(MemberRole.owner));
      s.trips.add(t);
      tripsTab.value = TripStatus.diadopsi;
      await tester.pumpWidget(host(s, const Scaffold(body: TripsPage())));

      await tester.tap(find.byTooltip('Menu trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Serahkan ke anggota lalu keluar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dinda Anggota'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Serahkan dan keluar'));
      await tester.pumpAndSettle();

      expect(s.trips, isEmpty);
      expect(t.ownerId, 'dindaUji003');
    });

    testWidgets('viewer: menu kartu dan detail trip hanya "Keluar dari trip", tanpa "Hapus trip"', (tester) async {
      await phone(tester);
      final s = state();
      // Berangkat besok: teks hitung mundur pendek (font uji Ahem lebar).
      final t = trip('lihat', start: DateTime(2026, 11, 5), ownerId: 'lainUji002', members: bersama(MemberRole.viewer));
      s.trips.add(t);
      tripsTab.value = TripStatus.diadopsi;
      await tester.pumpWidget(host(s, const Scaffold(body: TripsPage())));

      await tester.tap(find.byTooltip('Menu trip'));
      await tester.pumpAndSettle();
      expect(find.text('Keluar dari trip'), findsOneWidget);
      expect(find.text('Hapus trip'), findsNothing);
      await tester.tapAt(const Offset(20, 20)); // tutup lembar menu
      await tester.pumpAndSettle();

      await tester.pumpWidget(host(s, TripDetailPage(trip: t)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu trip'));
      await tester.pumpAndSettle();
      expect(find.text('Keluar dari trip'), findsOneWidget);
      expect(find.text('Hapus trip'), findsNothing);
    });

    testWidgets('detail trip milik sendiri: menu berisi "Hapus trip"', (tester) async {
      await phone(tester);
      final s = state();
      final t = trip('punyaku', start: DateTime(2026, 11, 5));
      s.trips.add(t);
      await tester.pumpWidget(host(s, TripDetailPage(trip: t)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu trip'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus trip'), findsOneWidget);
      expect(find.text('Keluar dari trip'), findsNothing);
    });
  });
}
