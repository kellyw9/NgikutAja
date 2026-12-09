// Musik cerita dari link YouTube: membaca link, memotong bagian lagu, stiker di editor,
// dan lama cerita yang mengikuti panjang bagian lagu.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/stories/story_music.dart';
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

StoryItem music({int start = 30, int end = 40}) =>
    StoryItem(type: 'music', data: {'id': 'dQw4w9WgXcQ', 'title': 'Lagu Perjalanan', 'author': 'Band Uji', 'start': start, 'end': end});

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Link YouTube', () {
    test('id dibaca dari berbagai bentuk link', () {
      const id = 'dQw4w9WgXcQ';
      for (final link in [
        'https://www.youtube.com/watch?v=$id',
        'https://youtu.be/$id?si=abc',
        'youtube.com/shorts/$id',
        'https://m.youtube.com/watch?v=$id&t=42',
        'https://music.youtube.com/watch?v=$id&list=RD',
        'https://www.youtube.com/embed/$id',
        id,
      ]) {
        expect(youtubeId(link), id, reason: link);
      }
      expect(youtubeId('https://vimeo.com/123456'), isNull);
      expect(youtubeId('https://youtube.com/watch?v=pendek'), isNull);
      expect(youtubeId('lagu bagus'), isNull);
    });

    test('detik awal ikut dari link', () {
      expect(youtubeStart('https://youtu.be/dQw4w9WgXcQ?t=75'), 75);
      expect(youtubeStart('https://youtube.com/watch?v=dQw4w9WgXcQ&t=1m15s'), 75);
      expect(youtubeStart('https://youtu.be/dQw4w9WgXcQ'), 0);
    });

    test('judul dari oEmbed; video yang tidak boleh disematkan ditolak dengan pesan jelas', () async {
      final ok = MockClient((r) async {
        expect(r.url.host, 'www.youtube.com');
        expect(r.url.path, '/oembed');
        return http.Response('{"title":"Lagu Perjalanan","author_name":"Band Uji"}', 200);
      });
      final info = await fetchYoutubeInfo('dQw4w9WgXcQ', client: ok);
      expect(info.title, 'Lagu Perjalanan');
      expect(info.author, 'Band Uji');

      final blocked = MockClient((r) async => http.Response('Unauthorized', 401));
      await expectLater(
        fetchYoutubeInfo('dQw4w9WgXcQ', client: blocked),
        throwsA(isA<YoutubeProblem>().having((e) => e.message, 'pesan', contains('tidak mengizinkan'))),
      );
    });

    test('lama cerita mengikuti bagian lagu, dibatasi 5 sampai 15 detik', () {
      Story story(List<StoryItem> items) => Story(id: 'x', uid: 'u', name: 'U', photo: 'toba', at: DateTime(2026, 11, 4), items: items);
      expect(storyLength(story([music(start: 30, end: 40)])), const Duration(seconds: 10));
      expect(storyLength(story([music(start: 0, end: 60)])), const Duration(seconds: musicMax));
      expect(storyLength(story([])), const Duration(seconds: 6));
    });
  });

  group('Pemilih musik', () {
    testWidgets('link salah ditolak; link benar memunculkan pilihan bagian lagu', (tester) async {
      final s = demo();
      StoryItem? picked;
      await pump(
        tester,
        s,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () async => picked = await pickMusic(context), child: const Text('musik')),
          ),
        ),
      );
      await tester.tap(find.text('musik'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'bukan link');
      await tester.tap(find.text('Cari video'));
      await tester.pump();
      expect(find.textContaining('bukan link video YouTube'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'https://youtu.be/dQw4w9WgXcQ?t=20');
      await tester.tap(find.text('Cari video'));
      await tester.pumpAndSettle();
      expect(find.text('0:20 sampai 0:35'), findsOneWidget);

      await tester.tap(find.text('10 detik'));
      await tester.pump();
      expect(find.text('0:20 sampai 0:30'), findsOneWidget);

      await tester.tap(find.text('Pakai bagian ini'));
      await tester.pumpAndSettle();
      expect(picked?.type, 'music');
      expect(picked?.data['id'], 'dQw4w9WgXcQ');
      expect(picked?.data['start'], 20);
      expect(picked?.data['end'], 30);
    });
  });

  group('Stiker musik', () {
    testWidgets('editor punya tombol musik; pemutar menampilkan stiker dan judul lagunya', (tester) async {
      final s = demo();
      await pump(tester, s, const StoryEditorPage());
      expect(find.bySemanticsLabel('Musik dari YouTube'), findsOneWidget);

      final kevin = s.friends[0];
      s.applyStories([
        Story(id: 'mm', uid: kevin.id, name: kevin.name, photo: 'toba', at: DateTime(2026, 11, 4, 9), items: [music()]),
      ]);
      await pump(tester, s, StoryViewerPage(groups: s.storyGroups(), start: 0));
      expect(find.byType(MusicSticker), findsOneWidget);
      // Cerita dibuka: stiker langsung menjadi pemutar, sisinya tidak boleh di bawah 200 x 200.
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('^Musik: Lagu Perjalanan, 0:30 sampai 0:40')), findsOneWidget);
      final size = tester.getSize(find.byType(MusicSticker));
      expect(size.width, greaterThanOrEqualTo(musicPlayerMin));
      expect(size.height, greaterThan(musicPlayerMin));
    });

    testWidgets('di editor stiker musik tetap kecil seperti stiker musik Instagram', (tester) async {
      final s = demo();
      await pump(tester, s, Scaffold(body: Center(child: MusicSticker(music(), w: 390))));
      expect(find.bySemanticsLabel(RegExp('^Musik: Lagu Perjalanan')), findsOneWidget);
      expect(tester.getSize(find.byType(MusicSticker)).height, lessThan(80));
      expect(find.text('Band Uji'), findsOneWidget);
    });

    testWidgets('cerita bermusik menunggu lagu berjalan (tidak pindah sendiri)', (tester) async {
      final s = demo();
      final kevin = s.friends[0];
      s.applyStories([
        Story(id: 'm1', uid: kevin.id, name: kevin.name, photo: 'toba', at: DateTime(2026, 11, 4, 9), items: [music()]),
        Story(id: 'm2', uid: kevin.id, name: kevin.name, photo: 'toba', at: DateTime(2026, 11, 4, 9, 5), text: 'Cerita berikutnya'),
      ]);
      await pump(tester, s, StoryViewerPage(groups: s.storyGroups(), start: 0));
      // Pemutar terbuka sendiri; waktu cerita berhenti sampai lagu benar-benar berjalan.
      await tester.pump();
      await tester.pump(const Duration(seconds: 30));
      expect(find.byType(MusicSticker), findsOneWidget);
      expect(find.text('Cerita berikutnya'), findsNothing);
    });
  });
}
