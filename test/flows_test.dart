import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/auth/login_page.dart';
import 'package:ngikutaja/features/auth/register_page.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/data/places.dart';
import 'package:ngikutaja/features/explore/itinerary_detail_page.dart';
import 'package:ngikutaja/features/explore/post_page.dart';
import 'package:ngikutaja/features/trips/adopt_page.dart';
import 'package:ngikutaja/features/places/place_page.dart';
import 'package:ngikutaja/features/profile/wishlist_page.dart';
import 'package:ngikutaja/features/shell/home_shell.dart';
import 'package:ngikutaja/features/trips/customize_page.dart';
import 'package:ngikutaja/features/trips/trip_detail_page.dart';
import 'package:ngikutaja/widgets/layout.dart' show HeroScrim;
import 'package:ngikutaja/core/format.dart';
import 'package:ngikutaja/widgets/basics.dart';
import 'package:ngikutaja/widgets/inputs.dart' show NgField;

AppState newState({bool loggedIn = true}) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = loggedIn;

Widget host(AppState s, Widget home) => AppScope(
  state: s,
  child: MaterialApp(theme: buildTheme(), home: home),
);

Future<void> phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> tapText(WidgetTester tester, String text, {bool button = false}) async {
  final f = button ? find.widgetWithText(NgButton, text) : find.text(text);
  await tester.ensureVisible(f.first);
  await tester.pump();
  await tester.tap(f.first);
}

void main() {
  // Pakai font asli supaya lebar teks sama dengan aplikasi (font tes bawaan jauh lebih lebar).
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  // Login sungguhan lewat Firebase dites di modul login. Di sini cukup validasi sebelum menghubungi server.
  testWidgets('Login: kolom kosong dan email salah format ditolak sebelum ke server', (tester) async {
    await phone(tester);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const LoginPage()));
    await tapText(tester, 'Masuk', button: true);
    await tester.pump();
    expect(find.text('Isi email dulu'), findsOneWidget);
    expect(find.text('Isi password dulu'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'dinda.saragi');
    await tester.enterText(find.byType(TextField).at(1), 'rahasia123');
    await tapText(tester, 'Masuk', button: true);
    await tester.pump();
    expect(find.text('Format email belum benar'), findsOneWidget);
    expect(s.loggedIn, isFalse);
  });

  testWidgets('Daftar: email kampus dan email selain Gmail diterima, format salah ditolak', (tester) async {
    await phone(tester);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const RegisterPage()));
    final state = tester.state(find.byType(RegisterPage)) as dynamic;
    for (final ok in ['nama@students.usu.ac.id', 'dosen@usu.ac.id', 'saya@yahoo.co.id', 'saya@gmail.com']) {
      await tester.enterText(find.byType(TextField).at(1), ok);
      await tester.pump();
      expect(state.emailFormatErr, isNull, reason: ok);
    }
    await tester.enterText(find.byType(TextField).at(1), 'bukan-email');
    await tester.pump();
    expect(state.emailFormatErr, 'Format email belum benar');
  });

  testWidgets('Adopt itinerary: konfirmasi, proses, berhasil masuk Trip Saya', (tester) async {
    await phone(tester);
    final s = newState();
    final before = s.trips.length;
    await tester.pumpWidget(host(s, ItineraryDetailPage(it: s.itinerary('medan'))));
    await tapText(tester, 'Adopt itinerary', button: true);
    await tester.pumpAndSettle();
    await tapText(tester, 'Adopt ke Trip Saya', button: true);
    await tester.pumpAndSettle();
    expect(find.text('Adopt itinerary ini?'), findsOneWidget);
    await tapText(tester, 'Adopt sekarang', button: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Menyalin itinerary...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Trip berhasil ditambahkan'), findsOneWidget);
    expect(s.trips.length, before + 1);
    expect(s.statusOf(s.trips.first), TripStatus.diadopsi);
  });

  testWidgets('Customize: jadwal bentrok terdeteksi, saran diterapkan, lalu tersimpan', (tester) async {
    await phone(tester);
    final s = newState();
    final t = s.trips.firstWhere((x) => x.id == 'medan-libur');
    t.plan[0].add(Stop(start: '14.00', end: '15.00', name: 'Mie Aceh Titi Bobrok', cat: Category.makan, cost: 75000));
    await tester.pumpWidget(host(s, CustomizePage(trip: t)));
    expect(find.text('Jadwal bertabrakan di Hari 1'), findsOneWidget);
    await tapText(tester, 'Lihat saran');
    await tester.pumpAndSettle();
    expect(find.text('Geser Mie Aceh Titi Bobrok ke 14.45'), findsOneWidget);
    await tapText(tester, 'Terapkan', button: true);
    await tester.pumpAndSettle();
    expect(find.text('Jadwal bertabrakan di Hari 1'), findsNothing);

    await tapText(tester, 'Simpan perubahan', button: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Menyimpan...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    // snackbar "Saran diterapkan" keluar dulu, lalu snackbar sukses masuk
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Perubahan tersimpan. Pengingat ikut diperbarui.'), findsOneWidget);
    expect(t.plan[0].last.start, '14.45');
  });

  testWidgets('Beli tiket Holbung untuk trip: tanggal ikut hari trip, bayar QRIS berhasil', (tester) async {
    await phone(tester);
    final s = newState();
    await tester.pumpWidget(host(s, PlacePage(place: placeById('holbung')!)));
    // Holbung ada di Hari 1 trip "Danau Toba bareng teman kampus" yang mulai hari ini.
    expect(find.textContaining('Ada di trip "Danau Toba bareng teman kampus", Hari 1'), findsOneWidget);
    final plus = find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Tambah');
    await tester.ensureVisible(plus);
    await tester.tap(plus);
    await tester.pump();
    await tester.tap(plus);
    await tester.pump();
    expect(find.text(dateLong(s.today)), findsOneWidget);
    await tapText(tester, 'Lanjut', button: true);
    await tester.pumpAndSettle();
    expect(find.text('2 × Tiket masuk'), findsOneWidget);
    await tapText(tester, 'Pilih pembayaran', button: true);
    await tester.pumpAndSettle();
    await tapText(tester, 'Bayar Rp20.000', button: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Memproses pembayaran...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Pembayaran berhasil'), findsOneWidget);
    final tx = s.transactions.first;
    expect(tx.status, TxStatus.berhasil);
    expect(tx.amount, 20000);
    expect(tx.tripId, 'toba-kampus');
    expect(sameDay(tx.visitDate!, s.today), isTrue);
    expect(find.text(tx.id), findsOneWidget);
  });

  testWidgets('Tiket butuh tanggal kunjungan; kolomnya tidak merah sebelum dipilih', (tester) async {
    await phone(tester);
    final s = newState();
    // Prambanan tidak ada di trip mana pun, jadi tanggal belum terisi.
    await tester.pumpWidget(host(s, PlacePage(place: placeById('prambanan')!)));
    final plus = find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Tambah');
    Finder next() => find.widgetWithText(NgButton, 'Lanjut');
    await tester.ensureVisible(plus.first);
    await tester.tap(plus.first);
    await tester.pump();
    expect(find.text('Pilih tanggal kunjungan dulu'), findsOneWidget);
    expect(tester.widget<NgButton>(next()).onPressed, isNull);
    expect(tester.widget<NgField>(find.widgetWithText(NgField, 'Tanggal kunjungan')).error, isNull);
  });

  testWidgets('Tempat tanpa tiket: hanya info dan "Juga ada di sini", tanpa tombol beli', (tester) async {
    await phone(tester);
    final s = newState();
    await tester.pumpWidget(host(s, PlacePage(place: placeById('malioboro')!)));
    expect(find.text('Belum ada tiket untuk tempat ini di NgikutAja.'), findsOneWidget);
    expect(find.text('Juga ada di sini'), findsOneWidget);
    expect(find.textContaining('Kemeja batik cap'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Tambah'), findsNothing);
    expect(find.widgetWithText(NgButton, 'Lanjut'), findsNothing);
  });

  testWidgets('Create: judul wajib, hari tanpa stop menahan publish', (tester) async {
    await phone(tester);
    final s = newState();
    await tester.pumpWidget(host(s, const CreateItineraryPage()));
    await tapText(tester, 'Lanjut ke hari & stop', button: true);
    await tester.pump();
    expect(find.text('Judul wajib diisi'), findsOneWidget);
    expect(find.text('Lengkapi data yang wajib diisi.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Kuliner Jogja 3 Hari');
    await tapText(tester, 'Lanjut ke hari & stop', button: true);
    await tester.pumpAndSettle();
    expect(find.text('Selesaikan error sebelum lanjut'), findsOneWidget);
    expect(find.text('Belum ada stop'), findsOneWidget);
  });

  testWidgets('Wishlist: hapus lalu urungkan', (tester) async {
    await phone(tester);
    final s = newState();
    await tester.pumpWidget(host(s, const WishlistPage()));
    expect(s.wishlist.length, 3);
    await tester.tap(find.byTooltip('Hapus dari Wishlist').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800)); // animasi masuk snackbar
    expect(s.wishlist.length, 2);
    expect(find.text('Danau Toba 2 dihapus dari Wishlist'), findsOneWidget);
    await tester.tap(find.text('Urungkan'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.wishlist.length, 3);
  });

  testWidgets('Tamu: tombol wishlist di hasil Cari membuka sheet login', (tester) async {
    await phone(tester);
    final s = newState(loggedIn: false);
    // Tab aktif disimpan global: kembalikan ke Explore supaya tes berikutnya tidak mulai di Cari.
    addTearDown(() => shellTab.value = tabExplore);
    await tester.pumpWidget(host(s, const HomeShell()));
    await tester.pump(const Duration(seconds: 1));
    // Grid feed Explore tidak punya tombol simpan; tombolnya ada di hasil Cari dan di detail.
    await tester.tap(find.text('Cari').last);
    await tester.pumpAndSettle();
    // Kota populer di halaman jelajah Cari.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Medan, ')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Simpan ke Wishlist').first);
    await tester.pumpAndSettle();
    expect(find.text('Masuk dulu ke akunmu'), findsOneWidget);
    expect(s.wishlist.length, 3); // tidak berubah
  });

  testWidgets('Tamu: postingan bisa dilihat, jadwal dan adopt diminta masuk', (tester) async {
    await phone(tester);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const HomeShell()));
    await tester.pump(const Duration(seconds: 1));
    // Beranda menampilkan itinerary dari lingkaran akun (atau yang populer kalau belum ada).
    final it = s.homeFeed().isNotEmpty ? s.homeFeed().first : s.trending().first;
    await tester.tap(find.text(it.title).first);
    await tester.pumpAndSettle();
    expect(find.byType(PostPage), findsOneWidget, reason: 'postingan dibuka dulu, bukan langsung detail');
    expect(find.text('Masuk dulu ke akunmu'), findsNothing);

    await tester.tap(find.text('Adopt itinerary'));
    await tester.pumpAndSettle();
    expect(find.text('Masuk dulu ke akunmu'), findsOneWidget);
    expect(find.byType(AdoptPage), findsNothing);
    Navigator.of(tester.element(find.text('Masuk dulu ke akunmu'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Masuk dulu ke akunmu'), findsNothing);

    await tester.tap(find.text('Jadwal dan rute'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Jadwal lengkap, peta rute'), findsOneWidget);
    expect(find.byType(ItineraryDetailPage), findsNothing);
  });

  testWidgets('Sudah masuk: postingan punya tombol adopt dan tautan ke detail', (tester) async {
    await phone(tester);
    final s = newState();
    await tester.pumpWidget(host(s, const HomeShell()));
    await tester.pump(const Duration(seconds: 1));
    final it = s.homeFeed().isNotEmpty ? s.homeFeed().first : s.trending().first;
    await tester.tap(find.text(it.title).first);
    await tester.pumpAndSettle();
    expect(find.byType(PostPage), findsOneWidget);
    expect(find.byType(ItineraryDetailPage), findsNothing);

    await tester.tap(find.text('Adopt itinerary'));
    await tester.pumpAndSettle();
    expect(find.byType(AdoptPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(AdoptPage))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Jadwal dan rute'));
    await tester.pumpAndSettle();
    expect(find.byType(ItineraryDetailPage), findsOneWidget);
    expect(find.text('Masuk dulu ke akunmu'), findsNothing);
  });

  testWidgets('Halaman berfoto hero: status bar diberi latar begitu halaman digulir', (tester) async {
    await phone(tester);
    tester.view.padding = const FakeViewPadding(top: 24 * 3);
    final s = newState();
    await tester.pumpWidget(host(s, TripDetailPage(trip: s.trips[1])));
    await tester.pump(const Duration(seconds: 1));
    double scrim() => tester.widget<AnimatedOpacity>(find.descendant(of: find.byType(HeroScrim), matching: find.byType(AnimatedOpacity))).opacity;
    expect(scrim(), 0, reason: 'di atas foto status bar tetap transparan');
    // Geser sedikit saja sudah cukup: tombol kembali tidak boleh lewat di bawah jam.
    await tester.drag(find.byType(ListView).first, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(scrim(), 1);
    await tester.drag(find.byType(ListView).first, const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(scrim(), 0);
  });
}
