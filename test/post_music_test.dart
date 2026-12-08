// Musik postingan dari Jamendo: membaca katalog, memilih bagian lagu, menyimpan ke Firestore,
// dan menampilkan baris lagu beserta kredit Jamendo di postingan.
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/features/create/post_music_picker.dart';
import 'package:ngikutaja/features/explore/explore_page.dart' show PostCard;
import 'package:ngikutaja/features/explore/post_page.dart';
import 'package:ngikutaja/features/explore/post_sound.dart';
import 'package:ngikutaja/features/service/clip_player.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/service/music_api.dart';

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

const music = PostMusic(
  id: '1848357',
  title: 'Senja di Toba',
  artist: 'Band Uji',
  audio: 'https://prod-1.storage.jamendo.com/?trackid=1848357&format=mp32',
  image: '',
  url: 'https://www.jamendo.com/track/1848357',
  license: 'http://creativecommons.org/licenses/by-nc-nd/3.0/',
  start: 20,
  end: 50,
);

const jamendoJson = '''{"headers":{"status":"success","code":0,"results_count":2},"results":[
{"id":"1848357","name":"Senja di Toba","duration":185,"artist_name":"Band Uji","album_image":"","image":"https://usercontent.jamendo.com/a.jpg",
 "audio":"https://prod-1.storage.jamendo.com/?trackid=1848357&format=mp32","license_ccurl":"http://creativecommons.org/licenses/by-nc-nd/3.0/","shareurl":"https://www.jamendo.com/track/1848357"},
{"id":"99","name":"Tanpa audio","duration":100,"artist_name":"X","audio":""}]}''';

void main() {
  // Pilihan suara berlaku untuk seluruh aplikasi; kembalikan ke bawaan (mati) tiap tes.
  tearDown(() => postSound.value = false);

  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Katalog Jamendo', () {
    test('cari dengan kata kunci; tanpa kata kunci memakai yang populer minggu ini', () async {
      final asked = <Uri>[];
      final client = MockClient((r) async {
        asked.add(r.url);
        return http.Response(jamendoJson, 200);
      });
      final found = await searchJamendo('toba', client: client, clientId: 'kunci');
      expect(found.length, 1, reason: 'lagu tanpa alamat audio dilewati');
      expect(found.single.title, 'Senja di Toba');
      expect(found.single.artist, 'Band Uji');
      expect(found.single.duration, 185);
      expect(found.single.url, 'https://www.jamendo.com/track/1848357');
      expect(asked.last.host, 'api.jamendo.com');
      expect(asked.last.queryParameters['search'], 'toba');
      expect(asked.last.queryParameters['client_id'], 'kunci');
      expect(asked.last.queryParameters['audioformat'], 'mp31');

      await searchJamendo('  ', client: client, clientId: 'kunci');
      expect(asked.last.queryParameters['order'], 'popularity_week');
      expect(asked.last.queryParameters.containsKey('search'), isFalse);
    });

    test('kode HTML di nama dari Jamendo dikembalikan ke teks biasa', () {
      expect(unescapeHtml('Bessonn&amp;sa'), 'Bessonn&sa');
      expect(unescapeHtml('Rock &#039;n&#039; Roll &quot;Live&quot;'), "Rock 'n' Roll \"Live\"");
      expect(unescapeHtml('Tanpa kode'), 'Tanpa kode');
    });

    test('postingan lama dengan mp32 diputar sebagai mp31', () {
      expect(streamUrl('https://prod-1.storage.jamendo.com/?trackid=1&format=mp32&from=app'), 'https://prod-1.storage.jamendo.com/?trackid=1&format=mp31&from=app');
      expect(streamUrl('https://contoh.com/a.mp3'), 'https://contoh.com/a.mp3');
    });

    test('tanpa client id dan saat Jamendo menolak, pesannya jelas', () async {
      await expectLater(searchJamendo('toba', clientId: ''), throwsA(isA<MusicProblem>().having((e) => e.notConfigured, 'belum diatur', isTrue)));
      final refused = MockClient(
        (r) async => http.Response('{"headers":{"status":"failed","code":11,"error_message":"Your application has been suspended"},"results":[]}', 200),
      );
      await expectLater(
        searchJamendo('toba', client: refused, clientId: 'kunci'),
        throwsA(isA<MusicProblem>().having((e) => e.message, 'pesan', contains('suspended'))),
      );
    });
  });

  group('Data', () {
    test('musik postingan tersimpan dan terbaca dari Firestore', () async {
      expect(PostMusic.fromMap(music.toMap())!.end, 50);
      expect(PostMusic.fromMap({'audio': 'http://tidak-aman'}), isNull);

      final db = FakeFirebaseFirestore();
      final s = demo();
      final it = Itinerary(id: 'm1', title: 'Toba', city: 'Samosir', region: 'Sumut', days: 1, cover: 'toba', creator: s.me, music: music, publishedAt: DateTime(2026, 11, 1));
      await DataService('budi', db: db).publish(it);
      final doc = (await db.collection('itineraries').doc('m1').get()).data()!;
      expect(doc['music']['title'], 'Senja di Toba');
      expect(doc['music']['url'], 'https://www.jamendo.com/track/1848357');

      await db.collection('itineraries').doc('m2').set({
        ...doc,
        'creatorId': 'lain',
        'creatorName': 'Lain',
        'creatorHandle': '@lain',
        'publishedAt': Timestamp.fromDate(DateTime(2026, 11, 1)),
      });
      final back = (await DataService('budi', db: db).fetchItinerary(s, 'm2'))!;
      expect(back.music?.title, 'Senja di Toba');
      expect(back.music?.start, 20);
    });
  });

  group('Tampilan', () {
    testWidgets('pemilih: lagu dipilih, bagiannya diatur, lalu dipakai', (tester) async {
      final s = demo();
      PostMusic? picked;
      Future<List<JamendoTrack>> fake(String q) async => [
        const JamendoTrack(id: '1848357', title: 'Senja di Toba', artist: 'Band Uji', audio: 'https://prod-1.storage.jamendo.com/x', duration: 185),
      ];
      await pump(
        tester,
        s,
        Builder(
          builder: (context) => Scaffold(body: TextButton(onPressed: () async => picked = await pickPostMusic(context, search: fake), child: const Text('musik'))),
        ),
      );
      await tester.tap(find.text('musik'));
      await tester.pumpAndSettle();
      expect(find.text('Populer minggu ini'), findsOneWidget);
      expect(find.textContaining('Creative Commons dari Jamendo'), findsOneWidget);

      await tester.tap(find.text('Senja di Toba'));
      await tester.pump();
      expect(find.text('0:00 sampai 0:15'), findsOneWidget);
      await tester.tap(find.text('30 detik'));
      await tester.pump();
      expect(find.text('0:00 sampai 0:30'), findsOneWidget);

      await tester.tap(find.text('Pakai lagu ini'));
      await tester.pumpAndSettle();
      expect(picked?.title, 'Senja di Toba');
      expect(picked?.end, 30);
    });

    testWidgets('pemilih: build tanpa client id menjelaskan cara mengaktifkan', (tester) async {
      final s = demo();
      await pump(tester, s, PostMusicPickerPage(search: (q) => searchJamendo(q, clientId: '')));
      await tester.pump();
      expect(find.textContaining('JAMENDO_CLIENT_ID'), findsOneWidget);
      expect(find.text('Coba lagi'), findsNothing);
    });

    testWidgets('form Buat Itinerary: tambah lalu hapus musik', (tester) async {
      final s = demo();
      final d = s.newDraft();
      await pump(tester, s, CreateItineraryPage(draft: d));
      expect(find.text('Tambah musik'), findsOneWidget);

      d.music = music;
      await pump(tester, s, CreateItineraryPage(draft: d));
      expect(find.text('Senja di Toba'), findsOneWidget);
      expect(find.text('Band Uji, 0:20 sampai 0:50'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Hapus musik'));
      await tester.pump();
      expect(d.music, isNull);
      expect(find.text('Tambah musik'), findsOneWidget);
    });

    testWidgets('form baru yang sudah diberi musik menawarkan simpan draft saat ditutup', (tester) async {
      final s = demo();
      await pump(tester, s, const CreateItineraryPage());
      final state = tester.state(find.byType(CreateItineraryPage));
      (state as dynamic).d.music = music;
      await tester.tap(find.bySemanticsLabel('Kembali'));
      await tester.pumpAndSettle();
      expect(find.text('Simpan sebagai draft?'), findsOneWidget);
    });

    testWidgets('postingan menampilkan baris lagu; ketuk untuk kredit Jamendo dan mematikan musik', (tester) async {
      final s = demo();
      final it = s.itineraries[0]..music = music;
      await pump(tester, s, PostPage(items: [it]));
      expect(find.text('Senja di Toba, Band Uji'), findsOneWidget);

      await tester.tap(find.text('Senja di Toba, Band Uji'));
      await tester.pumpAndSettle();
      expect(find.text('Pencipta: Band Uji'), findsOneWidget);
      expect(find.text('Lagu dari Jamendo, berlisensi Creative Commons.'), findsOneWidget);
      expect(find.text('Buka halaman lagu di Jamendo'), findsOneWidget);

      // Suara awalnya mati (seperti Instagram); dari lembar info bisa dinyalakan.
      expect(postSound.value, isFalse);
      await tester.tap(find.text('Nyalakan suara'));
      await tester.pumpAndSettle();
      expect(postSound.value, isTrue);
    });

    testWidgets('tombol speaker di postingan layar penuh dan di feed memakai pilihan yang sama', (tester) async {
      final s = demo();
      final withMusic = s.itineraries[0]..music = music;
      final plain = s.itineraries[1];
      await pump(tester, s, PostPage(items: [withMusic]));
      expect(find.bySemanticsLabel('Nyalakan suara'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Nyalakan suara'));
      await tester.pump();
      expect(postSound.value, isTrue);
      expect(find.bySemanticsLabel('Matikan suara'), findsOneWidget);

      // Kartu feed: tombol hanya untuk postingan bervideo atau bermusik, status ikut pilihan tadi.
      await pump(
        tester,
        s,
        Scaffold(
          body: ListView(children: [PostCard(withMusic, onOpen: () {}), PostCard(plain, onOpen: () {})]),
        ),
      );
      expect(find.byType(SoundToggle), findsOneWidget);
      expect(find.bySemanticsLabel('Matikan suara'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Matikan suara'));
      await tester.pump();
      expect(postSound.value, isFalse);
    });
  });
}
