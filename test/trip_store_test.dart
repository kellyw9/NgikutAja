import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/offline_trips.dart';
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

/// Dokumen trip pribadi milik [owner] di trips/{id}.
Map<String, dynamic> privateTrip(String title) => {
  ...content(title),
  'ownerId': owner,
  'memberIds': [owner],
  'roles': {owner: 'owner'},
  'memberInfo': {
    owner: {'name': 'Pemilik Uji', 'handle': '@pemilik', 'tint': 0, 'joined': null},
  },
  'legacyMembers': <Object>[],
  'version': 1,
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

FirebaseException firestoreError(String code) => FirebaseException(plugin: 'cloud_firestore', code: code);

/// Firestore palsu yang hasil query trips/, baca satu trips/{id}, atau transaksinya bisa diatur
/// (meniru offline, hasil dari cache, atau ditolak rules). Null = perilaku normal.
class TripsDb extends FakeFirebaseFirestore {
  TripsDb({this.list, this.read});
  final Future<QuerySnapshot<Map<String, dynamic>>> Function(Query<Map<String, dynamic>> q)? list;
  final Future<DocumentSnapshot<Map<String, dynamic>>> Function(DocumentReference<Map<String, dynamic>> d)? read;

  /// Semua transaksi ditolak permission-denied.
  bool denyTransactions = false;

  /// Kode galat untuk update biasa trips/{id} (mis. 'permission-denied', 'unavailable'). Null = normal.
  String? updateError;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    final c = super.collection(path);
    return path == 'trips' ? _Trips(c, this) : c;
  }

  @override
  Future<T> runTransaction<T>(TransactionHandler<T> transactionHandler, {Duration timeout = const Duration(seconds: 30), int maxAttempts = 5}) {
    if (denyTransactions) return Future.error(firestoreError('permission-denied'));
    return super.runTransaction(transactionHandler, timeout: timeout, maxAttempts: maxAttempts);
  }
}

// Pembungkus tes, seperti kelas tiruan di fake_cloud_firestore.
// ignore: subtype_of_sealed_class
class _Trips implements CollectionReference<Map<String, dynamic>> {
  _Trips(this._c, this._db);
  final CollectionReference<Map<String, dynamic>> _c;
  final TripsDb _db;

  @override
  dynamic noSuchMethod(Invocation i) {
    final real = switch (i.memberName) {
      #where => _c.where,
      #doc => _c.doc,
      #get => _c.get,
      _ => null,
    };
    if (real == null) return super.noSuchMethod(i);
    final r = Function.apply(real, i.positionalArguments, i.namedArguments);
    // Dokumen dan query hanya dibungkus kalau memang diatur (transaksi palsu butuh dokumen aslinya).
    if (r is Query<Map<String, dynamic>> && _db.list != null) return _Query(r, _db);
    if (r is DocumentReference<Map<String, dynamic>> && (_db.read != null || _db.updateError != null)) return _Doc(r, _db);
    return r;
  }
}

// ignore: subtype_of_sealed_class
class _Query implements Query<Map<String, dynamic>> {
  _Query(this._q, this._db);
  final Query<Map<String, dynamic>> _q;
  final TripsDb _db;

  @override
  dynamic noSuchMethod(Invocation i) => i.memberName == #get ? _db.list!(_q) : super.noSuchMethod(i);
}

// ignore: subtype_of_sealed_class
class _Doc implements DocumentReference<Map<String, dynamic>> {
  _Doc(this._d, this._db);
  final DocumentReference<Map<String, dynamic>> _d;
  final TripsDb _db;

  @override
  String get id => _d.id;

  @override
  dynamic noSuchMethod(Invocation i) => switch (i.memberName) {
    #get => _db.read != null ? _db.read!(_d) : _d.get(),
    #update => _db.updateError != null ? Future<void>.error(firestoreError(_db.updateError!)) : Function.apply(_d.update, i.positionalArguments),
    _ => super.noSuchMethod(i),
  };
}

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

  group('Trip yang tidak lagi bisa dibaca', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('(c) muat ulang ditolak (dikeluarkan): trip dibuang dari Trip Saya, dokumennya tetap', () async {
      var denied = false;
      final db = TripsDb(read: (d) => denied ? Future.error(firestoreError('permission-denied')) : d.get());
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final app = account(member);
      await TripStore.start(app, member, db: db);
      await settle();
      final t = app.trips.single;

      denied = true;
      await app.reloadTrip(t);
      await settle();

      expect(app.trips, isEmpty);
      expect((await db.doc('trips/t1').get()).exists, isTrue);
    });

    test('muat ulang trip yang sudah dihapus pemiliknya: trip dibuang', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng'));
      final app = account(member);
      await TripStore.start(app, member, db: db);
      await settle();

      await db.doc('trips/t1').delete();
      await app.reloadTrip(app.trips.single);
      expect(app.trips, isEmpty);
    });

    test('(b) simpan otomatis ditolak karena peran turun ke viewer: muat ulang, trip TIDAK dibuang', () async {
      final db = TripsDb();
      await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
      final app = account(member);
      await TripStore.start(app, member, db: db);
      await settle();
      final t = app.trips.single;
      expect(app.roleOf(t), MemberRole.editor);

      // Pemilik menurunkan peran; tulisan editor sekarang ditolak rules.
      await db.doc('trips/t1').update({'roles.$member': 'viewer'});
      db.denyTransactions = true;
      t.title = 'Diubah editor';
      app.touch();
      await settle();

      expect(app.trips.single, same(t));
      expect(app.roleOf(t), MemberRole.viewer);
      expect(t.title, 'Liburan bareng', reason: 'dimuat ulang dari server');
    });

    test('trip milik sendiri tidak pernah dibuang lewat jalur ini', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({...sharedTrip('Punyaku'), 'ownerId': owner});
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();

      await db.doc('trips/t1').delete();
      await app.reloadTrip(app.trips.single);
      expect(app.trips, hasLength(1));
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

      // Firestore tidak bisa dihubungi dan cache-nya kosong (query trips gagal): hanya salinan di HP yang tersisa.
      final empty = TripsDb(list: (_) => Future.error(firestoreError('unavailable')));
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

    test('(a) hasil query dari cache tidak membuang trip bersama dari salinan offline', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({...sharedTrip('Liburan bareng'), 'offline': true});
      final first = account(member);
      await TripStore.start(first, member, db: db);
      await settle();
      TripStore.stop();

      // Offline: query dijawab dari cache yang tidak berisi trip ini.
      final cached = TripsDb(list: (q) => q.get(const GetOptions(source: Source.cache)));
      final again = account(member);
      await TripStore.start(again, member, db: cached);
      await settle();

      expect(again.trips.single.title, 'Liburan bareng');
      expect(OfflineTrips.read(await SharedPreferences.getInstance(), member).keys, ['t1']);
    });

    test('(c) dikeluarkan: server tidak lagi mengembalikan trip, trip dan salinan offline dibuang saat start', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({...sharedTrip('Liburan bareng'), 'offline': true});
      final first = account(member);
      await TripStore.start(first, member, db: db);
      await settle();
      TripStore.stop();

      // Pemilik mengeluarkan anggota ini.
      await db.doc('trips/t1').update({'memberIds': [owner], 'roles': {owner: 'owner'}});
      final again = account(member);
      await TripStore.start(again, member, db: db);
      await settle();

      expect(again.trips, isEmpty);
      expect(OfflineTrips.read(await SharedPreferences.getInstance(), member), isEmpty);
      expect((await db.doc('trips/t1').get()).exists, isTrue, reason: 'dokumen trip tidak disentuh');
    });

    test('trip pemilik yang dokumennya hilang dibuat ulang dengan version 1 dan anggota hanya pemilik', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({...sharedTrip('Punyaku', version: 7), 'ownerId': owner, 'offline': true});
      final first = account(owner);
      await TripStore.start(first, owner, db: db);
      await settle();
      TripStore.stop();

      await db.doc('trips/t1').delete();
      final again = account(owner);
      await TripStore.start(again, owner, db: db);
      await settle();

      // Salinan offline langsung disimpan saat start: dokumen dibuat ulang.
      final doc = (await db.doc('trips/t1').get()).data()!;
      expect(doc['version'], 1);
      expect(doc['memberIds'], [owner]);
      expect(doc['roles'], {owner: 'owner'});
      expect((doc['memberInfo'] as Map).keys, [owner]);
      final t = again.trips.single;
      expect(t.version, 1);
      expect(t.members.map((m) => m.uid), [owner]);

      // Perubahan berikutnya: update biasa, anggota tetap hanya pemilik.
      t.title = 'Punyaku lagi';
      again.touch();
      await settle();
      final after = (await db.doc('trips/t1').get()).data()!;
      expect(after['title'], 'Punyaku lagi');
      expect(after['version'], 2);
      expect(after['memberIds'], [owner]);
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

  group('Isi lokal trip yang belum terkirim tidak ditimpa server', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('trip pribadi: simpan otomatis ditolak server, hasil Customize TIDAK ditimpa versi server', () async {
      final db = TripsDb();
      await db.doc('trips/t1').set(privateTrip('Punyaku'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();
      final t = app.trips.single;
      expect(app.isShared(t), isFalse);

      // Customize: hapus Masjid Raya lalu Simpan perubahan, tapi server menolak tulisan ini.
      db.updateError = 'permission-denied';
      await app.saveTripPlan(t, copyPlan(t.plan)..first.removeLast(), ['Hari 1']);
      await settle();
      expect(t.plan.first.map((s) => s.name), ['Istana Maimun'], reason: 'isi lokal tetap hasil Customize');

      // Server menerima lagi: isi lokal terkirim pada simpan otomatis berikutnya.
      db.updateError = null;
      app.touch();
      await settle();
      final doc = (await db.doc('trips/t1').get()).data()!;
      expect(((doc['plan'] as List).first as Map)['stops'] as List, hasLength(1));
    });

    test('muat ulang otomatis (mis. undangan diterima) tidak menimpa isi lokal yang belum terkirim', () async {
      final db = TripsDb();
      await db.doc('trips/t1').set(privateTrip('Punyaku'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();
      final t = app.trips.single;

      // Tulisan gagal (mis. jaringan putus): isi lokal belum ada di server.
      db.updateError = 'unavailable';
      t.plan = copyPlan(t.plan)..first.removeLast();
      app.touch();
      await settle();

      await app.reloadTrip(t);
      expect(t.plan.first.map((s) => s.name), ['Istana Maimun']);

      // Muat ulang yang diminta pengguna untuk membuang perubahan tetap memuat versi server.
      await app.reloadTrip(t, discardLocal: true);
      expect(t.plan.first, hasLength(2));
    });
  });
}
