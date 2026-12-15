// Maskot Tunas dan chatbot-nya: data yang boleh dibaca, perapian jawaban, halaman obrolan
// (dengan otak tiruan, tanpa Gemini), dan semua ekspresi maskot.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/features/explore/explore_page.dart';
import 'package:ngikutaja/features/explore/post_page.dart';
import 'package:ngikutaja/features/tunas/tunas_brain.dart';
import 'package:ngikutaja/features/tunas/tunas_chat_page.dart';
import 'package:ngikutaja/features/tunas/tunas_tools.dart';
import 'package:ngikutaja/widgets/mascot.dart';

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

class FakeBrain implements TunasBrain {
  FakeBrain(this.reply);
  final Future<TunasAnswer> Function(String question) reply;
  final asked = <String>[];
  int resets = 0;

  @override
  Future<TunasAnswer> ask(String question) {
    asked.add(question);
    return reply(question);
  }

  @override
  void reset() => resets++;
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Data yang dibaca Tunas', () {
    test('cari itinerary per kota dan budget, lalu baca jadwalnya', () {
      final s = demo();
      final tools = TunasTools(s);
      final medan = tools.cariItinerary(kota: 'medan');
      final list = medan['itinerary']! as List;
      expect(list, isNotEmpty);
      expect(list.every((x) => '${(x as Map)['kota']} ${x['wilayah']} ${x['judul']}'.toLowerCase().contains('medan')), isTrue);

      final murah = tools.cariItinerary(maksBudget: 200000)['itinerary']! as List;
      expect(murah.every((x) => ((x as Map)['estimasi_biaya_per_orang'] as int? ?? 0) <= 200000), isTrue);

      final id = (list.first as Map)['id'] as String;
      final detail = tools.detailItinerary(id);
      expect(detail['jadwal'], isA<List>());
      expect(tools.detailItinerary('tidak-ada')['error'], isNotNull);
    });

    test('tempat wisata membawa jam buka dan harga tiket', () {
      final tools = TunasTools(demo());
      final r = tools.cariTempatWisata(kataKunci: 'maimun');
      final p = (r['tempat']! as List).first as Map;
      expect(p['nama'], contains('Maimun'));
      expect(p['tiket'], isNotEmpty);
      expect(p['jam_buka'], isA<String>());
    });

    test('trip hanya terbaca kalau sudah masuk akun', () {
      expect(TunasTools(demo(loggedIn: false)).tripSaya()['error'], isNotNull);
      final mine = TunasTools(demo()).tripSaya();
      expect(mine['trip'], isA<List>());
    });

    test('jawaban dirapikan: tanpa markdown, tanpa titik tengah dan tanda pisah panjang', () {
      expect(tidyAnswer('**Medan** · kuliner — enak\n* satu\n# Judul'), 'Medan, kuliner, enak\n- satu\nJudul');
    });
  });

  group('Halaman obrolan', () {
    testWidgets('tombol Tunas di Explore bisa difokus dan membuka obrolan', (tester) async {
      await pump(tester, demo(), const Scaffold(body: ExplorePage()));
      await tester.pump(const Duration(seconds: 1));
      final btn = find.bySemanticsLabel('Tanya Tunas, pemandu liburan');
      expect(tester.getSemantics(btn), isSemantics(isButton: true, hasTapAction: true, isFocusable: true));
      await tester.tap(btn);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byType(TunasChatPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('saran pertanyaan, jawaban muncul seperti diketik, kartu itinerary bisa dibuka', (tester) async {
      final s = demo();
      final it = s.itineraries.firstWhere((x) => !x.isDraft);
      final brain = FakeBrain((q) async => TunasAnswer('Coba ${it.title}, seru banget!', itineraryIds: [it.id]));
      await pump(tester, s, TunasChatPage(brain: brain));
      expect(find.text('Hai! Aku Tunas, pemandu liburanmu.'), findsOneWidget);
      expect(find.textContaining('Gemini dari Google'), findsOneWidget);

      await tester.tap(find.text('Rekomendasi itinerary di Medan'));
      await tester.pump();
      expect(brain.asked, ['Rekomendasi itinerary di Medan']);
      // Jawaban tampil bertahap, lalu kartu itinerary muncul.
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 24));
      }
      expect(find.text('Coba ${it.title}, seru banget!'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400)); // daftar selesai bergulir ke bawah
      expect(find.bySemanticsLabel(RegExp('^Buka itinerary ${RegExp.escape(it.title)}')), findsOneWidget);

      await tester.tap(find.text(it.title));
      await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
      expect(find.byType(PostPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('kendala ditampilkan dengan Coba lagi, dan obrolan bisa dimulai ulang', (tester) async {
      final s = demo();
      var fail = true;
      final brain = FakeBrain((q) async {
        if (fail) throw const TunasProblem('Tunas belum diaktifkan.');
        return const TunasAnswer('Siap!');
      });
      await pump(tester, s, TunasChatPage(brain: brain));
      await tester.enterText(find.byType(TextField), 'Halo Tunas');
      await tester.tap(find.bySemanticsLabel('Kirim pertanyaan'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Tunas belum diaktifkan.'), findsOneWidget);
      expect(find.text('Ups, ada kendala'), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Coba lagi'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 24));
      }
      expect(find.text('Siap!'), findsOneWidget);
      expect(brain.asked, ['Halo Tunas', 'Halo Tunas']);
      // Kendala diganti jawaban, pertanyaannya tidak muncul dua kali.
      expect(find.text('Tunas belum diaktifkan.'), findsNothing);
      expect(find.text('Halo Tunas'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Mulai obrolan baru'));
      await tester.pump();
      expect(brain.resets, 1);
      expect(find.text('Hai! Aku Tunas, pemandu liburanmu.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Maskot', () {
    testWidgets('semua ekspresi bisa digambar dan bergerak; ketukan diteruskan', (tester) async {
      final s = demo();
      var taps = 0;
      await pump(
        tester,
        s,
        Scaffold(
          body: Wrap(children: [for (final m in MascotMood.values) Mascot(mood: m, size: 60, onTap: () => taps++)]),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(Mascot).first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('gerak berhenti setelah 5 detik, bangun lagi saat diketuk atau berganti ekspresi', (tester) async {
      final mood = ValueNotifier(MascotMood.idle);
      await pump(
        tester,
        demo(),
        Scaffold(
          body: Center(child: ValueListenableBuilder(valueListenable: mood, builder: (_, m, _) => Mascot(mood: m, size: 80))),
        ),
      );
      expect(tester.binding.hasScheduledFrame, isTrue);
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'diam setelah 5 detik');

      await tester.tap(find.byType(Mascot));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'bangun saat diketuk');
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.binding.hasScheduledFrame, isFalse);

      mood.value = MascotMood.thinking;
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'bangun saat ekspresi berganti');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
