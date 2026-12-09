// Pembayaran lewat Midtrans (backend `backend/`), tanpa jaringan: Firestore tiruan dan backend tiruan.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/data/places.dart';
import 'package:ngikutaja/features/purchase/purchase_pages.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/service/payment_api.dart';
import 'package:ngikutaja/widgets/basics.dart';

AppState newState() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

OrderDraft draft(AppState s) {
  final p = placeById('maimun')!;
  return OrderDraft(place: p, lines: [OrderLine(p.offers.first, 2)], visitDate: s.today.add(const Duration(days: 3)));
}

Widget host(AppState s, Widget home) => AppScope(
  state: s,
  child: MaterialApp(theme: buildTheme(), home: home),
);

void main() {
  group('DataService', () {
    test('startGateway menyimpan pesanan Midtrans sekali lalu meminta halaman bayar', () async {
      final db = FakeFirebaseFirestore();
      final calls = <(String, String)>[];
      final data = DataService(
        'budi',
        db: db,
        idToken: () async => 'token-budi',
        snap: ({required orderId, required idToken}) async {
          calls.add((orderId, idToken));
          return 'https://app.sandbox.midtrans.com/snap/v4/redirection/abc';
        },
      );
      final s = newState();
      final p = placeById('maimun')!;
      final tx = s.startPayment(p, [OrderLine(p.offers.first, 2)], method: 'Midtrans', visitDate: s.today, gateway: 'midtrans');

      final url = await data.startGateway(tx);
      expect(url, contains('snap/v4/redirection'));
      expect(tx.payUrl, url);
      expect(calls.single, (data.purchaseId(tx), 'token-budi'));

      final doc = await db.collection('purchases').doc(data.purchaseId(tx)).get();
      expect(doc.data()!['gateway'], 'midtrans');
      expect(doc.data()!['status'], 'pending');
      expect(doc.data()!.containsKey('payUrl'), isFalse, reason: 'alamat halaman bayar diisi backend, bukan aplikasi');

      // "Coba lagi": dokumen tidak ditulis ulang, backend dipanggil lagi (dan memakai Snap yang lama).
      await db.collection('purchases').doc(data.purchaseId(tx)).update({'note': 'tetap'});
      await data.startGateway(tx);
      expect(calls.length, 2);
      expect((await db.collection('purchases').doc(data.purchaseId(tx)).get()).data()!['note'], 'tetap');
    });

    test('savePayment tidak menulis pesanan Midtrans; status diikuti dari dokumen yang diubah backend', () async {
      final db = FakeFirebaseFirestore();
      final data = DataService('budi', db: db, idToken: () async => 't', snap: ({required orderId, required idToken}) async => 'u');
      final s = newState();
      final p = placeById('maimun')!;
      final tx = s.startPayment(p, [OrderLine(p.offers.first, 1)], method: 'Midtrans', visitDate: s.today, gateway: 'midtrans');
      await data.savePayment(tx);
      expect((await db.collection('purchases').get()).docs, isEmpty);

      await data.startGateway(tx);
      final events = <(TxStatus, String, String?)>[];
      final sub = data.watchPayment(tx).listen(events.add);
      await Future<void>.delayed(Duration.zero);
      // Backend menerima notifikasi Midtrans lalu mengubah dokumen.
      await db.collection('purchases').doc(data.purchaseId(tx)).update({'status': 'berhasil', 'method': 'QRIS', 'payUrl': 'https://pay'});
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(events.last, (TxStatus.berhasil, 'QRIS', 'https://pay'));

      final back = orderFromMap('x', (await db.collection('purchases').doc(data.purchaseId(tx)).get()).data()!);
      expect(back.viaMidtrans, isTrue);
      expect(back.payUrl, 'https://pay');
    });

    test('pesanan yang dimuat dari server tidak ditulis ulang saat "Coba lagi"', () async {
      final db = FakeFirebaseFirestore();
      final data = DataService('budi', db: db, idToken: () async => 't', snap: ({required orderId, required idToken}) async => 'https://pay');
      final date = DateTime(2026, 12, 8, 10);
      final id = 'budi_${date.millisecondsSinceEpoch}';
      await db.collection('purchases').doc(id).set({
        'placeId': 'maimun', 'items': [], 'status': 'pending', 'gateway': 'midtrans', 'amount': 0,
        'date': Timestamp.fromDate(date), 'note': 'dari server',
      });
      final tx = orderFromMap(id, (await db.collection('purchases').doc(id).get()).data()!);
      expect(tx.savedRemote, isTrue);
      expect(tx.viaMidtrans, isTrue);
      expect(await data.startGateway(tx), 'https://pay');
      expect((await db.collection('purchases').doc(id).get()).data()!['note'], 'dari server', reason: 'dokumen tidak ditulis ulang');
    });

    test('pesanan lama tanpa field gateway dibaca sebagai simulasi', () {
      final tx = orderFromMap('x', {'placeId': 'maimun', 'items': [], 'status': 'pending'});
      expect(tx.gateway, 'simulasi');
      expect(tx.viaMidtrans, isFalse);
    });
  });

  group('Halaman bayar', () {
    late List<Uri> opened;
    late Future<bool> Function(Uri) original;

    setUp(() {
      opened = [];
      original = launchPayPage;
      launchPayPage = (u) async {
        opened.add(u);
        return true;
      };
    });
    tearDown(() => launchPayPage = original);

    Future<void> phone(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    testWidgets('Midtrans: halaman bayar dibuka, status berubah sendiri saat backend menandai berhasil', (tester) async {
      await phone(tester);
      final s = newState();
      final remote = StreamController<(TxStatus, String, String?)>.broadcast();
      addTearDown(remote.close);
      s.onStartGateway = (tx) async {
        tx.payUrl = 'https://app.sandbox.midtrans.com/snap/v4/redirection/abc';
        return tx.payUrl!;
      };
      s.onWatchPayment = (tx) => remote.stream;
      await tester.pumpWidget(host(s, PaymentPage(draft: draft(s))));

      expect(find.textContaining('Mode uji Midtrans (sandbox)'), findsOneWidget);
      expect(find.textContaining('Metode dipilih di halaman Midtrans'), findsOneWidget);
      expect(find.text('Pilih metode pembayaran'), findsNothing);
      await tester.tap(find.widgetWithText(NgButton, 'Bayar Rp20.000'));
      await tester.pumpAndSettle();

      expect(opened.single.toString(), contains('snap/v4/redirection/abc'));
      final tx = s.transactions.first;
      expect(tx.viaMidtrans, isTrue);
      expect(find.text('Menunggu pembayaran'), findsOneWidget);
      expect(find.text('Simulasikan bayar berhasil'), findsNothing, reason: 'Midtrans tidak bisa ditandai lunas dari HP');

      await tester.tap(find.widgetWithText(NgButton, 'Buka halaman pembayaran'));
      expect(opened.length, 2);

      remote.add((TxStatus.berhasil, 'QRIS', tx.payUrl));
      await tester.pumpAndSettle();
      expect(find.text('Pembayaran berhasil'), findsOneWidget);
      expect(tx.method, 'QRIS');
    });

    testWidgets('Midtrans: gagal membuat halaman bayar, pesan jelas, lalu "Coba lagi" berhasil', (tester) async {
      await phone(tester);
      final s = newState();
      var attempts = 0;
      s.onStartGateway = (tx) async {
        attempts++;
        if (attempts == 1) throw PaymentApiException('Login tidak valid. Masuk ulang lalu coba lagi.', 401);
        tx.payUrl = 'https://pay/ok';
        return tx.payUrl!;
      };
      s.onWatchPayment = (tx) => const Stream.empty();
      await tester.pumpWidget(host(s, PaymentPage(draft: draft(s))));
      await tester.tap(find.widgetWithText(NgButton, 'Bayar Rp20.000'));
      await tester.pumpAndSettle();

      expect(opened, isEmpty);
      expect(find.text('Halaman pembayaran belum terbuka'), findsOneWidget);
      expect(find.text('Login tidak valid. Masuk ulang lalu coba lagi.'), findsOneWidget);

      await tester.tap(find.widgetWithText(NgButton, 'Coba lagi'));
      await tester.pumpAndSettle();
      expect(opened.single.toString(), 'https://pay/ok');
      expect(find.text('Menunggu pembayaran'), findsOneWidget);
    });

    testWidgets('Tanpa backend (PAYMENT_API kosong): tetap simulasi seperti sebelumnya', (tester) async {
      await phone(tester);
      final s = newState();
      await tester.pumpWidget(host(s, PaymentPage(draft: draft(s))));
      expect(find.textContaining('Mode simulasi'), findsOneWidget);
      expect(find.text('Pilih metode pembayaran'), findsOneWidget);
    });
  });
}
