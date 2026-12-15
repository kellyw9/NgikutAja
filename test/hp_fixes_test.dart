import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/features/create/day_editor_page.dart';
import 'package:ngikutaja/features/explore/creator_profile_page.dart';
import 'package:ngikutaja/features/profile/people_page.dart';
import 'package:ngikutaja/features/shell/home_shell.dart';
import 'package:ngikutaja/features/trips/customize_page.dart';
import 'package:ngikutaja/features/trips/trip_detail_page.dart';
import 'package:ngikutaja/features/tunas/tunas_brain.dart';
import 'package:ngikutaja/features/tunas/tunas_chat_page.dart';
import 'package:ngikutaja/widgets/ui.dart';

// Perbaikan hasil tes di HP: daftar mengikuti bisa diketuk, angka akun contoh memberi pesan,
// dialog kembali di day editor, dan tombol tambah hari yang menempel.

AppState newState() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

Widget host(AppState s, Widget home) => AppScope(
  state: s,
  child: MaterialApp(theme: buildTheme(), home: home),
);

Future<void> phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Buka [page] di atas halaman peluncur. Mengembalikan fungsi yang memberi tahu apakah halaman sudah ditutup.
Future<bool Function()> open(WidgetTester tester, AppState s, Widget page) async {
  var closed = false;
  await tester.pumpWidget(
    host(
      s,
      Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                await Navigator.push(c, MaterialPageRoute<void>(builder: (_) => page));
                closed = true;
              },
              child: const Text('buka'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('buka'));
  await tester.pumpAndSettle();
  return () => closed;
}

Finder iconBtn(String label) => find.byWidgetPredicate((w) => w is IconBtn && w.label == label);

/// Otak Tunas palsu: setiap pertanyaan menunggu sampai [pending] berikutnya diselesaikan tes.
class SlowBrain implements TunasBrain {
  final pending = <Completer<TunasAnswer>>[];
  final asked = <String>[];
  int resets = 0;

  @override
  Future<TunasAnswer> ask(String question) {
    asked.add(question);
    final c = Completer<TunasAnswer>();
    pending.add(c);
    return c.future;
  }

  @override
  void reset() => resets++;
}

Itinerary draft(AppState s) => s.newDraft()..title = 'Uji kembali';

Stop stop(String name, String start, String end) => Stop(start: start, end: end, name: name, cat: Category.budaya);

/// Trip hasil adopt [src] (snapshot asal ikut disimpan), jadwal disalin dari [src].
Trip adoptedTrip(Itinerary src) => Trip(
  id: 'trip-uji',
  title: src.title,
  city: src.city,
  region: src.region,
  start: DateTime(2026, 12, 12),
  cover: null,
  dayTitles: [for (var k = 0; k < src.plan.length; k++) 'Hari ${k + 1}'],
  plan: copyPlan(src.plan),
  origin: TripOrigin.of(src, at: DateTime(2026, 11, 1), days: src.plan.length),
);

/// Itinerary terbit milik akun sendiri (ada di server, bisa diubah).
Itinerary ownPublished(AppState s) {
  final d = s.newDraft()
    ..title = 'Punyaku'
    ..city = 'Medan'
    ..region = 'Medan'
    ..days = 2
    ..plan = [
      [stop('Istana Maimun', '08.00', '09.00')],
      [stop('Kesawan', '09.00', '10.00')],
    ]
    ..dayTitles = ['', ''];
  s.saveDraft(d);
  s.publish(d);
  return d;
}

Itinerary otherCreators(AppState s) => s.itineraries.firstWhere((it) => it.creator.id != s.me.id && it.plan.isNotEmpty && it.plan.every((d) => d.isNotEmpty));

Future<void> openPublishFromTrip(WidgetTester tester) async {
  await tester.tap(find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Menu trip'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Terbitkan sebagai itinerary'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Poin 1-2: profil dari daftar pengikut', () {
    testWidgets('Daftar Mengikuti akun sendiri: ketuk akun membuka profilnya', (tester) async {
      await phone(tester);
      final s = newState();
      expect(s.myFollowing, isNotEmpty);
      final p = s.myFollowing.first;
      await tester.pumpWidget(host(s, const PeoplePage(followers: false)));
      await tester.tap(find.text(p.name).first);
      await tester.pumpAndSettle();
      expect(find.byType(CreatorProfilePage), findsOneWidget);
      expect(tester.widget<CreatorProfilePage>(find.byType(CreatorProfilePage)).c.id, p.id);
    });

    testWidgets('Akun contoh: angka pengikut diketuk memberi pesan, tidak membuka daftar', (tester) async {
      await phone(tester);
      final s = newState();
      final c = s.seed.creators.values.firstWhere((c) => c.followers >= 0);
      await tester.pumpWidget(host(s, CreatorProfilePage(c: c)));
      await tester.tap(find.text('Pengikut'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Daftar pengikut hanya tersedia untuk akun asli.'), findsOneWidget);
      expect(find.byType(PeoplePage), findsNothing);
    });
  });

  group('Poin 3: kembali dari day editor', () {
    testWidgets('Tanpa perubahan: kembali langsung tanpa dialog', (tester) async {
      await phone(tester);
      final s = newState();
      final closed = await open(tester, s, DayEditorPage(d: draft(s)));
      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      expect(find.text('Simpan perubahan stop?'), findsNothing);
      expect(closed(), isTrue);
    });

    testWidgets('Lanjut edit tetap di halaman; Batalkan perubahan memulihkan hari', (tester) async {
      await phone(tester);
      final s = newState();
      final d = draft(s);
      final closed = await open(tester, s, DayEditorPage(d: d));
      await tester.tap(iconBtn('Tambah hari'));
      await tester.pumpAndSettle();
      expect(d.plan.length, 2);

      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      expect(find.text('Simpan perubahan stop?'), findsOneWidget);
      await tester.tap(find.text('Lanjut edit'));
      await tester.pumpAndSettle();
      expect(closed(), isFalse);
      expect(d.plan.length, 2);

      // Back HP.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batalkan perubahan'));
      await tester.pumpAndSettle();
      expect(closed(), isTrue);
      expect(d.plan.length, 1);
      expect(d.days, 1);
      expect(d.dayTitles, ['']);
      expect(s.drafts, isNot(contains(d)));
    });

    testWidgets('Simpan: perubahan tetap dan draft tersimpan', (tester) async {
      await phone(tester);
      final s = newState();
      final d = draft(s);
      final closed = await open(tester, s, DayEditorPage(d: d));
      await tester.tap(iconBtn('Tambah hari'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(closed(), isTrue);
      expect(d.plan.length, 2);
      expect(s.drafts, contains(d));
    });

    testWidgets('Mode ubah: Simpan tidak memasukkan salinan ke draft', (tester) async {
      await phone(tester);
      final s = newState();
      final original = s.itineraries.first;
      final copy = original.copyForEdit();
      final n = copy.plan.length;
      final closed = await open(tester, s, DayEditorPage(d: copy, editOf: original));
      await tester.tap(iconBtn('Tambah hari'));
      await tester.pumpAndSettle();
      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(closed(), isTrue);
      expect(copy.plan.length, n + 1);
      expect(s.drafts, isNot(contains(copy)));
    });
  });

  group('Poin 5: tombol tambah hari menempel', () {
    testWidgets('Day editor: tombol tetap di tempat dan tab baru terlihat', (tester) async {
      await phone(tester);
      final s = newState();
      await open(tester, s, DayEditorPage(d: draft(s)));
      final x = tester.getCenter(iconBtn('Tambah hari')).dx;
      for (var i = 0; i < 9; i++) {
        await tester.tap(iconBtn('Tambah hari'));
        await tester.pumpAndSettle();
      }
      expect(tester.getCenter(iconBtn('Tambah hari')).dx, x);
      final last = tester.getRect(find.text('Hari 10'));
      expect(last.right, lessThan(x));
      expect(last.left, greaterThan(0));
    });

    testWidgets('DayStrip (Customize): tombol tetap di tempat dan hari baru terlihat', (tester) async {
      await phone(tester);
      var n = 3;
      late StateSetter set;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (c, st) {
                set = st;
                return DayStrip(days: [for (var i = 0; i < n; i++) DayItem('Hari ${i + 1}')], active: n - 1, onTap: (_) {}, onAdd: () => set(() => n++));
              },
            ),
          ),
        ),
      );
      final add = find.bySemanticsLabel('Tambah hari');
      final x = tester.getCenter(add).dx;
      for (var i = 0; i < 7; i++) {
        await tester.tap(add);
        await tester.pumpAndSettle();
      }
      expect(tester.getCenter(add).dx, x);
      final last = tester.getRect(find.text('Hari 10'));
      expect(last.right, lessThan(x));
      expect(last.left, greaterThan(0));
    });
  });
  group('Lanjutan poin 3: draft baru yang sudah tersimpan dari halaman stop', () {
    testWidgets('Buang perubahan di Buat itinerary menghapusnya dari Trip Saya', (tester) async {
      await phone(tester);
      final s = newState();
      await tester.pumpWidget(host(s, const CreateItineraryPage()));
      await tester.enterText(find.byType(TextField).first, 'Draft uji');
      await tester.tap(find.widgetWithText(NgButton, 'Lanjut ke hari & stop'));
      await tester.pumpAndSettle();
      await tester.tap(iconBtn('Tambah hari'));
      await tester.pumpAndSettle();
      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      final d = s.drafts.firstWhere((x) => x.title == 'Draft uji');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Teks dan pilihan dialog tetap sama.
      expect(find.text('Simpan sebagai draft?'), findsOneWidget);
      await tester.tap(find.text('Buang perubahan'));
      await tester.pumpAndSettle();
      expect(s.drafts, isNot(contains(d)));
    });

    testWidgets('Simpan dan keluar tidak membuat draft ganda', (tester) async {
      await phone(tester);
      final s = newState();
      final before = s.drafts.length;
      // Tab aktif disimpan global: kembalikan ke Explore supaya tes lain tidak mulai di Trip Saya.
      addTearDown(() => shellTab.value = tabExplore);
      await tester.pumpWidget(host(s, const HomeShell()));
      await tester.pump(const Duration(seconds: 1));
      push(tester.element(find.byType(HomeShell)), const CreateItineraryPage(), fullscreen: true);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Draft uji');
      await tester.tap(find.widgetWithText(NgButton, 'Lanjut ke hari & stop'));
      await tester.pumpAndSettle();
      await tester.tap(iconBtn('Tambah hari'));
      await tester.pumpAndSettle();
      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan dan keluar'));
      await tester.pumpAndSettle();
      expect(s.drafts.length, before + 1);
    });
  });

  group('Poin 4a: draft lama dari trip yang sudah berubah', () {
    test('Sidik dicatat; trip berubah = stale; buat ulang mengambil jadwal dan patokan dari trip', () async {
      final s = newState();
      final src = otherCreators(s);
      final t = adoptedTrip(src);
      final r1 = await s.draftFromTrip(t);
      final d = r1.draft!;
      expect(r1.stale, isFalse);
      expect(d.sourceTripKey, isNotNull);
      expect((await s.draftFromTrip(t)).stale, isFalse, reason: 'trip sama: langsung buka draft lama');

      d
        ..cover = 'sampul'
        ..tags = ['Kuliner']
        ..desc = 'Deskripsiku'
        ..music = null;
      final baseline = d.baseline;
      t.plan[0].add(stop('Tempat baru', '20.00', '21.00'));
      t.plan.add([stop('Hari tambahan', '09.00', '10.00')]);
      t.dayTitles.add('Pulang');
      final r2 = await s.draftFromTrip(t);
      expect(r2.draft, same(d));
      expect(r2.stale, isTrue);

      expect(await s.redoDraftFromTrip(d, t), isNull);
      expect(d.days, t.plan.length);
      expect(d.plan.length, t.plan.length);
      expect(d.plan[0].last.name, 'Tempat baru');
      expect(d.dayTitles.last, 'Pulang');
      expect(d.baseline, baseline, reason: 'patokan dihitung dari itinerary asal trip, sama seperti saat dibuat');
      expect(d.cover, 'sampul');
      expect(d.tags, ['Kuliner']);
      expect(d.desc, 'Deskripsiku');
      expect((await s.draftFromTrip(t)).stale, isFalse);
    });

    test('Draft lama tanpa sidik dianggap berbeda', () async {
      final s = newState();
      final t = adoptedTrip(otherCreators(s));
      final d = (await s.draftFromTrip(t)).draft!..sourceTripKey = null;
      expect((await s.draftFromTrip(t)).stale, isTrue);
      expect(d.sourceTripKey, isNull);
    });

    testWidgets('Dialog: Buat ulang dari trip terbaru lalu membuka draft', (tester) async {
      await phone(tester);
      final s = newState();
      final t = s.trips[1]..origin = TripOrigin.of(otherCreators(s), at: DateTime(2026, 11, 1), days: s.trips[1].plan.length);
      final d = (await s.draftFromTrip(t)).draft!;
      t.plan[0].add(stop('Tempat baru', '21.00', '22.00'));
      await tester.pumpWidget(host(s, TripDetailPage(trip: t)));
      await openPublishFromTrip(tester);
      expect(find.text('Lanjutkan draft lama'), findsOneWidget);
      await tester.tap(find.text('Buat ulang dari trip terbaru'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateItineraryPage), findsOneWidget);
      expect(d.plan[0].last.name, 'Tempat baru');
    });

    testWidgets('Dialog: Lanjutkan draft lama tidak mengubah draft', (tester) async {
      await phone(tester);
      final s = newState();
      final t = s.trips[1]..origin = TripOrigin.of(otherCreators(s), at: DateTime(2026, 11, 1), days: s.trips[1].plan.length);
      final d = (await s.draftFromTrip(t)).draft!;
      final n = d.plan[0].length;
      t.plan[0].add(stop('Tempat baru', '21.00', '22.00'));
      await tester.pumpWidget(host(s, TripDetailPage(trip: t)));
      await openPublishFromTrip(tester);
      await tester.tap(find.text('Lanjutkan draft lama'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateItineraryPage), findsOneWidget);
      expect(d.plan[0].length, n);
    });
  });

  group('Poin 4b: itinerary asal milik sendiri', () {
    test('Jadwal sama: differs false; berbeda: true; takeTripSchedule menyalin jadwal trip', () async {
      final s = newState();
      final own = ownPublished(s);
      final t = adoptedTrip(own);
      final r1 = await s.draftFromTrip(t);
      expect(r1.own, same(own));
      expect(r1.differs, isFalse, reason: 'judul bawaan "Hari N" trip sama dengan judul kosong');

      t.plan[1].add(stop('Merdeka Walk', '11.00', '12.00'));
      final r2 = await s.draftFromTrip(t);
      expect(r2.differs, isTrue);
      final copy = own.copyForEdit();
      s.takeTripSchedule(copy, t);
      expect(copy.plan[1].last.name, 'Merdeka Walk');
      expect(copy.days, 2);
      expect(copy.sourceTripKey, isNull, reason: 'salinan ubah bukan draft dari trip');
      expect(own.plan[1].length, 1, reason: 'itinerary asal tidak tersentuh');
    });

    testWidgets('Dialog: Pakai jadwal dari trip ini / apa adanya', (tester) async {
      await phone(tester);
      final s = newState()..onUpdateItinerary = (_) async {};
      final own = ownPublished(s);
      final t = s.trips[1]
        ..origin = TripOrigin.of(own, at: DateTime(2026, 11, 1), days: 2)
        ..plan = copyPlan(own.plan)
        ..dayTitles = ['', ''];
      t.plan[1].add(stop('Merdeka Walk', '11.00', '12.00'));
      await tester.pumpWidget(host(s, TripDetailPage(trip: t)));

      await openPublishFromTrip(tester);
      await tester.tap(find.text('Ubah itinerary asal apa adanya'));
      await tester.pumpAndSettle();
      expect(s.editing!.plan[1].length, 1);
      Navigator.of(tester.element(find.byType(CreateItineraryPage))).pop();
      await tester.pumpAndSettle();

      await openPublishFromTrip(tester);
      await tester.tap(find.text('Pakai jadwal trip (hasil Customize)'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateItineraryPage), findsOneWidget);
      expect(s.editing!.plan[1].last.name, 'Merdeka Walk');
      expect(own.plan[1].length, 1);
    });
  });
  group('Poin 2 (tes HP): adopt milik sendiri -> Customize -> Pakai jadwal dari trip ini', () {
    testWidgets('Editor jadwal menampilkan hasil Customize, bukan jadwal itinerary awal', (tester) async {
      await phone(tester);
      final s = newState()..onUpdateItinerary = (_) async {};
      final own = ownPublished(s);
      own.plan[0].add(stop('Masjid Raya', '09.30', '10.30'));
      final t = (await tester.runAsync(
        () => s.adopt(own, DateTime(2026, 12, 12), remindDayBefore: false, remindEach: false, offset: 0, offline: false),
      ))!;
      await tester.pumpWidget(host(s, TripDetailPage(trip: t)));
      await tester.pumpAndSettle();

      // Customize: hapus Masjid Raya, lalu simpan.
      await tester.tap(find.widgetWithText(NgButton, 'Customize'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomizePage), findsOneWidget);
      final hapus = find.text('Hapus').at(1);
      await tester.ensureVisible(hapus);
      await tester.pumpAndSettle();
      await tester.tap(hapus);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NgButton, 'Hapus aktivitas'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NgButton, 'Simpan perubahan'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(t.plan[0].map((x) => x.name), ['Istana Maimun']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CustomizePage), findsNothing);

      // Terbitkan sebagai itinerary -> Pakai jadwal dari trip ini -> editor jadwal.
      await openPublishFromTrip(tester);
      await tester.tap(find.text('Pakai jadwal trip (hasil Customize)'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateItineraryPage), findsOneWidget);
      await tester.tap(find.widgetWithText(NgButton, 'Lanjut ke hari & stop'));
      await tester.pumpAndSettle();
      expect(find.byType(DayEditorPage), findsOneWidget);
      expect(find.text('Istana Maimun'), findsOneWidget);
      expect(find.text('Masjid Raya'), findsNothing, reason: 'stop yang dihapus di Customize tidak boleh kembali');
      expect(own.plan[0].length, 2, reason: 'itinerary asal belum tersentuh sebelum disimpan');
    });
  });
  group('Poin 4 (tes HP): Tanya Tunas setelah Mulai obrolan baru', () {
    testWidgets('Pilihan langsung merespons; jawaban lama tidak masuk ke obrolan baru', (tester) async {
      await phone(tester);
      final brain = SlowBrain();
      // Gelembung "sedang mengetik" (_Thinking) berisi SpinIcon.
      final thinking = find.byType(SpinIcon);
      await tester.pumpWidget(host(newState(), TunasChatPage(brain: brain)));
      await tester.tap(find.text('Rekomendasi itinerary di Medan'));
      await tester.pump();
      expect(thinking, findsOneWidget);

      // Ulang saat jawaban pertama belum datang.
      await tester.tap(find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Mulai obrolan baru'));
      await tester.pump();
      expect(brain.resets, 1);
      expect(thinking, findsNothing);

      // Pilihan diketuk: pertanyaan dan indikator langsung tampil.
      await tester.tap(find.text('Cara adopt itinerary'));
      await tester.pump();
      expect(brain.asked, ['Rekomendasi itinerary di Medan', 'Cara adopt itinerary']);
      expect(find.text('Cara adopt itinerary'), findsOneWidget);
      expect(thinking, findsOneWidget);

      // Jawaban lama datang belakangan: diabaikan.
      brain.pending[0].complete(const TunasAnswer('Jawaban lama'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('Jawaban lama'), findsNothing);
      expect(thinking, findsOneWidget, reason: 'masih menunggu jawaban pertanyaan baru');

      brain.pending[1].complete(const TunasAnswer('Buka postingan lalu Adopt.'));
      await tester.pumpAndSettle();
      expect(find.text('Buka postingan lalu Adopt.'), findsOneWidget);
      expect(thinking, findsNothing);
    });
  });
  group('Poin 3 (tes HP): editor hari memakai StopRow seperti Customize', () {
    Itinerary twoDays(AppState s) => draft(s)
      ..days = 2
      ..plan = [
        [stop('Istana Maimun', '08.00', '09.00'), stop('Masjid Raya', '08.30', '10.00'), stop('Tjong A Fie', '11.00', '12.00')],
        [stop('Kesawan', '09.00', '10.00')],
      ]
      ..dayTitles = ['', ''];

    testWidgets('Nomor, kolom jam, konflik merah, ikon drag, dan aksi Edit / Pindahkan / Hapus', (tester) async {
      await phone(tester);
      final s = newState();
      final d = twoDays(s);
      await open(tester, s, DayEditorPage(d: d));
      expect(find.byType(StopRow), findsNWidgets(3));
      expect(tester.widgetList<StopRow>(find.byType(StopRow)).map((r) => r.n), [1, 2, 3]);
      expect(tester.widgetList<StopRow>(find.byType(StopRow)).map((r) => r.conflict), [true, true, false]);
      expect(find.byType(ReorderableDragStartListener), findsNWidgets(3));
      expect(find.text('Edit'), findsNWidgets(3));
      expect(find.text('Pindahkan'), findsNWidgets(3));

      // Edit membuka form aktivitas yang sama.
      await tester.tap(find.text('Edit').first);
      await tester.pumpAndSettle();
      expect(find.byType(EditStopPage), findsOneWidget);
      await tester.tap(find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Tutup'));
      await tester.pumpAndSettle();

      // Pindahkan ke Hari 2.
      await tester.tap(find.text('Pindahkan').at(2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hari 2').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pindahkan sekarang'));
      await tester.pumpAndSettle();
      expect(d.plan[1].map((x) => x.name), ['Kesawan', 'Tjong A Fie']);

      // Hapus.
      await tester.tap(find.text('Hapus').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus stop'));
      await tester.pumpAndSettle();
      expect(d.plan[0].map((x) => x.name), ['Masjid Raya']);
      expect(find.byType(StopRow), findsOneWidget);
    });

    testWidgets('Urut ulang lewat ikon drag di kanan', (tester) async {
      await phone(tester);
      final s = newState();
      final d = twoDays(s);
      await open(tester, s, DayEditorPage(d: d));
      final handle = find.byType(ReorderableDragStartListener).at(2); // Tjong A Fie
      final g = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      await g.moveBy(const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 100));
      await g.up();
      await tester.pumpAndSettle();
      expect(d.plan[0].first.name, 'Tjong A Fie');
    });

    testWidgets('Satu hari: tanpa Pindahkan', (tester) async {
      await phone(tester);
      final s = newState();
      final d = draft(s)..plan = [[stop('Istana Maimun', '08.00', '09.00')]];
      await open(tester, s, DayEditorPage(d: d));
      expect(find.byType(StopRow), findsOneWidget);
      expect(find.text('Pindahkan'), findsNothing);
    });
  });

  group('Foto stop dan Pindahkan: Customize sama dengan editor hari', () {
    Stop withPhoto(String name, String start, String end) => stop(name, start, end)..photo = 'soto';

    Trip trip(List<List<Stop>> plan) => Trip(
      id: 'trip-foto',
      title: 'Trip foto',
      city: 'Medan',
      region: 'Medan',
      start: DateTime(2026, 12, 12),
      cover: null,
      plan: plan,
      dayTitles: [for (var k = 0; k < plan.length; k++) 'Hari ${k + 1}'],
    );

    Finder photoInHandle() => find.descendant(of: find.byType(StopDragHandle), matching: find.byType(Photo));

    testWidgets('Customize: foto stop tampil di sebelah ikon drag', (tester) async {
      await phone(tester);
      final t = trip([
        [withPhoto('Istana Maimun', '08.00', '09.00'), stop('Masjid Raya', '10.00', '11.00')],
        [stop('Kesawan', '09.00', '10.00')],
      ]);
      await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
      await tester.pumpAndSettle();
      expect(find.byType(StopDragHandle), findsNWidgets(2));
      expect(photoInHandle(), findsOneWidget);
      expect(find.text('Pindahkan'), findsNWidgets(2));
    });

    testWidgets('Customize: trip 1 hari tanpa Pindahkan', (tester) async {
      await phone(tester);
      final t = trip([
        [stop('Istana Maimun', '08.00', '09.00'), stop('Masjid Raya', '10.00', '11.00')],
      ]);
      await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsNWidgets(2));
      expect(find.text('Pindahkan'), findsNothing);
    });

    testWidgets('Editor hari: foto stop tampil di sebelah ikon drag', (tester) async {
      await phone(tester);
      final s = newState();
      final d = draft(s)..plan = [[withPhoto('Istana Maimun', '08.00', '09.00'), stop('Masjid Raya', '10.00', '11.00')]];
      await open(tester, s, DayEditorPage(d: d));
      expect(find.byType(StopDragHandle), findsNWidgets(2));
      expect(photoInHandle(), findsOneWidget);
    });
  });

  group('Draft yang sudah ada: tanya saat keluar kalau ada perubahan', () {
    Future<Itinerary> openDraft(WidgetTester tester, AppState s, {List<bool Function()>? closed}) async {
      final d = s.drafts.first;
      final c = await open(tester, s, CreateItineraryPage(draft: d));
      closed?.add(c);
      return d;
    }

    testWidgets('Tanpa perubahan: keluar tanpa ditanya', (tester) async {
      await phone(tester);
      final s = newState();
      final closed = <bool Function()>[];
      await openDraft(tester, s, closed: closed);
      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      expect(find.text('Simpan perubahan draft?'), findsNothing);
      expect(closed.single(), isTrue);
    });

    testWidgets('Ubah judul lalu back HP: ditanya; Lanjut mengedit tetap; Simpan perubahan menyimpan', (tester) async {
      await phone(tester);
      final s = newState();
      final closed = <bool Function()>[];
      final d = await openDraft(tester, s, closed: closed);
      await tester.enterText(find.byType(TextField).first, 'Judul baru draft');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Simpan perubahan draft?'), findsOneWidget);
      expect(find.text('Simpan perubahan'), findsOneWidget);
      expect(find.text('Lanjut mengedit'), findsOneWidget);
      expect(find.text('Buang perubahan'), findsOneWidget);
      await tester.tap(find.text('Lanjut mengedit'));
      await tester.pumpAndSettle();
      expect(closed.single(), isFalse);

      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan perubahan'));
      await tester.pumpAndSettle();
      expect(closed.single(), isTrue);
      expect(d.title, 'Judul baru draft');
      expect(s.drafts, contains(d));
    });

    testWidgets('Buang perubahan: judul dan jadwal dari editor hari kembali seperti saat dibuka', (tester) async {
      await phone(tester);
      final s = newState();
      final closed = <bool Function()>[];
      final d = await openDraft(tester, s, closed: closed);
      final title0 = d.title, days0 = d.days, key0 = contentKey(d);
      await tester.enterText(find.byType(TextField).first, 'Judul baru draft');
      await tester.tap(find.widgetWithText(NgButton, 'Lanjut ke hari & stop'));
      await tester.pumpAndSettle();
      await tester.tap(iconBtn('Tambah hari'));
      await tester.pumpAndSettle();
      // Draft yang sudah ada: kembali dari editor hari tanpa dialog stop, perubahan tetap di draft.
      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      expect(find.text('Simpan perubahan stop?'), findsNothing);
      expect(d.days, days0 + 1);

      await tester.tap(iconBtn('Kembali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buang perubahan'));
      await tester.pumpAndSettle();
      expect(closed.single(), isTrue);
      expect(d.title, title0);
      expect(d.days, days0);
      expect(contentKey(d), key0, reason: 'draft persis seperti saat dibuka');
      expect(s.drafts, contains(d), reason: 'draft lama tidak dihapus');
    });
  });

  group('Tunas: batas waktu', () {
    testWidgets('Lewat 45 detik: pesan ramah dan Coba lagi', (tester) async {
      await phone(tester);
      final brain = _NeverBrain();
      await tester.pumpWidget(host(newState(), TunasChatPage(brain: brain)));
      await tester.tap(find.text('Cara adopt itinerary'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 44));
      expect(find.byType(SpinIcon), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Tunas kelamaan menjawab. Coba lagi, ya.'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
      expect(find.byType(SpinIcon), findsNothing);
    });
  });
}

/// Otak Tunas yang tidak pernah menjawab, dibungkus batas waktu yang sama dengan GeminiBrain.
class _NeverBrain implements TunasBrain {
  @override
  Future<TunasAnswer> ask(String question) => withTunasTimeout(Completer<TunasAnswer>().future);

  @override
  void reset() {}
}
