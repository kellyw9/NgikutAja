import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/core/format.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/auth/splash_page.dart';
import 'package:ngikutaja/features/purchase/purchase_pages.dart';
import 'package:ngikutaja/features/service/data_service.dart' show serverReason;
import 'package:ngikutaja/features/trips/schedule_logic.dart';
import 'package:ngikutaja/navigation/auth_wrapper.dart';

void main() {
  testWidgets('Pengguna baru langsung melihat onboarding', (tester) async {
    // Aplikasi dibuka lewat AuthWrapper; onboarding tampil sebelum pengecekan login Firebase.
    final state = AppState(null, now: DateTime(2026, 11, 4), watchNetwork: false);
    await tester.pumpWidget(NgikutAjaApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('Rencana liburan dari orang yang sudah ke sana'), findsOneWidget);
  });

  testWidgets('Splash pembuka tampil dulu, lalu pindah ke onboarding', (tester) async {
    resetIntroForTest();
    final state = AppState(null, now: DateTime(2026, 11, 4), watchNetwork: false);
    await tester.pumpWidget(NgikutAjaApp(state: state));
    expect(find.byType(SplashPage), findsOneWidget);
    expect(find.text('Liburan tinggal ngikut.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SplashPage), findsOneWidget, reason: 'animasi jejak rute belum selesai');
    await tester.pumpAndSettle();
    expect(find.byType(SplashPage), findsNothing);
    expect(find.text('Rencana liburan dari orang yang sudah ke sana'), findsOneWidget);
  });

  testWidgets('Kurangi gerakan aktif: splash dan transisi dilewati', (tester) async {
    resetIntroForTest();
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final state = AppState(null, now: DateTime(2026, 11, 4), watchNetwork: false);
    await tester.pumpWidget(NgikutAjaApp(state: state));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SplashPage), findsNothing);
    expect(find.text('Rencana liburan dari orang yang sudah ke sana'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('Rincian pembayaran: semua nilai rata kanan di satu garis', (tester) async {
    tester.view.physicalSize = const Size(360, 740) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false);
    await tester.pumpWidget(
      AppScope(
        state: s,
        child: MaterialApp(theme: buildTheme(), home: PaymentStatusPage(tx: s.transactions[2])),
      ),
    );
    await tester.pumpAndSettle();
    final rights = [for (final v in ['Pulau Padar', '2 Tiket masuk kawasan', 'E-Wallet', 'Rp300.000']) tester.getRect(find.text(v)).right];
    for (final r in rights) {
      expect(r, moreOrLessEquals(rights.first, epsilon: .5));
    }
  });

  test('Pesan gagal ke server ditulis untuk pengguna, bukan teks exception', () {
    expect(serverReason(TimeoutException('x', const Duration(seconds: 15))), 'Koneksi ke server terlalu lama.');
    expect(serverReason(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')), 'Server tidak bisa dihubungi. Cek koneksi internet.');
    expect(serverReason(FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied')), 'Server menolak akses ke data ini.');
    expect(serverReason(StateError('rusak')), 'Terjadi kesalahan di server.');
  });

  test('Estimasi itinerary dihitung dari biaya aktivitas', () {
    final state = AppState(null, now: DateTime(2026, 11, 4), watchNetwork: false);
    expect(state.itinerary('medan').estimate, 850000);
    expect(state.itinerary('toba').estimate, 1100000);
    expect(state.itinerary('medan').places, 12);
  });

  test('Jadwal bertabrakan terdeteksi dan saran menggeser jam', () {
    final day = [
      Stop(start: '13.00', end: '14.30', name: 'Tjong A Fie Mansion', cat: Category.budaya),
      Stop(start: '14.00', end: '15.00', name: 'Mie Aceh Titi Bobrok', cat: Category.makan),
    ];
    expect(conflictsIn(day), [(0, 1)]);
    final (issues, tips) = analyze([day]);
    expect(issues.single.conflict, isTrue);
    tips.first.apply([day]);
    expect(day[1].start, '14.45');
    expect(conflictsIn(day), isEmpty);
  });

  test('Format rupiah dan jam', () {
    expect(rp(1100000), 'Rp1.100.000');
    expect(rp(-97000), '−Rp97.000');
    expect(fromMinutes(toMinutes('13.15') + 90), '14.45');
  });
}
