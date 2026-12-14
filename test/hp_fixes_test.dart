import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/create/day_editor_page.dart';
import 'package:ngikutaja/features/explore/creator_profile_page.dart';
import 'package:ngikutaja/features/profile/people_page.dart';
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
}
