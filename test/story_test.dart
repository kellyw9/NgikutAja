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
      await s.postStory(photoKey: PhotoStore.put(Uint8List.fromList([1, 2])), caption: 'Halo Toba');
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
      await s.postStory(photoKey: PhotoStore.put(Uint8List.fromList([1])), caption: 'Pagi', items: [StoryItem(type: 'text', data: {'text': 'Hai'})]);
      final doc = (await db.collection('stories').get()).docs.single.data();
      expect(doc['photo'], 'https://res.cloudinary.com/x/image/upload/s.jpg');
      expect(doc['text'], 'Pagi');
      expect(doc['uid'], 'ana01');
      expect(doc['audience'], 'all');
      expect(((doc['items'] as List).single as Map)['type'], 'text');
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
      expect(s.postStory(photoKey: PhotoStore.put(Uint8List.fromList([1]))), throwsA(isA<StateError>()));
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

  group('Editor dan stiker', () {
    test('hiasan tersimpan dan terbaca utuh', () {
      final it = StoryItem(type: 'poll', x: .3, y: .7, scale: 1.4, rotation: .2, data: {'question': 'Ikut?', 'options': ['Ikut', 'Lain kali']});
      final back = StoryItem.fromMap(it.toMap())!;
      expect(back.type, 'poll');
      expect(back.x, .3);
      expect(back.scale, 1.4);
      expect(back.data['options'], ['Ikut', 'Lain kali']);
      expect(StoryItem.fromMap({'x': 1}), isNull);
    });

    test('Teman Dekat hanya tampil untuk teman; cerita teks memakai latar warna', () async {
      final s = demo();
      final kevin = s.friends[0];
      s.applyStories([
        Story(id: 'k1', uid: kevin.id, name: kevin.name, photo: '', background: 0xFF258C9B, audience: 'friends', at: DateTime(2026, 11, 4, 9)),
        Story(id: 'x1', uid: 'putrihsb', name: 'Putri', photo: 'toba', audience: 'friends', at: DateTime(2026, 11, 4, 9)),
      ]);
      s.following.add('putrihsb');
      final ids = s.storiesByAuthor().values.expand((x) => x).map((x) => x.id);
      expect(ids, ['k1'], reason: 'Putri bukan teman: cerita Teman Dekat-nya tidak tampil');
      await s.postStory(background: 0xFF0C4A57, items: [StoryItem(type: 'text', data: {'text': 'Halo'})], audience: 'friends');
      final mine = s.stories.last;
      expect(mine.photo, '');
      expect(mine.background, 0xFF0C4A57);
      expect(mine.closeFriends, isTrue);
    });

    test('Teman Dekat tersimpan di koleksi terpisah; polling dan jawaban tersimpan', () async {
      final db = FakeFirebaseFirestore();
      final s = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
        ..onboarded = true
        ..signInExternal(uid: 'ana01', name: 'Ana', handle: '@ana');
      SocialService('ana01', db: db).watchStories(s);
      await s.postStory(background: 0xFF0C4A57, items: [StoryItem(type: 'question', data: {'prompt': 'Tanya aku'})], audience: 'friends');
      final close = await db.collection('closeStories').get();
      expect(close.docs.single.data()['audience'], 'friends');
      expect((await db.collection('stories').get()).docs, isEmpty);

      final other = Story(id: 'p1', uid: 'budi02', name: 'Budi', photo: 'toba', at: DateTime(2026, 11, 4, 9));
      s.voteStory(other, poll: 1);
      s.answerStory(other, 'Bika Ambon');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await db.collection('stories').doc('p1').collection('votes').doc('ana01').get()).data()!['poll'], 1);
      expect((await db.collection('stories').doc('p1').collection('answers').doc('ana01').get()).data()!['text'], 'Bika Ambon');
      expect(s.myVote(other)?.poll, 1);
      SocialService.stopAll();
    });

    testWidgets('editor: tulis teks (Aa) lalu bagikan ke Cerita Anda', (tester) async {
      final s = demo();
      final before = s.stories.length;
      await pump(tester, s, const StoryEditorPage());
      await tester.tap(find.bySemanticsLabel('Tambah teks'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'Sampai di Toba');
      await tester.tap(find.text('Selesai'));
      await tester.pump();
      expect(find.text('Sampai di Toba'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('^Bagikan ke Cerita Anda')));
      await tester.pumpAndSettle();
      expect(s.stories.length, before + 1);
      expect(s.stories.last.items.single.str('text'), 'Sampai di Toba');
      expect(s.stories.last.audience, 'all');
    });

    testWidgets('pemutar: pilih di polling lalu persentase tampil', (tester) async {
      final s = demo();
      final kevin = s.friends[0];
      s.applyStories([
        Story(
          id: 'pp',
          uid: kevin.id,
          name: kevin.name,
          photo: 'toba',
          at: DateTime(2026, 11, 4, 9),
          items: [StoryItem(type: 'poll', data: {'question': 'Ikut ke Toba?', 'options': ['Ikut', 'Lain kali']})],
        ),
      ]);
      await pump(tester, s, StoryViewerPage(groups: s.storyGroups(), start: 0));
      expect(find.text('Ikut ke Toba?'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Pilih Ikut'));
      await tester.pump();
      expect(s.myVote(s.stories.single)?.poll, 0);
      expect(find.textContaining('100%'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });
  });
}
