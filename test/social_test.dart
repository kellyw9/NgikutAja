// Tes fitur Anggota 6: like, dilihat, komentar, rating dan ulasan, serta penyimpanannya di Firestore.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/explore/reviews_page.dart';
import 'package:ngikutaja/features/service/social_service.dart';
import 'package:ngikutaja/widgets/basics.dart';

/// Akun contoh Dinda (data di memori): trip Toba berjalan, trip Jogja selesai, trip Medan belum berangkat.
AppState dinda() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

/// Akun Firebase kosong dengan uid [uid].
AppState account(String uid) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: 'Uji Sosial', handle: '@ujisosial');

/// Uid uji (uid Firebase asli 28 karakter; kode akun memakai 5 karakter pertamanya).
const uid = 'ujiSosial0001';

/// Biarkan event stream Firestore palsu terkirim.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  tearDown(SocialService.stopAll);

  group('Like dan dilihat', () {
    test('like menambah angka, like lagi membatalkan', () {
      final app = dinda();
      final it = app.itinerary('medan');
      final calls = <bool>[];
      app.onLikeChanged = (_, on) => calls.add(on);
      app.toggleLike(it);
      expect(it.likes, 487);
      expect(app.liked, contains('medan'));
      app.toggleLike(it);
      expect(it.likes, 486);
      expect(calls, [true, false]);
    });

    test('dilihat dihitung sekali per sesi dan tidak untuk itinerary sendiri', () {
      final app = dinda();
      final opened = <bool>[];
      app.onItineraryOpened = (_, countView) => opened.add(countView);
      final medan = app.itinerary('medan');
      app.openItinerary(medan);
      app.openItinerary(medan);
      app.openItinerary(app.itinerary('samosirmotor')); // milik Dinda
      app.openItinerary(app.itinerary('toba'), view: false); // dari Trip Recap
      expect(medan.views, 1);
      expect(opened, [true, false, false, false]);
    });
  });

  group('Rating dan ulasan', () {
    test('hanya yang sudah menjalankan trip yang boleh mengulas', () {
      final app = dinda();
      expect(app.reviewAccess(app.itinerary('jogja')).allowed, isTrue); // trip selesai
      expect(app.reviewAccess(app.itinerary('toba')).allowed, isTrue); // trip berjalan
      final medan = app.reviewAccess(app.itinerary('medan')); // baru diadopsi, belum berangkat
      expect(medan.allowed, isFalse);
      expect(medan.reason, contains('setelah kamu menjalankan trip'));
      expect(app.reviewAccess(app.itinerary('samosirmotor')).allowed, isFalse); // milik sendiri
      app.loggedIn = false;
      expect(app.reviewAccess(app.itinerary('jogja')).reason, contains('Masuk'));
    });

    test('label Terverifikasi kalau check-in di lebih dari separuh tempat', () {
      final app = dinda();
      final jogja = app.reviewAccess(app.itinerary('jogja')); // 10 dari 11
      final toba = app.reviewAccess(app.itinerary('toba')); // 2 dari 8
      expect((jogja.visited, jogja.places, jogja.verified), (10, 11, true));
      expect((toba.visited, toba.places, toba.verified), (2, 8, false));
    });

    test('tulis, ubah, dan hapus ulasan mengubah rata-rata dengan benar', () {
      final app = dinda();
      final it = app.itinerary('jogja'); // bawaan 4,7 dari 58 ulasan
      app.saveReview(it, 5, 'Rutenya hemat dan gampang diikuti.');
      expect(it.reviews, 59);
      expect(it.rating, closeTo((4.7 * 58 + 5) / 59, 1e-9));
      expect(app.myReview(it)!.verified, isTrue);
      expect(app.reviewsOf(it).first.stars, 5);

      app.saveReview(it, 3, 'Setelah dipikir lagi, hari ketiga terlalu padat.');
      expect(it.reviews, 59);
      expect(it.rating, closeTo((4.7 * 58 + 3) / 59, 1e-9));
      expect(app.reviewsOf(it).where((r) => r.uid == app.me.id).length, 1);

      app.deleteReview(it);
      expect(it.reviews, 58);
      expect(it.rating, closeTo(4.7, 1e-9));
      expect(app.myReview(it), isNull);
    });

    test('sebaran bintang ikut menghitung ulasan pengguna', () {
      final app = dinda();
      final it = app.itinerary('medan');
      app.applyReviews('medan', [Review(name: 'A', tint: 0, stars: 5, date: 'Nov 2026', text: 'Bagus sekali', uid: 'a')]);
      expect(app.ratingDistOf(it)![5], 28);
      expect(app.ratingDistOf(app.itinerary('toba')), isNull); // itinerary contoh tanpa data sebaran
    });
  });

  group('Komentar', () {
    test('komentar sendiri bisa dihapus, komentar orang lain tidak', () {
      final app = dinda();
      final it = app.itinerary('medan');
      final before = app.commentsOf(it).length;
      app.addComment(it, 'Parkir mobil di Istana Maimun ada?');
      final mine = app.commentsOf(it).last;
      expect(app.isMine(mine), isTrue);
      expect(app.isMine(app.commentsOf(it).first), isFalse); // komentar contoh
      app.deleteComment(it, app.commentsOf(it).first);
      expect(app.commentsOf(it).length, before + 1);
      app.deleteComment(it, mine);
      expect(app.commentsOf(it).length, before);
    });
  });

  group('Penyimpanan Firestore (SocialService)', () {
    test('like tersimpan per akun dan menambah angka gabungan', () async {
      final db = FakeFirebaseFirestore();
      final app = account(uid);
      SocialService(uid, db: db).connect(app);
      final it = app.itinerary('medan');
      app.toggleLike(it);
      await settle();
      expect((await db.doc('users/$uid/likes/medan').get()).exists, isTrue);
      expect((await db.doc('sampleStats/medan').get()).data()!['likes'], 1);
      app.toggleLike(it);
      await settle();
      expect((await db.doc('users/$uid/likes/medan').get()).exists, isFalse);
      expect((await db.doc('sampleStats/medan').get()).data()!['likes'], 0);
    });

    test('ulasan yang ditulis ulang tidak dihitung dua kali', () async {
      final db = FakeFirebaseFirestore();
      final s = SocialService(uid, db: db);
      Review r(int stars) => Review(name: 'Uji', tint: 0, stars: stars, date: 'Nov 2026', text: 'Ulasan uji coba', uid: uid);
      // HP belum tahu ada ulasan lama (old: null), misalnya karena belum sempat dimuat.
      await s.saveReview('jogja', r(5), null, remote: false);
      await s.saveReview('jogja', r(4), null, remote: false);
      final stats = (await db.doc('sampleStats/jogja').get()).data()!;
      expect((stats['ratingSum'], stats['ratingCount']), (4, 1));
      await s.deleteReview('jogja', r(4), remote: false);
      final after = (await db.doc('sampleStats/jogja').get()).data()!;
      expect((after['ratingSum'], after['ratingCount']), (0, 0));
      expect((await db.doc('reviews/jogja_$uid').get()).exists, isFalse);
    });

    test('ulasan menyimpan trip penulis untuk dicek security rules', () async {
      final db = FakeFirebaseFirestore();
      final app = dinda();
      SocialService(uid, db: db).connect(app);
      final it = app.itinerary('jogja');
      final trip = app.reviewAccess(it).trip!;
      app.saveReview(it, 5, 'Rutenya hemat dan gampang diikuti.');
      await settle();
      final saved = (await db.doc('reviews/jogja_$uid').get()).data()!;
      expect(saved['tripId'], trip.id);
      expect(trip.from!.id, 'jogja');
    });

    test('membuka itinerary menambah dilihat dan memuat komentar serta ulasan', () async {
      final db = FakeFirebaseFirestore();
      final app = account(uid);
      final s = SocialService(uid, db: db)..connect(app);
      final it = app.itinerary('toba');
      await db.collection('comments').doc('c1').set({
        'itineraryId': 'toba',
        'uid': 'u2',
        'name': 'Rina',
        'text': 'Kapal jam 7 ada?',
        'creator': false,
      });
      await s.saveReview(
        'toba',
        Review(name: 'Rina', tint: 0, stars: 4, date: 'Okt 2026', text: 'Holbung cerah, mantap.', uid: 'u2', verified: true),
        null,
        remote: false,
      );

      app.openItinerary(it);
      await settle();
      expect((await db.doc('sampleStats/toba').get()).data()!['views'], 1);
      expect(app.commentsOf(it).map((c) => c.text), contains('Kapal jam 7 ada?'));
      expect(app.reviewsOf(it).single.verified, isTrue);

      app.addComment(it, 'Bisa naik motor dari Tuktuk.');
      await settle();
      final saved = await db.collection('comments').where('itineraryId', isEqualTo: 'toba').get();
      expect(saved.docs.length, 2);
    });

    test('memuat like milik akun dan angka gabungan dari server', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('users/$uid/likes/bali').set({'createdAt': DateTime(2026)});
      await db.doc('sampleStats/medan').set({'likes': 3, 'views': 12, 'ratingSum': 9, 'ratingCount': 2});
      final app = account(uid);
      await SocialService(uid, db: db).load(app);
      await settle();
      final medan = app.itinerary('medan');
      expect(app.liked, {'bali'});
      expect((medan.likes, medan.views, medan.reviews), (489, 12, 38));
      expect(medan.rating, closeTo((4.8 * 36 + 9) / 38, 1e-9));
    });
  });

  group('Layar ulasan', () {
    setUpAll(() async {
      final loader = FontLoader('PlusJakartaSans');
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
      }
      await loader.load();
    });

    testWidgets('tulis ulasan dari halaman ulasan lalu hapus komentar sendiri', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final app = dinda();
      final it = app.itinerary('jogja');
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            theme: buildTheme(),
            home: ReviewsPage(it: it),
          ),
        ),
      );

      await tester.tap(find.widgetWithText(NgButton, 'Tulis ulasan'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NgButton, 'Kirim ulasan'));
      await tester.pump();
      expect(find.text('Pilih rating dulu'), findsOneWidget);
      expect(find.text('Tulis minimal 10 karakter'), findsOneWidget);

      await tester.tap(find.byTooltip('Beri 5 bintang'));
      await tester.enterText(find.byType(TextField).last, 'Trans Jogja memang paling hemat.');
      await tester.tap(find.widgetWithText(NgButton, 'Kirim ulasan'));
      await tester.pumpAndSettle();
      expect(find.text('Ulasanmu'), findsOneWidget);
      expect(find.text('Terverifikasi'), findsOneWidget);
      expect(app.myReview(it)!.stars, 5);
      expect(it.reviews, 59);

      await tester.tap(find.text('Komentar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Halte Malioboro ramai jam berapa?');
      await tester.tap(find.byTooltip('Kirim komentar'));
      await tester.pumpAndSettle();
      expect(find.text('Halte Malioboro ramai jam berapa?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextLink, 'Hapus'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NgButton, 'Hapus komentar'));
      await tester.pumpAndSettle();
      expect(find.text('Halte Malioboro ramai jam berapa?'), findsNothing);
    });
  });
}
