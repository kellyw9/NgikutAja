import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Akun Firebase kosong dengan uid [uid].
AppState account(String uid, {String name = 'Uji Trip', String handle = '@ujitrip'}) =>
    AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
      ..onboarded = true
      ..signInExternal(uid: uid, name: name, handle: handle);

/// Biarkan tulisan Firestore palsu selesai.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

const owner = 'pemilikUji001';
const member = 'anggotaUji002';

/// Isi trip (sama untuk format lama dan baru).
Map<String, dynamic> content(String title) => {
  'title': title,
  'city': 'Medan',
  'region': 'Medan, Sumatera Utara',
  'start': DateTime(2026, 12, 12).millisecondsSinceEpoch,
  'cover': null,
  'coverData': null,
  'fromId': null,
  'desc': '',
  'dayTitles': ['Hari 1'],
  'plan': [
    {
      'stops': [
        {'start': '09.00', 'end': '10.00', 'name': 'Istana Maimun', 'cat': 'budaya', 'cost': 0},
        {'start': '10.30', 'end': '11.30', 'name': 'Masjid Raya', 'cat': 'budaya', 'cost': 0},
      ],
    },
  ],
  'expenses': <Object>[],
  'packing': <Object>[],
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
};

/// Dokumen format lama di users/{uid}/trips: anggota tanpa UID.
Map<String, dynamic> legacyTrip(String title) => {
  ...content(title),
  'members': [
    {'name': 'Pemilik Uji', 'handle': '@pemilik', 'role': 'owner', 'tint': 0, 'joined': null},
  ],
};

/// Dokumen trip bersama di trips/{id}.
Map<String, dynamic> sharedTrip(String title, {String memberRole = 'viewer', int version = 3}) => {
  ...content(title),
  'ownerId': owner,
  'memberIds': [owner, member],
  'roles': {owner: 'owner', member: memberRole},
  'memberInfo': {
    owner: {'name': 'Pemilik Uji', 'handle': '@pemilik', 'tint': 0, 'joined': null},
    member: {'name': 'Anggota Uji', 'handle': '@anggota', 'tint': 1, 'joined': '4 Des 2026'},
  },
  'legacyMembers': <Object>[],
  'version': version,
};

void main() {
  tearDown(TripStore.stop);

  group('Migrasi users/{uid}/trips ke trips/', () {
    test('trip lama disalin dengan pemilik dan peran, folder lama TETAP ada', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('users/$owner/trips/trip-1').set(legacyTrip('Medan'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();

      final doc = (await db.doc('trips/trip-1').get()).data()!;
      expect(doc['ownerId'], owner);
      expect(doc['memberIds'], [owner]);
      expect(doc['roles'], {owner: 'owner'});
      expect(doc['version'], 0);
      expect(doc.containsKey('members'), isFalse, reason: 'anggota disimpan di roles/memberInfo, bukan members');
      expect((await db.doc('users/$owner/trips/trip-1').get()).exists, isTrue, reason: 'migrasi hanya menyalin');

      final t = app.trips.single;
      expect(t.ownerId, owner);
      expect(app.roleOf(t), MemberRole.owner);
      expect(app.isShared(t), isFalse);
      expect(t.members.single.uid, owner);
    });

    test('migrasi kedua tidak menimpa trips/{id} yang sudah ada', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('users/$owner/trips/trip-1').set(legacyTrip('Medan'));
      await TripStore.start(account(owner), owner, db: db);
      await settle();
      TripStore.stop();

      // Sesudah migrasi: trip baru diubah, folder lama juga diubah oleh kode lama.
      await db.doc('trips/trip-1').update({'title': 'Sudah diubah', 'version': 5});
      await db.doc('users/$owner/trips/trip-1').update({'title': 'Diubah kode lama'});

      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();

      final doc = (await db.doc('trips/trip-1').get()).data()!;
      expect(doc['title'], 'Sudah diubah');
      expect(doc['version'], 5);
      expect(app.trips.single.title, 'Sudah diubah');
      expect((await db.doc('users/$owner/trips/trip-1').get()).data()!['title'], 'Diubah kode lama');
    });
  });

  group('Pemilik', () {
    test('trip pribadi tersimpan di trips/ dengan version naik +1, tidak di folder lama', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('users/$owner/trips/trip-1').set(legacyTrip('Medan'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();

      app.trips.single.title = 'Medan baru';
      app.touch();
      await settle();

      final doc = (await db.doc('trips/trip-1').get()).data()!;
      expect(doc['title'], 'Medan baru');
      expect(doc['version'], 1);
      expect(doc['updatedAt'], isNotNull);
      expect((await db.doc('users/$owner/trips/trip-1').get()).data()!['title'], 'Medan', reason: 'kode baru tidak menulis ke folder lama');
    });

    test('simpan otomatis trip pribadi hanya mengirim isi + version +1; anggota yang bergabung di server tetap ada', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('users/$owner/trips/trip-1').set(legacyTrip('Medan'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();
      final t = app.trips.single;
      expect(app.isShared(t), isFalse);

      // Di server: anggota baru bergabung dan version naik. HP pemilik masih memegang daftar anggota lama.
      final legacy = [
        {'name': 'Lama', 'handle': '@lama', 'role': 'viewer', 'tint': 2, 'joined': null},
      ];
      await db.doc('trips/trip-1').update({
        'memberIds': [owner, member],
        'roles': {owner: 'owner', member: 'editor'},
        'memberInfo.$member': {'name': 'Anggota Uji', 'handle': '@anggota', 'tint': 1, 'joined': '4 Des 2026'},
        'legacyMembers': legacy,
        'version': 1,
      });

      t.title = 'Medan baru';
      app.touch();
      await settle();

      final doc = (await db.doc('trips/trip-1').get()).data()!;
      expect(doc['title'], 'Medan baru');
      expect(doc['version'], 2, reason: 'version naik tepat 1 dari nilai di server');
      expect(doc['memberIds'], [owner, member], reason: 'anggota baru tidak terhapus');
      expect(doc['roles'], {owner: 'owner', member: 'editor'});
      expect((doc['memberInfo'] as Map).keys, contains(member));
      expect(doc['legacyMembers'], legacy, reason: 'data anggota tidak ikut dikirim');
    });

    test('adopt mengisi pemilik dan langsung tersimpan di trips/', () async {
      final db = FakeFirebaseFirestore();
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      final t = await app.adopt(
        app.itinerary('medan'),
        DateTime(2026, 12, 12),
        remindDayBefore: true,
        remindEach: true,
        offset: 30,
        offline: false,
      );
      await settle();

      expect(t.ownerId, owner);
      expect(t.members.single.uid, owner);
      final doc = (await db.doc('trips/${t.id}').get()).data()!;
      expect(doc['ownerId'], owner);
      expect(doc['memberIds'], [owner]);
      expect((await db.collection('users/$owner/trips').get()).docs, isEmpty);
    });
  });

  group('Anggota', () {
    test('trip bersama dimuat dari akun anggota dengan perannya', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final app = account(member);
      await TripStore.start(app, member, db: db);

      final t = app.trips.single;
      expect(t.title, 'Liburan bareng');
      expect(t.ownerId, owner);
      expect(t.version, 3);
      expect(app.roleOf(t), MemberRole.viewer);
      expect(app.canEdit(t), isFalse);
      expect(app.isShared(t), isTrue);
      expect(t.members.map((m) => m.uid), [owner, member]);
    });

    test('trip bersama tidak tersalin ke folder anggota (viewer tidak menulis apa pun)', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final app = account(member);
      await TripStore.start(app, member, db: db);

      app.trips.single.title = 'Diubah viewer';
      app.touch();
      await settle();

      expect((await db.collection('users/$member/trips').get()).docs, isEmpty);
      expect((await db.collection('trips').get()).docs.length, 1);
      final doc = (await db.doc('trips/t1').get()).data()!;
      expect(doc['title'], 'Liburan bareng');
      expect(doc['version'], 3);
    });

    test('editor menyimpan isi; data anggota tidak berubah dan tidak ada salinan di folder anggota', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
      final app = account(member);
      await TripStore.start(app, member, db: db);
      expect(app.canEdit(app.trips.single), isTrue);

      app.trips.single.title = 'Judul dari editor';
      app.touch();
      await settle();

      final doc = (await db.doc('trips/t1').get()).data()!;
      expect(doc['title'], 'Judul dari editor');
      expect(doc['version'], 4);
      expect(doc['ownerId'], owner);
      expect(doc['memberIds'], [owner, member]);
      expect(doc['roles'], {owner: 'owner', member: 'editor'});
      expect((doc['memberInfo'] as Map)[owner]['name'], 'Pemilik Uji');
      expect((await db.collection('users/$member/trips').get()).docs, isEmpty);
    });

    test('simpan trip bersama ditolak kalau sudah diubah anggota lain, lalu berhasil setelah muat ulang', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
      final app = account(member);
      await TripStore.start(app, member, db: db);
      final t = app.trips.single;
      final oldPlan = t.plan;

      // Pemilik menyimpan lebih dulu dari perangkat lain.
      await db.doc('trips/t1').update({'title': 'Dari pemilik', 'version': 4});

      final newPlan = copyPlan(t.plan)..first.removeLast();
      await expectLater(app.saveTripPlan(t, newPlan, ['Hari 1']), throwsA(isA<TripConflictException>()));
      expect(identical(t.plan, oldPlan), isTrue, reason: 'jadwal di memori dikembalikan');
      var doc = (await db.doc('trips/t1').get()).data()!;
      expect(doc['title'], 'Dari pemilik');
      expect(doc['version'], 4);
      expect(((doc['plan'] as List).first as Map)['stops'] as List, hasLength(2));

      await app.reloadTrip(t);
      expect(t.title, 'Dari pemilik');
      expect(t.version, 4);

      await app.saveTripPlan(t, copyPlan(t.plan)..first.removeLast(), ['Hari 1']);
      doc = (await db.doc('trips/t1').get()).data()!;
      expect(doc['version'], 5);
      expect(doc['title'], 'Dari pemilik');
      expect(((doc['plan'] as List).first as Map)['stops'] as List, hasLength(1));
    });

    test('anggota yang trip bersamanya hilang dari daftar tidak menghapus trip di server', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
      final app = account(member);
      await TripStore.start(app, member, db: db);

      app.trips.clear();
      app.touch();
      await settle();

      expect((await db.doc('trips/t1').get()).exists, isTrue);
    });
  });

  group('Salinan offline', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('trip bersama yang dipulihkan dari salinan offline tetap punya peran yang benar', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({...sharedTrip('Liburan bareng'), 'offline': true});
      final first = account(member);
      await TripStore.start(first, member, db: db);
      await settle();
      TripStore.stop();

      // Firestore tidak bisa dihubungi dan cache-nya kosong: hanya salinan di HP yang tersisa.
      final empty = FakeFirebaseFirestore();
      final again = account(member);
      await TripStore.start(again, member, db: empty);
      await settle();

      final t = again.trips.single;
      expect(t.title, 'Liburan bareng');
      expect(t.ownerId, owner);
      expect(t.version, 3);
      expect(again.roleOf(t), MemberRole.viewer);
      expect(again.isShared(t), isTrue);
      expect(t.members.map((m) => m.uid), [owner, member]);
      // Bukan dianggap owner: tidak ada yang ditulis atas nama anggota.
      expect((await empty.collection('trips').get()).docs, isEmpty);
    });

    test('salinan offline format lama (members tanpa UID) tetap bisa dibaca', () async {
      SharedPreferences.setMockInitialValues({
        'offlineTrips_$owner': jsonEncode({
          'toba': {...legacyTrip('Toba offline lama'), 'offline': true},
        }),
      });
      final app = account(owner);
      await TripStore.start(app, owner, db: FakeFirebaseFirestore());

      final t = app.trips.single;
      expect(t.title, 'Toba offline lama');
      expect(t.offline, isTrue);
      expect(app.roleOf(t), MemberRole.owner);
    });
  });
}
