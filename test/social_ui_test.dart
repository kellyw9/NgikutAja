// Tampilan sosial: angka ringkas, kotak masuk (belum dibaca), suka dengan ketuk dua kali, dan tab profil.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/core/colors.dart';
import 'package:ngikutaja/core/format.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/explore/itinerary_detail_page.dart';
import 'package:ngikutaja/features/explore/post_page.dart';
import 'package:ngikutaja/features/explore/reviews_page.dart';
import 'package:ngikutaja/features/friends/friends_pages.dart';
import 'package:ngikutaja/features/notifications/notifications_page.dart';
import 'package:ngikutaja/features/profile/profile_page.dart';
import 'package:ngikutaja/features/search/search_page.dart';
import 'package:ngikutaja/widgets/basics.dart';
import 'package:ngikutaja/features/service/social_service.dart';
import 'package:ngikutaja/widgets/social.dart';

AppState newState() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

Future<void> pump(WidgetTester tester, AppState s, Widget page) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(), home: page)));
  await tester.pump();
}

void main() {
  // Font asli supaya lebar teks sama dengan aplikasi (font tes bawaan jauh lebih lebar).
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  test('angka ringkas untuk suka dan adopsi', () {
    expect(compactCount(486), '486');
    expect(compactCount(1000), '1 rb');
    expect(compactCount(1240), '1,2 rb');
    expect(compactCount(11700), '11 rb');
    expect(compactCount(222000), '222 rb');
    expect(compactCount(1500000), '1,5 jt');
  });

  group('Kotak masuk', () {
    test('pesan terakhir dari ringkasan server, belum dibaca sampai chatnya dibuka', () {
      final s = newState();
      final ani = Person('Ani', '@ani', 0, 'ani');
      s.friends = [ani];
      expect(s.unreadChats, 0);
      // Ringkasan pesan terakhir seperti yang dipasang FriendService dari dokumen pertemanan.
      s.lastChats['ani'] = ChatMessage(id: 'x', from: 'ani', text: 'Jadi besok?', at: DateTime.now().subtract(const Duration(minutes: 1)));
      expect(s.lastMessageWith('ani')!.text, 'Jadi besok?');
      expect(s.isUnread('ani'), isTrue);
      expect(s.unreadChats, 1);
      s.markChatRead('ani');
      expect(s.isUnread('ani'), isFalse);
      expect(s.unreadChats, 0);
    });

    test('pesan dari diri sendiri tidak dihitung belum dibaca; yang terbaru dipakai', () {
      final s = newState();
      final ani = Person('Ani', '@ani', 0, 'ani');
      s.friends = [ani];
      final old = DateTime.now().subtract(const Duration(hours: 1));
      s.lastChats['ani'] = ChatMessage(id: 'x', from: 'ani', text: 'Lama', at: old);
      s.sendMessage(ani, 'Baru dari saya');
      expect(s.lastMessageWith('ani')!.text, 'Baru dari saya');
      expect(s.isUnread('ani'), isFalse);
    });

    testWidgets('baris percakapan menampilkan pesan terakhir dan titik belum dibaca', (tester) async {
      final s = newState();
      final ani = Person('Ani Lubis', '@ani', 0, 'ani');
      s.friends = [ani];
      s.lastChats['ani'] = ChatMessage(id: 'x', from: 'ani', text: 'Jadi ke Istana Maimun?', at: DateTime.now());
      await pump(tester, s, const ChatListPage());
      expect(find.text('Jadi ke Istana Maimun?'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Ani Lubis, pesan baru')), findsOneWidget);
    });
  });

  group('Suka', () {
    testWidgets('ketuk dua kali di foto menyukai, ketuk dua kali lagi tidak membatalkan', (tester) async {
      final s = newState();
      final it = s.itinerary('medan');
      s.liked.remove(it.id);
      final before = it.likes;
      await pump(tester, s, ItineraryDetailPage(it: it));
      final photo = find.byType(DoubleTapLike);
      await tester.tap(photo);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(photo);
      await tester.pump(const Duration(milliseconds: 400));
      expect(s.liked.contains(it.id), isTrue);
      expect(it.likes, before + 1);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(photo);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(photo);
      await tester.pump(const Duration(seconds: 1));
      expect(s.liked.contains(it.id), isTrue, reason: 'ketuk dua kali tidak pernah membatalkan suka');
      expect(it.likes, before + 1);
    });

    testWidgets('tombol hati menyukai dan membatalkan', (tester) async {
      final s = newState();
      final it = s.itinerary('medan');
      s.liked.remove(it.id);
      await pump(tester, s, ItineraryDetailPage(it: it));
      await tester.tap(find.byType(LikeButton));
      await tester.pump(const Duration(milliseconds: 500));
      expect(s.liked.contains(it.id), isTrue);
      await tester.tap(find.byType(LikeButton));
      await tester.pump(const Duration(milliseconds: 500));
      expect(s.liked.contains(it.id), isFalse);
    });
  });

  testWidgets('profil: tab Disimpan menampilkan itinerary di wishlist', (tester) async {
    final s = newState();
    final saved = s.itineraries.firstWhere((x) => s.wishlist.contains(x.id));
    await pump(tester, s, const Scaffold(body: ProfilePage()));
    expect(find.text(saved.title), findsNothing, reason: 'tab awal: itinerary milik sendiri');
    await tester.tap(find.bySemanticsLabel('Disimpan'));
    await tester.pump();
    expect(find.text(saved.title), findsOneWidget);
  });

  group('Komentar: suka dan edit', () {
    test('suka dan batal suka; hanya komentar sendiri yang bisa diedit', () {
      final s = newState();
      final it = s.itinerary('medan');
      final other = s.commentsOf(it).first;
      s.toggleCommentLike(it, other);
      expect(other.likedBy, contains(s.me.id));
      s.toggleCommentLike(it, other);
      expect(other.likedBy, isEmpty);
      s.editComment(it, other, 'Dibajak');
      expect(other.text, isNot('Dibajak'), reason: 'komentar orang lain tidak bisa diedit');

      s.addComment(it, 'Jam buka berapa?');
      final mine = s.commentsOf(it).last;
      s.editComment(it, mine, 'Jam buka Istana Maimun berapa?');
      expect(mine.text, 'Jam buka Istana Maimun berapa?');
      expect(mine.edited, isTrue);
    });

    test('tersimpan di Firestore: likedBy per akun, edit memberi editedAt', () async {
      final db = FakeFirebaseFirestore();
      final social = SocialService('ana01', db: db);
      final c = Comment(id: 'k1', uid: 'ana01', name: 'Ana', tint: 0, time: 'Baru saja', text: 'Halo', createdAt: DateTime(2026, 12, 8));
      await social.addComment('medan', c);
      await social.setCommentLike('k1', true);
      expect((await db.collection('comments').doc('k1').get()).data()!['likedBy'], {'ana01': true});
      c.text = 'Halo, diubah';
      await social.editComment(c);
      final doc = await db.collection('comments').doc('k1').get();
      expect(doc.data()!['text'], 'Halo, diubah');
      expect(doc.data()!['editedAt'], isNotNull);
      await social.setCommentLike('k1', false);
      final read = commentsFrom((await db.collection('comments').get()).docs).single;
      expect(read.likedBy, isEmpty);
      expect(read.edited, isTrue);
    });

    testWidgets('halaman komentar: hati menyukai, Edit mengisi kolom dan menyimpan', (tester) async {
      final s = newState();
      final it = s.itinerary('medan');
      s.addComment(it, 'Jam buka berapa?');
      await pump(tester, s, ReviewsPage(it: it, comments: true));
      await tester.tap(find.bySemanticsLabel(RegExp('^Suka komentar')).first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(s.commentsOf(it).first.likedBy, contains(s.me.id));

      await tester.tap(find.text('Edit'));
      await tester.pump();
      expect(find.text('Mengedit komentar'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Jam buka Istana Maimun berapa?');
      await tester.tap(find.bySemanticsLabel('Simpan komentar'));
      await tester.pump();
      expect(s.commentsOf(it).last.text, 'Jam buka Istana Maimun berapa?');
      expect(find.textContaining('(diedit)'), findsOneWidget);
    });
  });

  testWidgets('Cari tab Akun: temukan creator lalu ikuti', (tester) async {
    final s = newState();
    final c = s.itinerary('medan').creator;
    s.following.remove(c.id);
    await pump(tester, s, const Scaffold(body: SearchPage()));
    // Tab pencarian muncul setelah kolom cari diketuk.
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.tap(find.text('Akun'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'jalanjalan');
    await tester.pump(); // hasil akun muncul, pencarian ditunda sebentar
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text(c.name), findsOneWidget);
    await tester.tap(find.widgetWithText(NgButton, 'Ikuti'));
    await tester.pump();
    expect(s.isFollowing(c), isTrue);
    expect(find.widgetWithText(NgButton, 'Mengikuti'), findsOneWidget);
  });

  group('Notifikasi aktivitas', () {
    final now = DateTime(2026, 12, 8, 12);
    Activity like(String who, String it, DateTime at) => Activity(id: 'like_${it}_$who', kind: 'like', actorId: who, actorName: who, itineraryId: it, itineraryTitle: 'Medan', at: at);

    test('dikelompokkan per waktu; suka di itinerary yang sama digabung', () {
      final list = [
        like('Ani', 'medan', now.subtract(const Duration(hours: 1))),
        like('Budi', 'medan', now.subtract(const Duration(hours: 2))),
        like('Cici', 'medan', now.subtract(const Duration(hours: 3))),
        like('Dodi', 'toba', now.subtract(const Duration(hours: 4))),
        Activity(id: 'follow_Eka', kind: 'follow', actorId: 'Eka', actorName: 'Eka', at: now.subtract(const Duration(days: 1))),
        Activity(id: 'comment_1', kind: 'comment', actorId: 'Fani', actorName: 'Fani', itineraryId: 'medan', text: 'Mantap', at: now.subtract(const Duration(days: 3))),
        like('Gita', 'medan', now.subtract(const Duration(days: 20))),
      ];
      final sections = groupActivity(list, now);
      expect(sections.map((s) => s.$1), ['Hari ini', 'Kemarin', '7 hari terakhir', 'Sebelumnya']);
      final today = sections.first.$2;
      expect(today.length, 2, reason: 'tiga suka di Medan jadi satu baris, suka di Toba terpisah');
      expect(actorsText(today.first.items), 'Ani, Budi, dan 1 lainnya');
      expect(actorsText(today.last.items), 'Dodi');
      expect(actorsText([today.first.items[0], today.first.items[1]]), 'Ani dan Budi');
    });

    testWidgets('halaman: suka digabung, Ikuti balik, dan semua ditandai dibaca', (tester) async {
      final s = newState()..notifications = [];
      final it = s.itinerary('medan');
      final t = DateTime.now();
      s.activity = [
        Activity(id: 'l1', kind: 'like', actorId: 'ani01', actorName: 'Ani', itineraryId: it.id, itineraryTitle: it.title, at: t),
        Activity(id: 'l2', kind: 'like', actorId: 'budi02', actorName: 'Budi', itineraryId: it.id, itineraryTitle: it.title, at: t.subtract(const Duration(minutes: 5))),
        Activity(id: 'f1', kind: 'follow', actorId: 'cici03', actorName: 'Cici', at: t.subtract(const Duration(minutes: 9))),
      ];
      final read = <String>[];
      s.onActivityRead = read.addAll;
      expect(s.hasUnread, isTrue);
      await pump(tester, s, const NotificationsPage());
      await tester.pump();
      expect(find.textContaining('menyukai "${it.title}"', findRichText: true), findsOneWidget);
      expect(find.textContaining('Ani dan Budi', findRichText: true), findsOneWidget);
      expect(read.toSet(), {'l1', 'l2', 'f1'});
      expect(s.hasUnread, isFalse);
      await tester.tap(find.widgetWithText(NgButton, 'Ikuti balik'));
      await tester.pump();
      expect(s.following, contains('cici03'));
      expect(find.widgetWithText(NgButton, 'Mengikuti'), findsOneWidget);
    });

    testWidgets('ketuk notif suka membuka postingannya', (tester) async {
      final s = newState()..notifications = [];
      final it = s.itinerary('medan');
      s.activity = [Activity(id: 'like_x', kind: 'like', actorId: 'ani01', actorName: 'Ani', itineraryId: it.id, itineraryTitle: it.title, at: DateTime.now())];
      await pump(tester, s, const NotificationsPage());
      await tester.pump();
      await tester.tap(find.textContaining('menyukai', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.byType(PostPage), findsOneWidget);
      expect(find.byType(ItineraryDetailPage), findsNothing);
    });

    testWidgets('ketuk notif komentar membuka komentarnya dan menyorotnya', (tester) async {
      final s = newState()..notifications = [];
      final it = s.itinerary('medan');
      s.comments[it.id] = [
        Comment(id: 'k1', name: 'Budi', tint: 1, time: '1 jam', text: 'Komentar lain'),
        Comment(id: 'k9', name: 'Ani', tint: 0, time: 'Baru saja', text: 'Jam buka Istana Maimun?'),
      ];
      s.activity = [
        Activity(id: 'comment_k9', kind: 'comment', actorId: 'ani01', actorName: 'Ani', itineraryId: it.id, itineraryTitle: it.title, text: 'Jam buka Istana Maimun?', at: DateTime.now()),
      ];
      await pump(tester, s, const NotificationsPage());
      await tester.pump();
      await tester.tap(find.textContaining('Jam buka Istana Maimun?', findRichText: true));
      await tester.pumpAndSettle();
      final page = tester.widget<ReviewsPage>(find.byType(ReviewsPage));
      expect(page.comments, isTrue);
      expect(page.focusComment, 'k9');
      await tester.pump(const Duration(milliseconds: 100));
      final box = tester.widget<AnimatedContainer>(find.ancestor(of: find.text('Jam buka Istana Maimun?'), matching: find.byType(AnimatedContainer)).first);
      expect((box.decoration as BoxDecoration?)?.color, AppColors.tealPale, reason: 'komentar tujuan disorot');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });
  });
}
