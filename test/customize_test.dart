import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/trips/customize_page.dart';
import 'package:ngikutaja/features/trips/schedule_logic.dart';
import 'package:ngikutaja/widgets/ui.dart';

// Jaring pengaman fitur Customize yang sudah ada, sebelum Create diselaraskan (Fitur 2).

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

Stop st(String name, String start, String end, {String? placeId}) => Stop(start: start, end: end, name: name, cat: Category.budaya, placeId: placeId);

/// Trip 3 hari yang belum berjalan (mulai 12 Des 2026, "hari ini" 4 Nov 2026).
Trip tripUji({
  Map<String, String>? checkins,
  List<Expense>? expenses,
  List<TripPhoto>? photos,
  Map<int, JournalEntry>? journal,
}) => Trip(
  id: 'uji',
  title: 'Trip uji',
  city: 'Medan',
  region: 'Medan, Sumatera Utara',
  start: DateTime(2026, 12, 12),
  cover: null,
  dayTitles: ['Hari 1', 'Hari 2', 'Hari 3'],
  plan: [
    [st('Istana Maimun', '08.00', '09.00'), st('Masjid Raya', '09.30', '11.00'), st('Tjong A Fie', '12.00', '13.00')],
    [st('Kesawan', '09.00', '10.00'), st('Merdeka Walk', '10.30', '11.30')],
    [st('Bandara', '10.00', '11.00')],
  ],
  checkins: checkins,
  expenses: expenses,
  photos: photos,
  journal: journal,
);

Expense biaya(int day) => Expense(id: 'e$day', name: 'Makan', cat: ExpenseCat.makan, amount: 50000, by: 'Dinda', day: day, time: '12.00');
TripPhoto foto(int day, String caption) => TripPhoto(src: 'soto', day: day, caption: caption, time: '10.00');

/// Hasil halaman yang dibuka lewat [open].
class Opened<T> {
  T? value;
  bool closed = false;
}

/// Buka [page] di atas halaman peluncur supaya pop dan hasilnya bisa diperiksa.
Future<Opened<T>> open<T>(WidgetTester tester, AppState s, Widget page) async {
  final r = Opened<T>();
  await tester.pumpWidget(
    host(
      s,
      Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                r.value = await Navigator.push<T>(c, MaterialPageRoute<T>(builder: (_) => page));
                r.closed = true;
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
  return r;
}

Future<void> tapIn(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Finder button(String text) => find.widgetWithText(NgButton, text);
Finder iconBtn(String label) => find.byWidgetPredicate((w) => w is IconBtn && w.label == label);
Finder field(String label) => find.widgetWithText(NgField, label);
String fieldValue(WidgetTester tester, String label) => tester.widget<NgField>(field(label)).value!;

/// Isi pemilih jam Material lewat mode ketik (jam 24).
Future<void> typeTime(WidgetTester tester, String hh, String mm) async {
  await tester.tap(find.byWidgetPredicate((w) => w is Icon && (w.icon == Icons.keyboard_outlined || w.icon == Icons.keyboard)));
  await tester.pumpAndSettle();
  final inputs = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
  await tester.enterText(inputs.at(0), hh);
  await tester.enterText(inputs.at(1), mm);
  await tester.tap(find.text('Pilih'));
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

  group('reorderWithTimes', () {
    // A 08.00–09.00 (60), B 09.30–11.00 (90), C 12.00–13.00 (60)
    List<Stop> hari() => [st('A', '08.00', '09.00'), st('B', '09.30', '11.00'), st('C', '12.00', '13.00')];
    List<String> jadwal(List<Stop> d) => [for (final s in d) '${s.name} ${s.start}–${s.end}'];

    test('ke paling bawah: mulai 15 menit setelah aktivitas di atasnya, durasi tetap', () {
      final d = hari();
      final r = reorderWithTimes(d, 0, 2)!;
      expect(jadwal(r.day), ['B 09.30–11.00', 'C 12.00–13.00', 'A 13.15–14.15']);
      expect(r.stop.name, 'A');
      expect(r.moved, isEmpty);
    });

    test('ke paling atas: selesai 15 menit sebelum aktivitas di bawahnya', () {
      final r = reorderWithTimes(hari(), 2, 0)!;
      expect(jadwal(r.day), ['C 06.45–07.45', 'A 08.00–09.00', 'B 09.30–11.00']);
    });

    test('ke tengah: aktivitas sesudahnya yang bertabrakan ikut mundur, durasi semua tetap', () {
      final d = hari();
      final before = {for (final s in d) s.name: s.duration};
      final r = reorderWithTimes(d, 0, 1)!;
      expect(jadwal(r.day), ['B 09.30–11.00', 'A 11.15–12.15', 'C 12.30–13.30']);
      expect(r.moved, ['C ikut mundur ke 12.30–13.30']);
      for (final s in r.day) {
        expect(s.duration, before[s.name], reason: s.name);
      }
    });

    test('mulai dibatasi 00.00 kalau digeser ke atas aktivitas yang sangat pagi', () {
      final d = [st('Subuh', '00.30', '01.00'), st('Siang', '12.00', '14.00')];
      final r = reorderWithTimes(d, 1, 0)!;
      expect(jadwal(r.day), ['Siang 00.00–02.00', 'Subuh 02.15–02.45']);
    });

    test('null kalau aktivitas yang digeser melewati 23.59; jadwal tidak berubah', () {
      final d = [st('A', '08.00', '09.00'), st('B', '22.00', '23.30')];
      expect(reorderWithTimes(d, 0, 1), isNull);
      expect(jadwal(d), ['A 08.00–09.00', 'B 22.00–23.30']);
    });

    test('null kalau aktivitas yang ikut mundur melewati 23.59; jadwal tidak berubah', () {
      final d = [st('P', '09.00', '09.30'), st('Q', '22.00', '23.00'), st('R', '23.20', '23.55')];
      expect(reorderWithTimes(d, 0, 1), isNull);
      expect(jadwal(d), ['P 09.00–09.30', 'Q 22.00–23.00', 'R 23.20–23.55']);
    });
  });

  group('Customize: hapus hari', () {
    Future<void> hapusHari(WidgetTester tester, int n) async {
      await tester.tap(find.text('Hari $n').first);
      await tester.pumpAndSettle();
      await tapIn(tester, iconBtn('Menu hari'));
      await tapIn(tester, find.text('Hapus Hari $n'));
    }

    testWidgets('hari tanpa data: dihapus, hari sesudahnya maju, tersimpan setelah Simpan perubahan', (tester) async {
      await phone(tester);
      final s = newState();
      // Data di hari sebelumnya tidak menghalangi.
      final t = tripUji(checkins: {'0-0': '08.05'}, expenses: [biaya(0)], photos: [foto(0, 'Pagi')], journal: {0: JournalEntry(title: 'H1', text: '')});
      await tester.pumpWidget(host(s, CustomizePage(trip: t)));
      await hapusHari(tester, 2);
      expect(find.text('Hapus Hari 2?'), findsOneWidget);
      await tapIn(tester, button('Hapus hari'));
      expect(find.text('Hapus Hari 2?'), findsNothing);
      expect(t.plan.length, 3, reason: 'belum disimpan');

      await tapIn(tester, button('Simpan perubahan'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(t.plan.length, 2);
      expect(t.plan[1].single.name, 'Bandara', reason: 'Hari 3 maju jadi Hari 2');
      expect(t.dayTitles, ['Hari 1', 'Hari 2']);
    });

    final penghalang = <String, Trip Function()>{
      'check-in di hari itu': () => tripUji(checkins: {'1-0': '09.05'}),
      'check-in di hari sesudahnya': () => tripUji(checkins: {'2-0': '10.05'}),
      'pengeluaran': () => tripUji(expenses: [biaya(2)]),
      'foto perjalanan': () => tripUji(photos: [foto(1, 'Kesawan')]),
      'jurnal': () => tripUji(journal: {2: JournalEntry(title: 'Pulang', text: 'Sampai.')}),
    };
    for (final e in penghalang.entries) {
      testWidgets('ditolak kalau ada ${e.key}', (tester) async {
        await phone(tester);
        final t = e.value();
        await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
        await hapusHari(tester, 2);
        expect(find.text('Hari 2 belum bisa dihapus'), findsOneWidget);
        await tapIn(tester, button('Mengerti'));
        expect(find.text('Hari 2'), findsWidgets);
        expect(find.text('Hari 3'), findsWidgets, reason: 'jumlah hari tetap');
        await tester.tap(iconBtn('Tutup'));
        await tester.pumpAndSettle();
        expect(find.text('Buang perubahan?'), findsNothing, reason: 'tidak ada perubahan');
      });
    }
  });

  group('Customize: hari ber-check-in', () {
    Trip t0() => tripUji(checkins: {'0-0': '08.05'});
    List<String> urutan(Trip t) => [for (final s in t.plan[0]) s.name];

    testWidgets('ubah urutan ditolak', (tester) async {
      await phone(tester);
      final t = t0();
      await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
      tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 2);
      await tester.pumpAndSettle();
      expect(find.text('Ubah urutan belum bisa dilakukan'), findsOneWidget);
      await tapIn(tester, button('Mengerti'));
      final names = tester.widgetList<StopRow>(find.byType(StopRow)).map((r) => r.st.name).toList();
      expect(names, ['Istana Maimun', 'Masjid Raya', 'Tjong A Fie']);
    });

    testWidgets('ubah urutan di hari tanpa check-in tetap bisa, jam ikut urutan', (tester) async {
      await phone(tester);
      final t = t0();
      await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
      await tester.tap(find.text('Hari 2').first);
      await tester.pumpAndSettle();
      tester.widget<ReorderableListView>(find.byType(ReorderableListView)).onReorderItem!(0, 1);
      await tester.pumpAndSettle();
      expect(find.textContaining('Kesawan sekarang 11.45–12.45'), findsOneWidget);
    });

    testWidgets('pindahkan ditolak', (tester) async {
      await phone(tester);
      final t = t0();
      await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
      await tapIn(tester, find.text('Pindahkan').first);
      expect(find.text('Pindahkan aktivitas belum bisa dilakukan'), findsOneWidget);
      expect(find.text('Pindahkan ke Hari 2'), findsNothing);
    });

    testWidgets('hapus dari daftar ditolak', (tester) async {
      await phone(tester);
      final t = t0();
      await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
      await tapIn(tester, find.text('Hapus').first);
      expect(find.text('Hapus aktivitas belum bisa dilakukan'), findsOneWidget);
      expect(find.text('Hapus Istana Maimun?'), findsNothing);
    });

    testWidgets('hapus lewat halaman Edit ditolak, jadwal tetap', (tester) async {
      await phone(tester);
      final t = t0();
      await tester.pumpWidget(host(newState(), CustomizePage(trip: t)));
      await tapIn(tester, find.text('Edit').first);
      await tapIn(tester, button('Hapus aktivitas'));
      await tapIn(tester, button('Hapus aktivitas').last);
      expect(find.text('Hapus aktivitas belum bisa dilakukan'), findsOneWidget);
      await tapIn(tester, button('Mengerti'));
      expect(tester.widgetList<StopRow>(find.byType(StopRow)).length, 3);
      expect(urutan(t), ['Istana Maimun', 'Masjid Raya', 'Tjong A Fie']);
    });
  });

  group('EditStopPage: jam dan durasi', () {
    Future<Opened<StopEditResult>> buka(WidgetTester tester, Stop s) async {
      await phone(tester);
      return open<StopEditResult>(tester, newState(), EditStopPage(stop: s, dayLabel: 'Hari 1', city: 'Medan'));
    }

    testWidgets('pilih durasi di sheet: jam selesai dihitung ulang', (tester) async {
      final r = await buka(tester, st('Istana Maimun', '09.00', '10.00'));
      await tapIn(tester, field('Durasi'));
      expect(find.text('Durasi aktivitas'), findsOneWidget);
      final wheels = find.byType(CupertinoPicker);
      await tester.timedDrag(wheels.at(0), const Offset(0, -80), const Duration(milliseconds: 800)); // 1 jam -> 3 jam
      await tester.pumpAndSettle();
      await tester.timedDrag(wheels.at(1), const Offset(0, -120), const Duration(milliseconds: 800)); // 0 -> 15 menit
      await tester.pumpAndSettle();
      expect(find.text('Durasi 3 jam 15 menit.'), findsOneWidget);
      await tapIn(tester, button('Pilih'));
      expect(fieldValue(tester, 'Durasi'), '3 jam 15 menit');
      expect(fieldValue(tester, 'Jam selesai'), '12.15');
      await tapIn(tester, button('Simpan perubahan'));
      expect(r.value!.stop!.end, '12.15');
      expect(r.value!.stop!.start, '09.00');
    });

    testWidgets('jam selesai diisi langsung: durasi ikut berubah', (tester) async {
      final r = await buka(tester, st('Istana Maimun', '09.00', '10.00'));
      await tapIn(tester, field('Jam selesai'));
      await typeTime(tester, '11', '40');
      expect(fieldValue(tester, 'Jam selesai'), '11.40');
      expect(fieldValue(tester, 'Durasi'), '2 jam 40 menit');
      await tapIn(tester, button('Simpan perubahan'));
      expect(r.value!.stop!.end, '11.40');
    });

    testWidgets('jam selesai sebelum jam mulai: error tampil dan Simpan tertahan', (tester) async {
      final r = await buka(tester, st('Istana Maimun', '09.00', '10.00'));
      await tapIn(tester, field('Jam selesai'));
      await typeTime(tester, '08', '30');
      expect(find.text('Jam selesai harus setelah jam mulai'), findsOneWidget);
      expect(fieldValue(tester, 'Jam selesai'), '08.30');
      expect(fieldValue(tester, 'Durasi'), '1 jam', reason: 'durasi tidak diubah');
      expect(tester.widget<NgButton>(button('Simpan perubahan')).onPressed, isNull);
      expect(tester.widget<NgButton>(button('Simpan')).onPressed, isNull);
      expect(r.closed, isFalse);
      // Diperbaiki: error hilang dan bisa disimpan lagi.
      await tapIn(tester, field('Jam selesai'));
      await typeTime(tester, '10', '30');
      expect(find.text('Jam selesai harus setelah jam mulai'), findsNothing);
      await tapIn(tester, button('Simpan perubahan'));
      expect(r.value!.stop!.end, '10.30');
    });

    testWidgets('durasi lebih dari 12 jam: peringatan, tetap bisa disimpan', (tester) async {
      final r = await buka(tester, st('Danau Toba', '09.00', '10.00'));
      await tapIn(tester, field('Jam selesai'));
      await typeTime(tester, '22', '30');
      expect(fieldValue(tester, 'Durasi'), '13 jam 30 menit');
      expect(find.text('Durasi lebih dari 12 jam. Pastikan jamnya sudah benar.'), findsOneWidget);
      expect(tester.widget<NgButton>(button('Simpan perubahan')).onPressed, isNotNull);
      await tapIn(tester, button('Simpan perubahan'));
      expect(r.value!.stop!.start, '09.00');
      expect(r.value!.stop!.end, '22.30');
    });
  });

  group('confirmLeave', () {
    group('EditStopPage', () {
      Future<Opened<StopEditResult>> bukaLaluUbah(WidgetTester tester) async {
        await phone(tester);
        final r = await open<StopEditResult>(tester, newState(), EditStopPage(stop: st('Istana Maimun', '09.00', '10.00'), dayLabel: 'Hari 1', city: 'Medan'));
        await tester.enterText(find.descendant(of: field('Nama tempat'), matching: find.byType(EditableText)), 'Istana Maimun Medan');
        await tester.pump();
        await tester.tap(iconBtn('Tutup'));
        await tester.pumpAndSettle();
        expect(find.text('Buang perubahan?'), findsOneWidget);
        return r;
      }

      testWidgets('tanpa perubahan: langsung tertutup tanpa dialog', (tester) async {
        await phone(tester);
        final r = await open<StopEditResult>(tester, newState(), EditStopPage(stop: st('Istana Maimun', '09.00', '10.00'), dayLabel: 'Hari 1'));
        await tester.tap(iconBtn('Tutup'));
        await tester.pumpAndSettle();
        expect(find.text('Buang perubahan?'), findsNothing);
        expect(r.closed, isTrue);
        expect(r.value, isNull);
      });

      testWidgets('Lanjut mengedit: tetap di halaman, isian tetap', (tester) async {
        final r = await bukaLaluUbah(tester);
        await tapIn(tester, button('Lanjut mengedit'));
        expect(r.closed, isFalse);
        expect(find.text('Istana Maimun Medan'), findsOneWidget);
      });

      testWidgets('Buang perubahan: tertutup tanpa hasil', (tester) async {
        final r = await bukaLaluUbah(tester);
        await tapIn(tester, button('Buang perubahan'));
        expect(r.closed, isTrue);
        expect(r.value, isNull);
      });

      testWidgets('Simpan dan keluar: tertutup dengan isian baru', (tester) async {
        final r = await bukaLaluUbah(tester);
        await tapIn(tester, button('Simpan dan keluar'));
        expect(r.closed, isTrue);
        expect(r.value!.stop!.name, 'Istana Maimun Medan');
      });
    });

    group('Customize', () {
      Future<(Opened<Object?>, Trip)> bukaLaluHapusStop(WidgetTester tester) async {
        await phone(tester);
        final t = tripUji();
        final r = await open<Object?>(tester, newState(), CustomizePage(trip: t));
        await tapIn(tester, find.text('Hapus').first);
        await tapIn(tester, button('Hapus aktivitas'));
        await tester.tap(iconBtn('Tutup'));
        await tester.pumpAndSettle();
        expect(find.text('Buang perubahan?'), findsOneWidget);
        expect(find.text('Ada 1 perubahan yang belum disimpan.'), findsOneWidget);
        return (r, t);
      }

      testWidgets('Lanjut mengedit: tetap di halaman, perubahan tetap di layar', (tester) async {
        final (r, t) = await bukaLaluHapusStop(tester);
        await tapIn(tester, button('Lanjut mengedit'));
        expect(r.closed, isFalse);
        expect(tester.widgetList<StopRow>(find.byType(StopRow)).length, 2);
        expect(t.plan[0].length, 3, reason: 'belum disimpan');
      });

      testWidgets('Buang perubahan: keluar, trip tidak berubah', (tester) async {
        final (r, t) = await bukaLaluHapusStop(tester);
        await tapIn(tester, button('Buang perubahan'));
        expect(r.closed, isTrue);
        expect(t.plan[0].length, 3);
      });

      testWidgets('Simpan dan keluar: tersimpan lalu keluar', (tester) async {
        final (r, t) = await bukaLaluHapusStop(tester);
        await tester.tap(button('Simpan dan keluar'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Menyimpan...'), findsOneWidget);
        expect(r.closed, isFalse, reason: 'keluar hanya setelah simpan berhasil');
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(r.closed, isTrue);
        expect([for (final s in t.plan[0]) s.name], ['Masjid Raya', 'Tjong A Fie']);
      });
    });
  });

  testWidgets('Foto perjalanan: terbaru paling kiri, di sebelah tombol tambah', (tester) async {
    await phone(tester);
    final s = newState();
    final t = tripUji(photos: [foto(0, 'Foto pertama'), foto(0, 'Foto kedua')]);
    // Foto baru selalu ditambahkan di akhir daftar.
    s.addPhoto(t, foto(1, 'Foto terbaru'));
    expect(t.photos.last.caption, 'Foto terbaru');
    await tester.pumpWidget(host(s, CustomizePage(trip: t)));
    await tester.pumpAndSettle();
    double x(String caption) => tester.getTopLeft(find.byWidgetPredicate((w) => w is Photo && w.semantic == caption)).dx;
    final add = tester.getTopLeft(find.byType(AddPhotoTile)).dx;
    expect(add, lessThan(x('Foto terbaru')));
    expect(x('Foto terbaru'), lessThan(x('Foto kedua')));
    expect(x('Foto kedua'), lessThan(x('Foto pertama')));
  });
}
