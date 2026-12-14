import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/invite_service.dart';
import 'package:ngikutaja/features/service/offline_trips.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppState account(String uid, {String name = 'Uji', String handle = '@uji'}) =>
    AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
      ..onboarded = true
      ..signInExternal(uid: uid, name: name, handle: handle);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

const owner = 'pemilikUji001';
const member = 'anggotaUji002';

/// Dokumen trips/{id} milik [owner] (hanya pemilik), dengan [legacy] sebagai legacyMembers.
Map<String, dynamic> ownerTrip(String title, {List<Map<String, dynamic>> legacy = const [], int version = 2}) => {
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
  'ownerId': owner,
  'memberIds': [owner],
  'roles': {owner: 'owner'},
  'memberInfo': {
    owner: {'name': 'Pemilik Uji', 'handle': '@pemilik', 'tint': 0, 'joined': null},
  },
  'legacyMembers': legacy,
  'version': version,
};

TripInvite invite({MemberRole role = MemberRole.editor}) =>
    TripInvite(tripId: 't1', tripTitle: 'Medan', fromUid: owner, fromName: 'Pemilik Uji', toUid: member, role: role);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    TripStore.stop();
    InviteService.stop();
  });

  group('Terima undangan', () {
    test('satu batch: bergabung ke trip tanpa membacanya, undangan accepted, trip masuk Trip Saya', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(ownerTrip('Medan'));
      await db.doc('invites/t1_$member').set({...inviteDoc(invite()), 'createdAt': DateTime(2026, 11, 4)});
      final app = account(member, name: 'Anggota Uji', handle: '@anggota');
      await TripStore.start(app, member, db: db);
      expect(app.trips, isEmpty);

      final err = await InviteService(member, db: db).acceptInvite(app, invite());
      expect(err, isNull);

      final trip = (await db.doc('trips/t1').get()).data()!;
      expect(trip['memberIds'], [owner, member]);
      expect((trip['roles'] as Map)[member], 'editor');
      expect(((trip['memberInfo'] as Map)[member] as Map)['handle'], '@anggota');
      expect(trip['version'], 3);
      final inv = (await db.doc('invites/t1_$member').get()).data()!;
      expect(inv['status'], 'accepted');
      expect(inv['answeredAt'], isNotNull);

      final t = app.trips.single;
      expect(t.id, 't1');
      expect(app.roleOf(t), MemberRole.editor);
    });

    test('peran dari dokumen undangan di server, bukan dari salinan di HP', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(ownerTrip('Medan'));
      await db.doc('invites/t1_$member').set(inviteDoc(invite(role: MemberRole.viewer)));
      final app = account(member);
      final err = await InviteService(member, db: db).acceptInvite(app, invite(role: MemberRole.editor));
      expect(err, isNull);
      expect(((await db.doc('trips/t1').get()).data()!['roles'] as Map)[member], 'viewer');
    });

    test('undangan yang sudah dibatalkan: tidak bergabung, ada pesan jelas', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(ownerTrip('Medan'));
      final app = account(member);
      final err = await InviteService(member, db: db).acceptInvite(app, invite());
      expect(err, contains('dibatalkan'));
      expect((await db.doc('trips/t1').get()).data()!['memberIds'], [owner]);
    });
  });

  group('Keluar dari trip', () {
    /// Trip [owner] dengan [member] sebagai viewer, ditandai simpan offline.
    Map<String, dynamic> sharedWithMember() => {
      ...ownerTrip('Medan'),
      'offline': true,
      'memberIds': [owner, member],
      'roles': {owner: 'owner', member: 'viewer'},
      'memberInfo': {
        owner: {'name': 'Pemilik Uji', 'handle': '@pemilik', 'tint': 0, 'joined': null},
        member: {'name': 'Anggota Uji', 'handle': '@anggota', 'tint': 1, 'joined': '4 Des 2026'},
      },
    };

    test('satu batch menghapus diri dari anggota, version +1, undangan dihapus, trip dan salinan offline hilang dari HP', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedWithMember());
      await db.doc('invites/t1_$member').set({...inviteDoc(invite(role: MemberRole.viewer)), 'status': 'accepted'});
      final app = account(member);
      await TripStore.start(app, member, db: db);
      await settle();
      final prefs = await SharedPreferences.getInstance();
      expect(OfflineTrips.read(prefs, member).keys, ['t1']);

      await app.leaveTrip(app.trips.single);
      await settle();

      final trip = (await db.doc('trips/t1').get()).data();
      expect(trip, isNotNull, reason: 'dokumen trip milik orang lain tidak boleh dihapus');
      expect(trip!['memberIds'], [owner]);
      expect((trip['roles'] as Map).keys, [owner]);
      expect((trip['memberInfo'] as Map).keys, [owner]);
      expect(trip['version'], 3);
      expect((await db.doc('invites/t1_$member').get()).exists, isFalse);
      expect(app.trips, isEmpty);
      expect(OfflineTrips.read(prefs, member), isEmpty);
    });

    test('pemilik tidak bisa keluar dari tripnya sendiri', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(ownerTrip('Medan'));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await expectLater(app.leaveTrip(app.trips.single), throwsStateError);
      expect(app.trips, hasLength(1));
    });
  });

  group('Pemantau undangan pemilik', () {
    test('muat ulang hanya saat undangan BERUBAH jadi accepted, sekali per perubahan', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('invites/t1_lama').set({...inviteDoc(invite()), 'toUid': 'lama', 'status': 'accepted'});
      await db.doc('invites/t1_$member').set(inviteDoc(invite()));
      final app = account(owner);
      app.trips.add(Trip(id: 't1', title: 'Medan', city: 'Medan', region: 'Medan', start: null, cover: null, plan: [[]], ownerId: owner));
      var reloads = 0;
      app.onReloadTrip = (_, {discardLocal = false}) async => reloads++;
      InviteService(owner, db: db).watchOwned(app);
      await settle();
      expect(reloads, 0, reason: 'yang sudah accepted di snapshot pertama tidak memicu muat ulang');
      expect(app.pendingInvitesOf(app.trips.single).map((i) => i.toUid), [member]);

      await db.doc('invites/t1_$member').update({'status': 'accepted'});
      await settle();
      expect(reloads, 1);

      // Snapshot lain yang masih berisi undangan accepted tidak memicu muat ulang lagi.
      await db.doc('invites/t1_lama').update({'toName': 'Lama'});
      await settle();
      expect(reloads, 1);
    });
  });

  group('Konversi anggota "Diundang" sementara', () {
    test('entri legacyMembers dengan invitedUid jadi undangan dan dihapus dari legacyMembers, version +1', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(ownerTrip('Medan', legacy: [
        {'name': 'Anggota Uji', 'handle': '@anggota', 'tint': 1, 'joined': '4 Des 2026', 'role': 'viewer', 'invitedUid': member},
        {'name': 'Teman Lama', 'handle': '@lama', 'tint': 2, 'joined': null, 'role': 'viewer'},
      ]));
      final app = account(owner, name: 'Pemilik Uji', handle: '@pemilik');
      await TripStore.start(app, owner, db: db);
      await settle();

      final inv = (await db.doc('invites/t1_$member').get()).data()!;
      expect(inv['status'], 'pending');
      expect(inv['fromUid'], owner);
      expect(inv['toUid'], member);
      expect(inv['role'], 'viewer');
      final trip = (await db.doc('trips/t1').get()).data()!;
      expect(trip['legacyMembers'], [
        {'name': 'Teman Lama', 'handle': '@lama', 'tint': 2, 'joined': null, 'role': 'viewer'},
      ], reason: 'anggota lama tanpa UID tetap ada');
      expect(trip['memberIds'], [owner]);
      expect(trip['version'], 3);

      final t = app.trips.single;
      expect(t.version, 3);
      expect(t.members.any((m) => m.invitedUid != null), isFalse);

      // Simpan otomatis berikutnya tidak mengembalikan entri sementara.
      t.title = 'Medan baru';
      app.touch();
      await settle();
      final after = (await db.doc('trips/t1').get()).data()!;
      expect(after['title'], 'Medan baru');
      expect(after['version'], 4);
      expect((after['legacyMembers'] as List).length, 1);
    });

    test('undangan yang sudah ada tidak ditimpa', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('invites/t1_$member').set({...inviteDoc(invite()), 'status': 'declined'});
      await db.doc('trips/t1').set(ownerTrip('Medan', legacy: [
        {'name': 'Anggota Uji', 'handle': '@anggota', 'tint': 1, 'joined': null, 'role': 'viewer', 'invitedUid': member},
      ]));
      final app = account(owner);
      await TripStore.start(app, owner, db: db);
      await settle();

      expect((await db.doc('invites/t1_$member').get()).data()!['status'], 'declined');
      expect((await db.doc('trips/t1').get()).data()!['legacyMembers'], isEmpty);
    });
  });
}
