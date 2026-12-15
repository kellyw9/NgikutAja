// "Jadikan pemilik" di halaman Anggota (pemilik lama jadi editor) dan pemberitahuan di Notifikasi untuk anggota
// lain saat pemilik trip berganti (termasuk karena akun pemilik dihapus).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/trip_notices.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_store_test.dart' show account, member, owner, settle, sharedTrip;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(TripStore.stop);

  test('pemilik menjadikan anggota pemilik: server dan HP berubah, pemilik lama jadi editor', () async {
    final db = FakeFirebaseFirestore();
    await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'viewer'));
    final app = account(owner);
    await TripStore.start(app, owner, db: db);
    await settle();
    final t = app.trips.single;

    await app.transferOwner(t, t.members.firstWhere((m) => m.uid == member));
    await settle();

    final d = (await db.doc('trips/t1').get()).data()!;
    expect(d['ownerId'], member);
    expect(d['memberIds'], [member, owner]);
    expect(d['roles'], {owner: 'editor', member: 'owner'});
    expect(d['version'], 4);
    expect(d['title'], 'Liburan bareng', reason: 'isi trip tidak berubah');

    expect(t.ownerId, member);
    expect(app.roleOf(t), MemberRole.editor);
    expect(t.members.first.uid, member, reason: 'pemilik tampil paling atas di halaman Anggota');
    expect(app.tripNotices, isEmpty, reason: 'yang memindahkan tidak diberi tahu');
  });

  test('bukan pemilik, atau ke anggota yang belum bergabung: ditolak', () async {
    final db = FakeFirebaseFirestore();
    await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
    final app = account(member);
    await TripStore.start(app, member, db: db);
    await settle();
    final t = app.trips.single;
    await expectLater(app.transferOwner(t, t.members.firstWhere((m) => m.uid == owner)), throwsStateError);
    final invited = Member(name: 'Calon', handle: '@calon', role: MemberRole.viewer, tint: 0, invitedUid: 'calon1');
    await expectLater(app.transferOwner(t, invited), throwsStateError);
    expect((await db.doc('trips/t1').get()).data()!['ownerId'], owner);
  });

  test('anggota: pemilik menghapus akunnya, trip pindah ke anggota ini -> pemberitahuan "Kamu sekarang pemilik"', () async {
    final db = FakeFirebaseFirestore();
    await db.doc('trips/t1').set(sharedTrip('Liburan bareng', memberRole: 'editor'));
    final app = account(member);
    await TripStore.start(app, member, db: db);
    await settle();

    // Di HP pemilik: hapus akun (AccountDeletion) memindahkan trip lalu keluar.
    await db.doc('trips/t1').update({
      'ownerId': member,
      'memberIds': [member],
      'roles': {member: 'owner'},
      'memberInfo': {
        member: {'name': 'Anggota Uji', 'handle': '@anggota', 'tint': 1, 'joined': '4 Des 2026'},
      },
      'version': 4,
    });
    await app.reloadTrip(app.trips.single);

    final n = app.tripNotices.single;
    expect(n.kind, TripNotices.kindOwnerLeft);
    expect(n.actorId, member);
    expect(n.text, 'Liburan bareng');
    expect(TripNotices.tripOfOwnerNotice(n.id), 't1');
    expect(app.roleOf(app.trips.single), MemberRole.owner);

    // Tidak dobel kalau terdeteksi lagi.
    await app.reloadTrip(app.trips.single);
    expect(app.tripNotices, hasLength(1));
  });

  test('anggota lain: pemilik diganti lewat "Jadikan pemilik" (pemilik lama tetap anggota)', () async {
    final db = FakeFirebaseFirestore();
    final doc = sharedTrip('Liburan bareng')
      ..['memberIds'] = [owner, member, 'ketiga']
      ..['roles'] = {owner: 'owner', member: 'viewer', 'ketiga': 'editor'}
      ..['memberInfo'] = {
        owner: {'name': 'Pemilik Uji', 'handle': '@pemilik', 'tint': 0, 'joined': null},
        member: {'name': 'Anggota Uji', 'handle': '@anggota', 'tint': 1, 'joined': '4 Des 2026'},
        'ketiga': {'name': 'Ketiga', 'handle': '@ketiga', 'tint': 2, 'joined': '5 Des 2026'},
      };
    await db.doc('trips/t1').set(doc);
    final app = account(member);
    await TripStore.start(app, member, db: db);
    await settle();

    await db.doc('trips/t1').update({
      'ownerId': 'ketiga',
      'memberIds': ['ketiga', owner, member],
      'roles': {'ketiga': 'owner', owner: 'editor', member: 'viewer'},
      'version': 4,
    });
    await app.reloadTrip(app.trips.single);

    final n = app.tripNotices.single;
    expect(n.kind, TripNotices.kindOwnerChanged);
    expect(n.actorName, 'Ketiga');
  });
}
