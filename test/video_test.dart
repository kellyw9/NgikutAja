// Video itinerary dan postingan layar penuh: sampul dari video Cloudinary, unggah video,
// simpan ke Firestore, geser ke postingan berikutnya, dan tanda video di grid serta form.
import 'dart:convert';
import 'dart:io';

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
import 'package:ngikutaja/data/services.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/features/explore/itinerary_detail_page.dart';
import 'package:ngikutaja/features/explore/post_page.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/service/photo_upload.dart';
import 'package:ngikutaja/features/trips/adopt_page.dart';
import 'package:ngikutaja/widgets/basics.dart' show AspectFrame;
import 'package:ngikutaja/widgets/social.dart' show ItineraryTile;
import 'package:ngikutaja/widgets/video_view.dart';

const videoUrl = 'https://res.cloudinary.com/demo/video/upload/v17/ngikutaja/budi/jalan.mp4';
const thumbUrl = 'https://res.cloudinary.com/demo/video/upload/so_0,w_900,c_limit/v17/ngikutaja/budi/jalan.jpg';

AppState demo({bool loggedIn = true}) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = loggedIn;

Future<void> pump(WidgetTester tester, AppState s, Widget page) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(), home: page)));
  await tester.pump();
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Sampul dan unggah video', () {
    test('sampul diambil dari bingkai pertama video Cloudinary', () {
      expect(videoThumbUrl(videoUrl), thumbUrl);
      expect(videoThumbUrl('https://res.cloudinary.com/demo/image/upload/v1/a.jpg'), isNull);
      expect(videoThumbUrl('https://contoh.com/a.mp4'), isNull);
    });

    test('video draft ikut diunggah; tanpa foto sampul, sampulnya dari video', () async {
      final dir = Directory.systemTemp.createTempSync('video_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/jalan.mp4')..writeAsBytesSync(List.filled(64, 1));
      final key = 'vid:${file.path}';

      final s = demo();
      final d = s.newDraft()..video = key;
      s.saveDraft(d);
      expect(s.pendingPhotoKeys(), contains(key));

      final asked = <String>[];
      final client = MockClient((r) async {
        asked.add(r.url.toString());
        if (r.url.path == '/api/upload-sign') {
          return http.Response(jsonEncode({'cloudName': 'demo', 'apiKey': '123', 'timestamp': 1, 'folder': 'ngikutaja/budi', 'signature': 'abc'}), 200);
        }
        expect(r.url.toString(), 'https://api.cloudinary.com/v1_1/demo/video/upload');
        expect(utf8.decode(r.bodyBytes, allowMalformed: true), contains('filename="jalan.mp4"'));
        return http.Response(jsonEncode({'secure_url': videoUrl}), 200);
      });
      final up = PhotoUploader(api: 'https://backend', idToken: () async => 'tok', client: client);
      await up.uploadAll(s, s.pendingPhotoKeys(d));

      expect(d.video, videoUrl);
      expect(d.cover, thumbUrl);
      expect(asked.length, 2);
      expect(s.pendingPhotoKeys(), isNot(contains(key)));
    });

    test('foto sampul pilihan creator tidak diganti; itinerary yang sudah dipublish ikut diperbarui di server', () {
      final s = demo();
      final it = s.newDraft()
        ..title = 'Toba dua hari'
        ..cover = 'toba'
        ..video = 'vid:/tmp/a.mp4';
      s.publish(it);
      final updated = <Itinerary>[];
      s.onVideoUploaded = updated.add;

      s.replacePhotoKey('vid:/tmp/a.mp4', videoUrl);
      expect(it.video, videoUrl);
      expect(it.cover, 'toba');
      expect(updated, [it]);
    });
  });

  group('Firestore', () {
    test('hanya video yang sudah di Cloudinary yang ditulis ke itinerary publik', () async {
      final db = FakeFirebaseFirestore();
      final s = demo();
      final data = DataService('budi', db: db);
      final it = Itinerary(id: 'v1', title: 'Medan', city: 'Medan', region: 'Sumut', days: 1, cover: thumbUrl, video: videoUrl, creator: s.me, publishedAt: DateTime(2026, 11, 1));
      await data.publish(it);
      expect((await db.collection('itineraries').doc('v1').get()).data()!['video'], videoUrl);

      final local = Itinerary(id: 'v2', title: 'Toba', city: 'Samosir', region: 'Sumut', days: 1, cover: null, video: 'vid:/data/a.mp4', creator: s.me);
      await data.publish(local);
      expect((await db.collection('itineraries').doc('v2').get()).data()!['video'], isNull);
    });

    test('video dibaca kembali dari dokumen itinerary', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('itineraries').doc('v3').set({
        'title': 'Bali',
        'city': 'Denpasar',
        'region': 'Bali',
        'days': 1,
        'cover': thumbUrl,
        'video': videoUrl,
        'creatorId': 'lain',
        'creatorName': 'Lain',
        'creatorHandle': '@lain',
        'publishedAt': Timestamp.fromDate(DateTime(2026, 11, 1)),
        'plan': [
          {'stops': <Map<String, dynamic>>[]},
        ],
      });
      final it = (await DataService('budi', db: db).fetchItinerary(demo(), 'v3'))!;
      expect(it.video, videoUrl);
      expect(it.hasVideo, isTrue);
    });
  });

  group('Postingan layar penuh', () {
    testWidgets('geser ke atas membuka postingan berikutnya, lalu halaman akhir', (tester) async {
      final s = demo();
      final a = s.itineraries[0], b = s.itineraries[1];
      await pump(tester, s, PostPage(items: [a, b]));
      expect(find.text(a.title), findsOneWidget);

      await tester.fling(find.byType(PageView), const Offset(0, -600), 2000);
      await tester.pumpAndSettle();
      expect(find.text(b.title), findsOneWidget);
      expect(find.text(a.title), findsNothing);

      await tester.fling(find.byType(PageView), const Offset(0, -600), 2000);
      await tester.pumpAndSettle();
      expect(find.text('Sudah sampai postingan terakhir'), findsOneWidget);
    });

    testWidgets('feed asal habis, itinerary populer lain menyusul sebagai saran', (tester) async {
      final s = demo();
      final a = s.trending().last;
      await pump(tester, s, Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => openPost(context, a, list: [a]), child: const Text('buka')))));
      await tester.tap(find.text('buka'));
      await tester.pumpAndSettle();
      expect(find.text(a.title), findsOneWidget);
      expect(find.text('Disarankan untukmu'), findsNothing);

      await tester.fling(find.byType(PageView), const Offset(0, -600), 2000);
      await tester.pumpAndSettle();
      expect(find.text(s.trending().first.title), findsOneWidget);
      expect(find.text('Disarankan untukmu'), findsOneWidget);
    });

    testWidgets('tombol Adopt dan Jadwal dan rute', (tester) async {
      final s = demo();
      final a = s.itineraries[0];
      await pump(tester, s, PostPage(items: [a]));
      await tester.tap(find.text('Adopt itinerary'));
      await tester.pumpAndSettle();
      expect(find.byType(AdoptPage), findsOneWidget);
      Navigator.of(tester.element(find.byType(AdoptPage))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Jadwal dan rute'));
      await tester.pumpAndSettle();
      expect(find.byType(ItineraryDetailPage), findsOneWidget);
    });

    testWidgets('suka, simpan, dan ikuti dari sisi kanan', (tester) async {
      final s = demo();
      final a = s.itineraries.firstWhere((x) => x.creator != s.me && !s.wishlist.contains(x.id));
      final likes = a.likes;
      await pump(tester, s, PostPage(items: [a]));

      await tester.tap(find.bySemanticsLabel('Suka, $likes suka'));
      await tester.pump();
      expect(s.liked, contains(a.id));
      expect(a.likes, likes + 1);

      await tester.tap(find.bySemanticsLabel('Simpan ke Wishlist'));
      await tester.pump();
      expect(s.wishlist, contains(a.id));

      await tester.tap(find.bySemanticsLabel('Ikuti'));
      await tester.pump();
      expect(s.isFollowing(a.creator), isTrue);
    });

    testWidgets('postingan video menampilkan sampulnya dan bisa dijeda', (tester) async {
      final s = demo();
      final a = s.itineraries[0]..video = videoUrl;
      await pump(tester, s, PostPage(items: [a]));
      expect(find.byType(ItineraryVideo), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Video ${RegExp.escape(a.title)}. Ketuk untuk menjeda')), findsOneWidget);

      await tester.tap(find.byType(ItineraryVideo));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.bySemanticsLabel(RegExp('Dijeda, ketuk untuk memutar')), findsOneWidget);
    });
  });

  group('Bingkai mengikuti foto', () {
    testWidgets('foto lanskap tetap lanskap, sumber tanpa ukuran memakai 4:5', (tester) async {
      double ratio() => tester.widget<AspectRatio>(find.byType(AspectRatio)).aspectRatio;
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: SizedBox(width: 300, child: AspectFrame(src: 'labuanbajo', child: SizedBox.expand()))),
        ),
      );
      expect(ratio(), 4 / 5, reason: 'sebelum ukuran foto terbaca');
      // Membaca berkas gambar butuh waktu sungguhan.
      await tester.runAsync(() async {
        for (var i = 0; i < 50 && AspectFrame.known('labuanbajo') == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pump();
      expect(ratio(), closeTo(960 / 641, .001));

      // Lebih tinggi dari 4:5 dipotong ke 4:5; lebih lebar dari 1,91 dipotong ke 1,91.
      expect(const AspectFrame(src: null, child: SizedBox()).fallback, 4 / 5);
    });
  });

  group('Tanda video', () {
    testWidgets('kartu grid itinerary video diberi tanda', (tester) async {
      final s = demo();
      final a = s.itineraries[0]..video = videoUrl;
      final b = s.itineraries[1];
      await pump(
        tester,
        s,
        Scaffold(
          body: Row(
            children: [
              Expanded(child: ItineraryTile(a, onTap: () {})),
              Expanded(child: ItineraryTile(b, onTap: () {})),
            ],
          ),
        ),
      );
      expect(find.byType(VideoBadge), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('${RegExp.escape(a.title)}.*ada video')), findsOneWidget);
    });

    testWidgets('form Buat Itinerary menampilkan pratinjau video dan keterangannya', (tester) async {
      final s = demo();
      final d = s.newDraft()..video = 'vid:/data/user/0/app/cache/jalan.mp4';
      await pump(tester, s, CreateItineraryPage(draft: d));
      expect(find.byType(ItineraryVideo), findsOneWidget);
      expect(find.byType(VideoBadge), findsOneWidget);
      expect(find.textContaining('bingkai pertama video jadi sampulnya'), findsOneWidget);
      expect(find.text('Ganti'), findsOneWidget);
    });

    testWidgets('form kosong menawarkan foto atau video', (tester) async {
      final s = demo();
      await pump(tester, s, CreateItineraryPage(draft: s.newDraft()));
      expect(find.text('Tambah foto atau video'), findsOneWidget);
      await tester.tap(find.text('Tambah foto atau video'));
      await tester.pumpAndSettle();
      for (final t in ['Ambil foto', 'Pilih foto dari galeri', 'Rekam video', 'Pilih video dari galeri']) {
        expect(find.text(t), findsOneWidget);
      }
    });
  });
}
