import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/features/create/day_editor_page.dart';
import 'package:ngikutaja/features/explore/creator_profile_page.dart';
import 'package:ngikutaja/features/profile/people_page.dart';
import 'package:ngikutaja/features/shell/home_shell.dart';
import 'package:ngikutaja/features/trips/trip_detail_page.dart';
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
      await tester.tap(find.text('Pakai jadwal dari trip ini'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateItineraryPage), findsOneWidget);
      expect(s.editing!.plan[1].last.name, 'Merdeka Walk');
      expect(own.plan[1].length, 1);
    });
  });
}
