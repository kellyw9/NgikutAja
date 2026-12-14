// Tamu (masuk tanpa login) tidak boleh menulis apa pun ke server, termasuk lewat hook
// layanan yang masih terpasang dari akun yang baru saja keluar.
import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/explore/post_page.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/service/friend_service.dart';
import 'package:ngikutaja/features/service/invite_service.dart';
import 'package:ngikutaja/features/service/social_service.dart';

const uid = 'ujiTamu00001';

/// Server menolak semua tulisan tanpa login, seperti firestore.rules.
const rules = '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /{document=**} {
      allow read: if true;
      allow write: if request.auth != null;
    }
  }
}
''';

/// Akun yang masuk, layanannya disambungkan, lalu keluar dan memilih "Lihat-lihat dulu" (tamu).
AppState guestAfterLogout(FakeFirebaseFirestore db) {
  final app = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
    ..onboarded = true
    ..signInExternal(uid: uid, name: 'Uji Tamu', handle: '@ujitamu');
  DataService(uid, db: db).connect(app);
  SocialService(uid, db: db)
    ..connect(app)
    ..watchStories(app);
  FriendService(uid, db: db).connect(app);
  InviteService(uid, db: db).connect(app);
  app
    ..logout()
    ..browseAsGuest();
  return app;
}

/// Semua dokumen di Firestore palsu. Koleksi kosong (dari pemantau yang hanya membaca) tidak dihitung.
Map<String, dynamic> everything(FakeFirebaseFirestore db) => {
  for (final e in (jsonDecode(db.dump()) as Map<String, dynamic>).entries)
    if ((e.value as Map).isNotEmpty) e.key: e.value,
};

void main() {
  tearDown(SocialService.stopAll);

  /// Pesan yang dicatat (showSyncMessage selalu mencatat pesannya lewat debugPrint).
  final logs = <String>[];
  void captureLogs() {
    final original = debugPrint;
    logs.clear();
    debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
    addTearDown(() => debugPrint = original);
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('tamu membuka itinerary, menyukai, wishlist, dan melihat cerita: tidak ada yang ditulis', () async {
    captureLogs();
    final db = FakeFirebaseFirestore();
    final app = guestAfterLogout(db);
    expect(app.guest, isTrue);
    expect(app.writesAs(uid), isFalse);

    final it = app.itinerary('toba');
    app
      ..openItinerary(it)
      ..toggleLike(it)
      ..toggleWish(it.id)
      ..toggleFollow(it.creator)
      ..markStorySeen(Story(id: 's1', uid: 'orangLain', name: 'Lain', handle: '@lain', tint: 0, photo: 'x', at: DateTime(2026, 11, 4)));
    app.onActivityVisibility?.call(true);
    app.onProfileChanged?.call(app.me);
    app.onPhoneChanged?.call('08123456789');
    await settle();

    expect(everything(db), isEmpty);
    expect(logs.where((m) => m.contains('Perubahan belum tersimpan ke server')), isEmpty);
  });

  test('akun yang masih masuk tetap menulis (penjaga tidak memblokir akun sendiri)', () async {
    final db = FakeFirebaseFirestore();
    final app = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
      ..onboarded = true
      ..signInExternal(uid: uid, name: 'Uji Tamu', handle: '@ujitamu');
    SocialService(uid, db: db).connect(app);
    app.openItinerary(app.itinerary('toba'));
    await settle();
    expect((await db.doc('sampleStats/toba').get()).data()?['views'], 1);
  });

  testWidgets('tamu membuka postingan: tidak ada snack "Perubahan belum tersimpan" yang menutupi tombol', (tester) async {
    final db = FakeFirebaseFirestore(securityRules: rules);
    final app = guestAfterLogout(db);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        state: app,
        child: MaterialApp(theme: buildTheme(), scaffoldMessengerKey: syncMessengerKey, home: PostPage(items: [app.itinerary('toba')])),
      ),
    );
    await tester.runAsync(settle);
    await tester.pump();

    expect(find.textContaining('Perubahan belum tersimpan'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Jadwal dan rute'), findsOneWidget);
    expect(everything(db), isEmpty);
  });
}
