// Foto profil dulu hanya disimpan di memori HP (kunci `mem:`): tidak diunggah, tidak ditulis ke profil, dan tidak
// dimuat saat login, jadi hilang setiap aplikasi dibuka ulang. Sekarang: diunggah (Cloudinary), alamatnya disimpan
// di users/{uid} dan profiles/{uid}, dimuat saat login, dan dipakai semua avatar akun itu (lewat Profiles).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/profile_directory.dart';
import 'package:ngikutaja/features/service/friend_service.dart';
import 'package:ngikutaja/features/service/user_service.dart';
import 'package:ngikutaja/widgets/basics.dart' show Avatar, Photo;

import 'trip_store_test.dart' show account, settle;

const uid = 'fotoUji001';
const url = 'https://res.cloudinary.com/demo/image/upload/v1/profil.jpg';

Future<FakeFirebaseFirestore> seeded() async {
  final db = FakeFirebaseFirestore();
  await db.doc('users/$uid').set({'name': 'Budi', 'email': 'b@contoh.id', 'bio': '', 'handle': '@budi'});
  await db.doc('profiles/$uid').set({'name': 'Budi', 'handle': '@budi', 'handleLower': '@budi', 'bio': ''});
  return db;
}

AppState connected(FakeFirebaseFirestore db, {Future<String?> Function(String key)? upload}) {
  final app = account(uid, name: 'Budi', handle: '@budi');
  FriendService(uid, db: db, notify: (_) {}).connect(app);
  app
    ..onUploadPhoto = upload ?? ((_) async => url)
    ..onProfilePhotoChanged = (u) => UserService(db: db).savePhoto(uid, u);
  return app;
}

void main() {
  setUp(Profiles.instance.clear);

  test('foto baru diunggah lalu alamatnya disimpan di users dan profiles, dan dimuat lagi saat login', () async {
    final db = await seeded();
    final app = connected(db);
    final uploaded = <String>[];
    app.onUploadPhoto = (key) async {
      uploaded.add(key);
      return url;
    };

    await app.setProfilePhoto('mem:foto-baru');
    await settle();

    expect(uploaded, ['mem:foto-baru']);
    expect(app.me.photo, url);
    expect((await db.doc('users/$uid').get()).data()?['photo'], url);
    expect((await db.doc('profiles/$uid').get()).data()?['photo'], url);

    // Aplikasi dibuka ulang: profil dibaca dari server dan fotonya terpasang lagi.
    final p = (await UserService(db: db).getProfile(uid))!;
    expect(p.photo, url);
    final again = account(uid)..signInExternal(uid: uid, name: p.name, handle: p.handle, photo: p.photo);
    expect(again.me.photo, url);
  });

  test('foto dihapus: field photo hilang dari users dan profiles', () async {
    final db = await seeded();
    final app = connected(db);
    await app.setProfilePhoto('mem:a');
    await settle();
    await app.setProfilePhoto(null);
    await settle();
    expect(app.me.photo, isNull);
    expect((await db.doc('users/$uid').get()).data()!.containsKey('photo'), isFalse);
    expect((await db.doc('profiles/$uid').get()).data()!.containsKey('photo'), isFalse);
  });

  test('unggah gagal: PhotoUploadException, foto lama tetap dan tidak ada yang ditulis', () async {
    final db = await seeded();
    final app = connected(db, upload: (_) async => null);
    await expectLater(app.setProfilePhoto('mem:gagal'), throwsA(isA<PhotoUploadException>()));
    expect(app.me.photo, isNull);
    expect((await db.doc('profiles/$uid').get()).data()!.containsKey('photo'), isFalse);
  });

  test('profil publik hanya memuat alamat Cloudinary (kunci mem: tidak pernah ditulis)', () async {
    final db = await seeded();
    final app = connected(db);
    app.me.photo = 'mem:belum-diunggah';
    await FriendService(uid, db: db).publishProfile(app.me);
    expect((await db.doc('profiles/$uid').get()).data()!.containsKey('photo'), isFalse);
  });

  test('avatar akun lain (komentar, chat, anggota trip): foto dibaca dari profiles/{uid}', () async {
    final db = await seeded();
    await db.doc('profiles/ana').set({'name': 'Ana', 'handle': '@ana', 'handleLower': '@ana', 'bio': '', 'photo': url});
    connected(db);
    expect(Profiles.instance.photoOf('ana'), isNull, reason: 'belum dimuat');
    await settle();
    expect(Profiles.instance.photoOf('ana'), url);
  });

  testWidgets('Avatar dengan uid memakai foto dari direktori profil', (tester) async {
    await tester.pumpWidget(const Directionality(textDirection: TextDirection.ltr, child: Center(child: Avatar('Ana', uid: 'ana'))));
    expect(find.byType(Photo), findsNothing, reason: 'tanpa foto: inisial');
    Profiles.instance.put('ana', const ProfileInfo(photo: 'mem:ana'));
    await tester.pump();
    expect(find.byType(Photo), findsOneWidget);
  });
}
