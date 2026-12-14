// Riwayat pesanan tiket: jalan untuk membeli tiket lagi tetap ada setelah daftar berisi.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/features/places/place_page.dart';
import 'package:ngikutaja/features/purchase/purchase_pages.dart';

AppState demo() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

Future<void> pump(WidgetTester tester, AppState s) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(), home: const PurchaseHistoryPage())));
  await tester.pump();
}

void main() {
  testWidgets('ada pesanan (mis. menunggu pembayaran): "Beli tiket" di app bar membuka daftar tempat wisata', (tester) async {
    final s = demo();
    expect(s.transactions, isNotEmpty);
    await pump(tester, s);
    expect(find.text('Lihat tempat wisata'), findsNothing);

    await tester.tap(find.text('Beli tiket'));
    await tester.pumpAndSettle();
    expect(find.byType(PlacesPage), findsOneWidget);
  });

  testWidgets('daftar kosong: ajakan di tengah layar, tanpa tombol ganda di app bar', (tester) async {
    final s = demo()..transactions = [];
    await pump(tester, s);
    expect(find.text('Lihat tempat wisata'), findsOneWidget);
    expect(find.text('Beli tiket'), findsNothing);
  });
}
