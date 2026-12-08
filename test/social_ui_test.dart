// Tampilan sosial: angka ringkas, kotak masuk (belum dibaca), suka dengan ketuk dua kali, dan tab profil.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/core/format.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/explore/itinerary_detail_page.dart';
import 'package:ngikutaja/features/friends/friends_pages.dart';
import 'package:ngikutaja/features/profile/profile_page.dart';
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
}
