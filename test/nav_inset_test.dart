import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/features/explore/creator_profile_page.dart';
import 'package:ngikutaja/features/explore/itinerary_detail_page.dart';
import 'package:ngikutaja/features/notifications/notifications_page.dart';
import 'package:ngikutaja/features/places/place_page.dart';
import 'package:ngikutaja/features/service/data_service.dart' show showSyncMessage, syncMessengerKey;
import 'package:ngikutaja/features/shell/home_shell.dart';
import 'package:ngikutaja/features/trips/adopt_page.dart';
import 'package:ngikutaja/features/trips/trip_forms.dart';
import 'package:ngikutaja/widgets/basics.dart';
import 'package:ngikutaja/widgets/layout.dart' show withNavInset;

// Layar edge-to-edge (Android 15+): bar navigasi HP menutupi bagian bawah layar. Isi bergulir
// harus bisa digeser sampai item atau tombol terakhir berada di atas bar itu dan bisa diketuk.

const _h = 480.0, _nav = 48.0;

AppState newState() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

Widget host(AppState s, Widget home) => AppScope(
  state: s,
  child: MaterialApp(theme: buildTheme(), home: home),
);

/// HP pendek 390x480 (supaya isi halaman perlu digulir) dengan bar navigasi 48 dp di bawah.
Future<void> phoneWithNavBar(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, _h * 3);
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(bottom: _nav * 3);
  addTearDown(tester.view.reset);
}

/// Geser daftar utama halaman sampai ujung bawah.
Future<void> scrollToEnd(WidgetTester tester) async {
  final main = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
  final pos = tester.state<ScrollableState>(main).position;
  expect(pos.maxScrollExtent, greaterThan(0), reason: 'isi halaman harus lebih panjang dari layar agar tes ini berarti');
  pos.jumpTo(pos.maxScrollExtent);
  await tester.pumpAndSettle();
}

/// Bagian bawah [f] berada di atas bar navigasi, bukan di bawahnya.
void expectAboveNavBar(WidgetTester tester, Finder f) {
  expect(tester.getRect(f).bottom, lessThanOrEqualTo(_h - _nav));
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

  testWidgets('withNavInset: inset 0 tidak mengubah padding, inset bawah ditambahkan', (tester) async {
    late EdgeInsets none, nav;
    const base = EdgeInsets.fromLTRB(16, 8, 16, 24);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Builder(builder: (c) => (none = withNavInset(c, base), const SizedBox()).$2),
      ),
    );
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(bottom: _nav)),
        child: Builder(builder: (c) => (nav = withNavInset(c, base), const SizedBox()).$2),
      ),
    );
    expect(none, base);
    expect(nav, const EdgeInsets.fromLTRB(16, 8, 16, 24 + _nav));
  });

  testWidgets('Adopt: tombol "Adopt ke Trip Saya" tidak tertutup bar navigasi dan bisa diketuk', (tester) async {
    await phoneWithNavBar(tester);
    final s = newState();
    await tester.pumpWidget(host(s, AdoptPage(it: s.itinerary('medan'))));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    final btn = find.widgetWithText(NgButton, 'Adopt ke Trip Saya');
    expectAboveNavBar(tester, btn);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.text('Adopt itinerary ini?'), findsOneWidget);
  });

  testWidgets('Edit info trip: tombol "Simpan perubahan" tidak tertutup bar navigasi dan bisa diketuk', (tester) async {
    await phoneWithNavBar(tester);
    final s = newState();
    final trip = s.trips[1];
    await tester.pumpWidget(
      host(
        s,
        Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => EditTripInfoPage(trip: trip))), child: const Text('buka')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    final btn = find.widgetWithText(NgButton, 'Simpan perubahan');
    expectAboveNavBar(tester, btn);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.byType(EditTripInfoPage), findsNothing, reason: 'tersimpan lalu halaman ditutup');
    expect(find.text('Informasi trip tersimpan.'), findsOneWidget);
  });

  testWidgets('Profil creator: itinerary terakhir di grid tidak tertutup bar navigasi dan bisa diketuk', (tester) async {
    await phoneWithNavBar(tester);
    final s = newState();
    final c = s.seed.creators.values.reduce((a, b) => s.byCreator(a).where((x) => !x.isDraft).length >= s.byCreator(b).where((x) => !x.isDraft).length ? a : b);
    final last = s.byCreator(c).where((x) => !x.isDraft).last;
    await tester.pumpWidget(host(s, CreatorProfilePage(c: c)));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    final cell = find.ancestor(of: find.text(last.title), matching: find.byType(Tap)).first;
    expectAboveNavBar(tester, cell);
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.byType(ItineraryDetailPage), findsOneWidget);
    expect(tester.widget<ItineraryDetailPage>(find.byType(ItineraryDetailPage)).it, same(last));
  });

  testWidgets('Tamu: pesan sinkronisasi di bawah mengambang di atas navigasi, tidak menutupinya', (tester) async {
    await phoneWithNavBar(tester);
    final s = newState()..loggedIn = false;
    await tester.pumpWidget(
      AppScope(
        state: s,
        child: MaterialApp(theme: buildTheme(), scaffoldMessengerKey: syncMessengerKey, home: const HomeShell()),
      ),
    );
    await tester.pumpAndSettle();
    showSyncMessage('Itinerary belum bisa dimuat.', retry: () {});
    await tester.pumpAndSettle();
    final snack = find.byType(SnackBar);
    expect(tester.widget<SnackBar>(snack).behavior, SnackBarBehavior.floating);
    final nav = find.byType(BottomNav);
    expect(tester.getRect(snack).bottom, lessThanOrEqualTo(tester.getRect(nav).top), reason: 'snack di atas navigasi bawah');
    expect(tester.getRect(nav).bottom, _h, reason: 'navigasi bawah tetap utuh sampai tepi layar');
    expect(tester.getRect(find.descendant(of: snack, matching: find.byType(Material)).first).left, greaterThan(0), reason: 'tidak membentang penuh');
  });

  testWidgets('Daftar tempat wisata: kartu terakhir tidak tertutup bar navigasi', (tester) async {
    await phoneWithNavBar(tester);
    final s = newState();
    await tester.pumpWidget(host(s, const PlacesPage()));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    final main = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    final last = find.descendant(of: main, matching: find.byType(Tap)).last;
    expectAboveNavBar(tester, last);
  });

  testWidgets('Notifikasi: item terakhir tidak tertutup bar navigasi', (tester) async {
    await phoneWithNavBar(tester);
    final s = newState();
    await tester.pumpWidget(host(s, const NotificationsPage()));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    final main = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    final last = find.descendant(of: main, matching: find.byType(InkWell)).last;
    expectAboveNavBar(tester, last);
  });
}
