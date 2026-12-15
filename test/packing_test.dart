// Packing list per anggota: pemilik/editor mengatur barang, semua anggota mencentang, centangnya pribadi.
import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/extras/packing_page.dart';
import 'package:ngikutaja/features/service/reminder_service.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const owner = 'pemilikPack01';
const member = 'anggotaPack02';

AppState account(String uid) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: 'Uji $uid', handle: '@$uid');

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

/// Dokumen trips/{id} format lama: barang tanpa id, centang 'done' satu untuk semua.
Map<String, dynamic> tripDoc({String memberRole = 'viewer', List<Map<String, Object>>? items}) => {
  'title': 'Toba',
  'city': 'Toba',
  'region': 'Sumatera Utara',
  'start': DateTime(2026, 12, 12).millisecondsSinceEpoch,
  'cover': null,
  'coverData': null,
  'fromId': null,
  'desc': '',
  'dayTitles': ['Hari 1'],
  'plan': [
    {'stops': <Object>[]},
  ],
  'expenses': <Object>[],
  'packing': [
    {
      'name': 'Pakaian',
      'items':
          items ??
          [
            {'name': 'Kaos kaki', 'done': true},
            {'name': 'Jaket', 'done': false},
            {'name': 'Kaos kaki', 'done': false}, // nama kembar tetap dapat id berbeda
          ],
    },
  ],
  'checkins': <String, String>{},
  'photos': <Object>[],
  'journal': <String, Object>{},
  'story': '',
  'settled': <String>[],
  'offline': false,
  'offlineSize': 0,
  'syncedAt': null,
  'remindDayBefore': true,
  'remindEach': true,
  'remindOffset': 30,
  'ownerId': owner,
  'memberIds': [owner, member],
  'roles': {owner: 'owner', member: memberRole},
  'memberInfo': {
    owner: {'name': 'Pemilik', 'handle': '@pemilik', 'tint': 0, 'joined': null},
    member: {'name': 'Anggota', 'handle': '@anggota', 'tint': 1, 'joined': '4 Des 2026'},
  },
  'legacyMembers': <Object>[],
  'version': 3,
};

Trip localTrip({MemberRole role = MemberRole.viewer}) => Trip(
  id: 't1',
  title: 'Toba',
  city: 'Toba',
  region: 'Sumatera Utara',
  start: DateTime(2026, 11, 5),
  cover: null,
  plan: [[]],
  ownerId: owner,
  members: [
    Member(name: 'Pemilik', handle: '@pemilik', role: MemberRole.owner, tint: 0, uid: owner),
    Member(name: 'Anggota', handle: '@anggota', role: role, tint: 1, uid: member),
  ],
  packing: [
    PackGroup('Pakaian', [PackItem('Kaos kaki'), PackItem('Jaket')]),
  ],
);

Future<void> pump(WidgetTester tester, AppState s, Trip t) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(), home: PackingPage(trip: t))));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(TripStore.stop);

  group('Layar packing list', () {
    testWidgets('viewer bisa mencentang miliknya, tapi tidak bisa menambah atau mengubah barang', (tester) async {
      final app = account(member);
      final t = localTrip();
      app.trips.add(t);
      expect(app.canEdit(t), isFalse);
      await pump(tester, app, t);

      expect(find.text('0 dari 2 barang siap'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.bySemanticsLabel('Ubah Kaos kaki'), findsNothing);

      await tester.tap(find.text('Kaos kaki'));
      await tester.pump();
      expect(t.isPacked(t.packing.first.items.first), isTrue);
      expect(find.text('1 dari 2 barang siap'), findsOneWidget);
      expect(t.version, 0, reason: 'centang bukan isi trip');
    });

    testWidgets('editor menambah barang ke grup baru, centangnya tetap pribadi', (tester) async {
      final app = account(member);
      final t = localTrip(role: MemberRole.editor);
      app.trips.add(t);
      await pump(tester, app, t);

      await tester.tap(find.text('Masuk ke grup: Lainnya'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Mis. Perlengkapan mandi'), 'Mandi');
      await tester.tap(find.text('Pakai grup baru'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Tambah barang bawaan...'), 'Sabun');
      await tester.tap(find.bySemanticsLabel('Tambahkan barang'));
      await tester.pump();

      expect(t.packing.map((g) => g.name), ['Pakaian', 'Mandi']);
      expect(t.packing.last.items.single.name, 'Sabun');
      expect(t.packChecked, isEmpty);
    });
  });

  group('Centang pribadi', () {
    test('id barang tetap saat diganti nama dan diurutkan ulang; centang ikut id', () {
      final app = account(member);
      final t = localTrip();
      app.trips.add(t);
      final kaos = t.packing.first.items.first;
      app.togglePacked(t, kaos);
      kaos.name = 'Kaos kaki wol';
      t.packing.first.items.insert(0, t.packing.first.items.removeLast());
      expect(t.isPacked(kaos), isTrue);
      expect(t.packedCount, 1);
      // Barang yang dihapus tidak lagi dihitung, walau id-nya masih tercatat.
      t.packing.first.items.remove(kaos);
      expect((t.packedCount, t.packCount), (0, 1));
    });

    test('barang lama tanpa id mendapat id yang sama di setiap HP', () {
      final a = [legacyPackId('Pakaian', 'Kaos kaki', 0), legacyPackId('Pakaian', 'Kaos kaki', 1)];
      final b = [legacyPackId('Pakaian', 'Kaos kaki', 0), legacyPackId('Pakaian', 'Kaos kaki', 1)];
      expect(a, b);
      expect(a.toSet().length, 2);
      expect(legacyPackId('Dokumen', 'Kaos kaki', 0), isNot(a.first));
    });

    test('A mencentang kaos kaki, B tidak ikut tercentang; trip tidak naik version', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(tripDoc());

      // Pemilik: centang format lama dipindah sekali ke packChecks/{pemilik}.
      final a = account(owner);
      await TripStore.start(a, owner, db: db);
      await settle();
      final ta = a.trips.single;
      final kaos = ta.packing.single.items.first;
      expect(ta.isPacked(kaos), isTrue);
      expect(((await db.doc('trips/t1/packChecks/$owner').get()).data()!['ids'] as List), [kaos.id]);
      TripStore.stop();

      // Anggota (viewer) di HP lain: id barang sama, tapi tidak ada yang tercentang.
      final b = account(member);
      await TripStore.start(b, member, db: db);
      await settle();
      final tb = b.trips.single;
      expect(tb.packing.single.items.map((i) => i.id), ta.packing.single.items.map((i) => i.id));
      expect(tb.packedCount, 0);

      final version = (await db.doc('trips/t1').get()).data()!['version'];
      b.togglePacked(tb, tb.packing.single.items[1]); // Jaket
      await settle();
      expect(((await db.doc('trips/t1/packChecks/$member').get()).data()!['ids'] as List), [tb.packing.single.items[1].id]);
      expect(((await db.doc('trips/t1/packChecks/$owner').get()).data()!['ids'] as List), [kaos.id]);
      expect((await db.doc('trips/t1').get()).data()!['version'], version, reason: 'viewer tidak menulis dokumen trip');
    });

    test('pemilik yang sudah punya centang pribadi tidak memakai "done" lama lagi', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(tripDoc());
      await db.doc('trips/t1/packChecks/$owner').set({'ids': <String>[]});
      final a = account(owner);
      await TripStore.start(a, owner, db: db);
      await settle();
      expect(a.trips.single.packedCount, 0);
    });

    test('trip pribadi tetap bisa dicentang, centangnya ikut di salinan offline', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({
        ...tripDoc(),
        'memberIds': [owner],
        'roles': {owner: 'owner'},
        'offline': true,
      });
      final a = account(owner);
      await TripStore.start(a, owner, db: db);
      await settle();
      final t = a.trips.single;
      final jaket = t.packing.single.items[1];
      a.togglePacked(t, jaket);
      await settle();
      expect(t.isPacked(jaket), isTrue);
      final prefs = await SharedPreferences.getInstance();
      final copy = jsonDecode(prefs.getString('offlineTrips_$owner')!) as Map<String, dynamic>;
      expect((copy['t1'] as Map)['packChecked'], containsAll([jaket.id]));
    });

    test('pengingat H-1 menghitung barang yang belum dicentang akun ini', () {
      final app = account(member);
      final t = localTrip();
      app.togglePacked(t, t.packing.single.items.first);
      final h1 = remindersFor([t], now: DateTime(2026, 11, 4, 9)).first;
      expect(h1.body, contains('Masih ada 1 barang yang belum kamu centang'));
    });
  });
}
