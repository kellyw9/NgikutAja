// Cerita (story) dan beranda Explore: urutan deretan cerita, masa berlaku 24 jam, simpan di Firestore,
// pemutar layar penuh, dan balasan cerita lewat chat.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/data/services.dart';
import 'package:ngikutaja/features/explore/explore_page.dart';
import 'package:ngikutaja/features/service/social_service.dart';
import 'package:ngikutaja/features/stories/story_pages.dart';

AppState demo() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

Future<void> pump(WidgetTester tester, AppState s, Widget page) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(), home: page)));
  await tester.pump();
}

Story story(String id, String uid, {Duration ago = const Duration(hours: 1), String text = ''}) =>
    Story(id: id, uid: uid, name: uid, photo: 'toba', text: text, at: DateTime(2026, 11, 4, 9, 41).subtract(ago));

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Deretan cerita', () {
    test('cerita sendiri dulu, lalu yang belum dilihat; kedaluwarsa dan orang luar tidak ikut', () {
      final s = demo();
      final kevin = s.friends[0].id, sari = s.friends[1].id;
      s.applyStories([
        story('a', kevin, ago: const Duration(hours: 3)),
        story('b', sari, ago: const Duration(hours: 1)),
        story('c', s.me.id, ago: const Duration(hours: 2)),
        story('d', 'orangLain'),
        story('e', kevin, ago: const Duration(hours: 30)),
      ]);
      s.markStorySeen(s.stories.firstWhere((x) => x.id == 'b'));
      final groups = s.storyGroups();
      expect(groups.map((g) => g.first.uid), [s.me.id, kevin, sari]);
      expect(groups[1].map((x) => x.id), ['a'], reason: 'cerita lebih dari 24 jam tidak tampil');
    });

    test('bagikan tanpa server langsung tampil; hapus hanya cerita sendiri', () async {
      final s = demo();
      await s.postStory(PhotoStore.put(Uint8List.fromList([1, 2])), 'Halo Toba');
      final mine = s.stories.last;
      expect(mine.uid, s.me.id);
      expect(mine.text, 'Halo Toba');
      expect(mine.expiresAt.difference(mine.at), Story.storyLife);
      final theirs = s.stories.firstWhere((x) => x.uid != s.me.id);
      s.deleteStory(theirs);
      expect(s.stories, contains(theirs));
      s.deleteStory(mine);
      expect(s.stories, isNot(contains(mine)));
    });

    test('tersimpan di Firestore: foto diunggah dulu, berlaku 24 jam', () async {
      final db = FakeFirebaseFirestore();
      final s = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
        ..onboarded = true
        ..signInExternal(uid: 'ana01', name: 'Ana', handle: '@ana');
      s.onUploadMedia = (bytes, kind) async => 'https://res.cloudinary.com/x/image/upload/s.jpg';
      final social = SocialService('ana01', db: db)..watchStories(s);
      await s.postStory(PhotoStore.put(Uint8List.fromList([1])), 'Pagi');
      final doc = (await db.collection('stories').get()).docs.single.data();
      expect(doc['photo'], 'https://res.cloudinary.com/x/image/upload/s.jpg');
      expect(doc['text'], 'Pagi');
      expect(doc['uid'], 'ana01');
      final read = storiesFrom((await db.collection('stories').get()).docs).single;
      expect(read.expiresAt.isAfter(DateTime.now().add(const Duration(hours: 23))), isTrue);
      SocialService.stopAll();
      expect(social.uid, 'ana01');
    });

    test('tanpa server foto, cerita gagal dibagikan (bukan diam-diam hilang)', () async {
      final s = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
        ..onboarded = true
        ..signInExternal(uid: 'ana01', name: 'Ana', handle: '@ana');
      SocialService('ana01', db: FakeFirebaseFirestore()).watchStories(s);
      expect(s.postStory(PhotoStore.put(Uint8List.fromList([1])), ''), throwsA(isA<StateError>()));
      SocialService.stopAll();
    });
  });

  group('Beranda dan pemutar', () {
    testWidgets('Explore: Cerita Anda dan cerita teman di atas, postingan di bawah', (tester) async {
      final s = demo();
      await pump(tester, s, const Scaffold(body: ExplorePage()));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Cerita Anda'), findsOneWidget);
      expect(find.text('Kevin'), findsOneWidget);
      expect(find.text('Sari'), findsOneWidget);
      expect(find.byType(PostCard), findsWidgets, reason: 'itinerary milik sendiri tampil di beranda');
    });

    testWidgets('pemutar: teks cerita, ketuk kanan ke foto berikutnya, balasan jadi pesan chat', (tester) async {
      final s = demo();
      final groups = s.storyGroups();
      final kevin = groups.indexWhere((g) => g.first.uid == 'kevintbn');
      await pump(tester, s, StoryViewerPage(groups: groups, start: kevin));
      expect(find.text('Pagi di Danau Toba'), findsOneWidget);
      await tester.tapAt(const Offset(350, 400));
      await tester.pump();
      expect(find.text('Pagi di Danau Toba'), findsNothing, reason: 'pindah ke foto kedua Kevin');
      expect(s.seenStories, contains('cs1'));

      await tester.enterText(find.byType(TextField), 'Keren, di mana ini?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      final last = s.chatWith('kevintbn').last;
      expect(last.text, 'Keren, di mana ini?');
      expect(last.reply?.id, 'cs2');
      expect(last.reply?.text, 'Cerita');
      await tester.pump(const Duration(seconds: 10));
    });
  });
}
