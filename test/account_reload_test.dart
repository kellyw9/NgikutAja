// Data akun termuat lagi setelah logout lalu login (aplikasi dibuka ulang): riwayat pesanan dan trip.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/data/places.dart';
import 'package:ngikutaja/features/service/data_service.dart';

const uid = 'ujiPesanan01';

AppState account() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: 'Uji Pesanan', handle: '@ujipesanan');

void main() {
  test('pesanan tiket (simulasi) termuat lagi setelah login ulang', () async {
    final db = FakeFirebaseFirestore();
    final first = account();
    DataService(uid, db: db).connect(first);
    final p = placeById('maimun')!;
    final tx = first.startPayment(p, [OrderLine(p.offers.first, 2)], method: 'QRIS', visitDate: first.today);
    first.completePayment(tx);
    await Future<void>.delayed(Duration.zero);
    final saved = await db.collection('purchases').get();
    expect(saved.docs.length, 1);
    expect(saved.docs.single.data()['status'], 'berhasil');

    // Login ulang: AppState baru (aplikasi dibuka lagi), data dimuat dari Firestore.
    final again = account();
    await DataService(uid, db: db).load(again);
    expect(again.transactions.map((t) => t.placeId), ['maimun']);
    expect(again.transactions.single.status, TxStatus.berhasil);
  });
}
