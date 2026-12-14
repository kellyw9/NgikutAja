// Hapus akun langsung (tanpa "keluar lalu masuk lagi"): login ulang DULU, baru data dibersihkan, lalu akun Auth
// dihapus. Dulu data profil dihapus sebelum Firebase menolak (requires-recent-login), sehingga akun tertinggal
// setengah terhapus (nama "Tanpa Nama"). Pembersihan bisa diulang, profil jadi tanda "akun dihapus", dan trip
// bersama pindah ke anggota lain.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart' show AccountGateKind;
import 'package:ngikutaja/features/service/account_deletion.dart';
import 'package:ngikutaja/features/service/account_gate.dart';
import 'package:ngikutaja/features/service/auth_service.dart' show reauthErrorMessage;
import 'package:ngikutaja/features/service/friend_service.dart' show pairId, phoneKey;

const me = 'budiUji001';

/// Akun Auth tiruan: mencatat urutan langkah.
class FakeAuth implements DeletionAuth {
  FakeAuth({this.method = ReauthMethod.password, this.correct = 'rahasia', this.cancel = false});

  @override
  final ReauthMethod? method;
  final String correct;
  final bool cancel;
  final calls = <String>[];

  @override
  String? get uid => me;

  @override
  String get email => 'budi@contoh.id';

  @override
  Future<void> reauthenticate({String? password}) async {
    calls.add('reauth');
    if (cancel) throw const DeletionFailure('Login ulang dibatalkan. Akun tidak dihapus.', canceled: true);
    if (method == ReauthMethod.password && password != correct) throw DeletionFailure(reauthErrorMessage('wrong-password'));
  }

  @override
  Future<void> deleteUser() async => calls.add('delete');

  @override
  Future<void> signOut() async => calls.add('signOut');
}

Map<String, dynamic> info(String name) => {'name': name, 'handle': '@${name.toLowerCase()}', 'tint': 0, 'joined': '1 Des 2026'};

Map<String, dynamic> trip(String title, String owner, Map<String, String> roles, {int version = 3}) => {
  'title': title,
  'ownerId': owner,
  'memberIds': roles.keys.toList(),
  'roles': roles,
  'memberInfo': {for (final id in roles.keys) id: info(id)},
  'legacyMembers': <Object>[],
  'version': version,
};

Future<FakeFirebaseFirestore> seeded() async {
  final db = FakeFirebaseFirestore();
  await db.doc('users/$me').set({'name': 'Budi', 'email': 'budi@contoh.id', 'bio': 'Halo', 'handle': '@budi', 'phone': '081234567890', 'fcmTokens': ['tok']});
  await db.doc('profiles/$me').set({'name': 'Budi', 'handle': '@budi', 'handleLower': '@budi', 'bio': 'Halo', 'photo': 'https://res.cloudinary.com/x/a.jpg'});
  await db.doc('handles/budi').set({'uid': me});
  await db.doc('users/$me/following/ana').set({'name': 'Ana'});
  await db.doc('users/ana/followers/$me').set({'name': 'Budi'});
  await db.doc('users/zara/following/$me').set({'name': 'Budi'}); // ditulis akun lain: tidak bisa dihapus dari aplikasi
  await db.doc('friendships/${pairId(me, 'ana')}').set({'members': ([me, 'ana']..sort())});
  await db.doc('friendRequests/${me}_carol').set({'from': me, 'to': 'carol'});
  await db.doc('friendRequests/dodi_$me').set({'from': 'dodi', 'to': me});
  await db.doc('presence/$me').set({'online': true});
  await db.doc('phoneIndex/${phoneKey('081234567890')}').set({'uid': me});
  await db.doc('users/$me/drafts/d1').set({'title': 'Draft'});
  await db.doc('users/$me/wishlist/it9').set({'addedAt': 1});
  await db.doc('itineraries/it1').set({'creatorId': me, 'title': 'Toba 3 Hari'});
  await db.doc('invites/t9_$me').set({'fromUid': 'ana', 'toUid': me, 'tripId': 't9'});
  await db.doc('stories/s1').set({'uid': me});
  // Trip bersama: editor yang paling lama bergabung (urutan memberIds) jadi pemilik, bukan viewer yang lebih dulu.
  await db.doc('trips/t1').set(trip('Bareng editor', me, {me: 'owner', 'vera': 'viewer', 'bob': 'editor', 'cici': 'editor'}));
  // Tanpa editor: anggota yang paling lama bergabung.
  await db.doc('trips/t2').set(trip('Bareng viewer', me, {me: 'owner', 'vera': 'viewer', 'wati': 'viewer'}));
  // Trip pribadi: dihapus beserta split budget.
  await db.doc('trips/t3').set(trip('Sendiri', me, {me: 'owner'}));
  await db.doc('trips/t3/expenses/e1').set({'name': 'Makan', 'amount': 1000});
  await db.doc('trips/t3/packChecks/$me').set({'ids': <String>[]});
  // Trip orang lain: keluar.
  await db.doc('trips/t4').set(trip('Punya Ana', 'ana', {'ana': 'owner', me: 'editor'}));
  return db;
}

Future<bool> exists(FakeFirebaseFirestore db, String path) async => (await db.doc(path).get()).exists;

void main() {
  test('password salah: tidak ada data yang disentuh dan akun Auth tidak dihapus (dulu profil sudah terhapus duluan)', () async {
    final db = await seeded();
    final auth = FakeAuth();
    await expectLater(
      deleteAccountNow(auth: auth, online: true, password: 'salah', db: db),
      throwsA(isA<DeletionFailure>().having((e) => e.message, 'message', 'Password salah. Akun tidak dihapus.')),
    );
    expect(auth.calls, ['reauth']);
    expect((await db.doc('users/$me').get()).data()?['name'], 'Budi');
    expect((await db.doc('profiles/$me').get()).data()?['handle'], '@budi');
    expect(await exists(db, 'handles/budi'), isTrue);
    expect(await exists(db, 'trips/t3'), isTrue);
  });

  test('login ulang dibatalkan atau offline: pesan jelas, data utuh', () async {
    final db = await seeded();
    final canceled = FakeAuth(method: ReauthMethod.google, cancel: true);
    await expectLater(deleteAccountNow(auth: canceled, online: true, db: db), throwsA(isA<DeletionFailure>().having((e) => e.canceled, 'canceled', isTrue)));
    final offline = FakeAuth();
    await expectLater(
      deleteAccountNow(auth: offline, online: false, password: 'rahasia', db: db),
      throwsA(isA<DeletionFailure>().having((e) => e.message, 'message', contains('koneksi'))),
    );
    expect(offline.calls, isEmpty, reason: 'offline dicek sebelum login ulang');
    expect(await exists(db, 'handles/budi'), isTrue);
  });

  test('berhasil: urutan login ulang, bersihkan, hapus Auth; profil jadi tanda "akun dihapus"', () async {
    final db = await seeded();
    final auth = FakeAuth(method: ReauthMethod.google);
    final report = await deleteAccountNow(auth: auth, online: true, db: db, beforeCleanup: () => auth.calls.add('cleanup'));
    expect(auth.calls, ['reauth', 'cleanup', 'delete']);

    // profiles/{uid} tetap ada: nama tetap, tanpa username, bio, dan foto.
    final p = (await db.doc('profiles/$me').get()).data()!;
    expect(p['deleted'], isTrue);
    expect(p['name'], 'Budi');
    expect(p['bio'], '');
    expect(p.containsKey('handle'), isFalse);
    expect(p.containsKey('handleLower'), isFalse);
    expect(p.containsKey('photo'), isFalse);
    expect(await exists(db, 'handles/budi'), isFalse, reason: 'username dilepas');

    // Data yang bisa dihapus akun itu sendiri.
    for (final path in [
      'users/$me',
      'users/$me/following/ana',
      'users/ana/followers/$me',
      'friendships/${pairId(me, 'ana')}',
      'friendRequests/${me}_carol',
      'friendRequests/dodi_$me',
      'presence/$me',
      'phoneIndex/${phoneKey('081234567890')}',
      'users/$me/drafts/d1',
      'users/$me/wishlist/it9',
      'invites/t9_$me',
      'stories/s1',
    ]) {
      expect(await exists(db, path), isFalse, reason: path);
    }
    // Itinerary tetap ada (bisa dilihat dan diadopsi).
    expect(await exists(db, 'itineraries/it1'), isTrue);
    // Tidak bisa dihapus dari aplikasi (ditulis akun lain): tetap ada.
    expect(await exists(db, 'users/zara/following/$me'), isTrue);

    // Trip.
    final t1 = (await db.doc('trips/t1').get()).data()!;
    expect(t1['ownerId'], 'bob');
    expect(t1['memberIds'], ['bob', 'vera', 'cici']);
    expect(t1['roles'], {'bob': 'owner', 'vera': 'viewer', 'cici': 'editor'});
    expect((t1['memberInfo'] as Map).containsKey(me), isFalse);
    expect(t1['version'], 4);
    final t2 = (await db.doc('trips/t2').get()).data()!;
    expect(t2['ownerId'], 'vera');
    expect(t2['memberIds'], ['vera', 'wati']);
    expect(await exists(db, 'trips/t3'), isFalse);
    expect(await exists(db, 'trips/t3/expenses/e1'), isFalse);
    final t4 = (await db.doc('trips/t4').get()).data()!;
    expect(t4['ownerId'], 'ana');
    expect(t4['memberIds'], ['ana']);
    expect(report.transferred.map((x) => x.to), unorderedEquals(['bob', 'vera']));
    expect(report.deletedTrips, ['Sendiri']);
  });

  test('bisa diulang: dijalankan lagi setelah terputus tidak gagal dan tanda dihapus tetap', () async {
    final db = await seeded();
    await AccountDeletion(me, db: db).markDeleted(); // terputus setelah langkah 1
    expect(await accountGateOf(db, const AuthAccount(uid: me)), AccountGateKind.deleting, reason: 'login lagi: "Lanjutkan hapus akun"');
    await AccountDeletion(me, db: db).run();
    await AccountDeletion(me, db: db).run();
    expect((await db.doc('profiles/$me').get()).data()?['deleted'], isTrue);
    expect((await db.doc('profiles/$me').get()).data()?['name'], 'Budi');
  });

  test('akun setengah terhapus (cara lama): dikenali dan bisa diselesaikan', () async {
    final db = FakeFirebaseFirestore();
    // Sisa tulisan lain (token push) setelah users/profiles/handles terhapus: dulu tampil "Tanpa Nama".
    await db.doc('users/$me').set({'fcmTokens': ['tok']});
    final old = AuthAccount(uid: me, createdAt: DateTime(2026, 1, 1));
    expect(await accountGateOf(db, old, now: DateTime(2026, 12, 14)), AccountGateKind.broken);
    final auth = FakeAuth(method: ReauthMethod.google);
    await deleteAccountNow(auth: auth, online: true, db: db, fallbackName: 'Budi');
    expect(auth.calls.last, 'delete');
    expect((await db.doc('profiles/$me').get()).data(), containsPair('deleted', true));
    expect(await exists(db, 'users/$me'), isFalse);
  });

  test('pengganti pemilik: editor paling lama, kalau tidak ada anggota paling lama', () {
    expect(AccountDeletion.successor(['a', 'v1', 'e1', 'e2'], {'a': 'owner', 'v1': 'viewer', 'e1': 'editor', 'e2': 'editor'}, 'a'), 'e1');
    expect(AccountDeletion.successor(['a', 'v1', 'v2'], {'a': 'owner', 'v1': 'viewer', 'v2': 'viewer'}, 'a'), 'v1');
    expect(AccountDeletion.successor(['a'], {'a': 'owner'}, 'a'), isNull);
  });
}
