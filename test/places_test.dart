// Katalog tempat wisata dan pesanan tiket (pengganti pembelian itinerary).
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/core/format.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/data/places.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/trips/schedule_logic.dart';

AppState newState() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

Offer offer(String placeId, String offerId) => placeById(placeId)!.offers.firstWhere((o) => o.id == offerId);

void main() {
  group('Katalog', () {
    test('id tempat dan id tiket unik, id tiket diawali id tempatnya', () {
      final placeIds = placeCatalog.map((p) => p.id).toList();
      expect(placeIds.toSet().length, placeIds.length);
      final offerIds = [for (final p in placeCatalog) ...p.offers.map((o) => o.id)];
      expect(offerIds.toSet().length, offerIds.length);
      for (final p in placeCatalog) {
        for (final o in p.offers) {
          expect(o.id.startsWith('${p.id}-'), isTrue, reason: o.id);
          expect(o.price, greaterThan(0), reason: o.id);
        }
      }
    });

    test('souvenir, sewa, dan pemandu hanya keterangan, bukan barang yang dijual', () {
      final maimun = placeById('maimun')!;
      expect(maimun.offers.map((o) => o.name), ['Tiket masuk']);
      expect(maimun.extras, contains('Gantungan kunci Istana Maimun.'));
      // Tempat tanpa tiket tetap punya keterangan, tapi tidak bisa dipesan.
      final bika = placeById('bika')!;
      expect(bika.offers, isEmpty);
      expect(bika.extras, isNotEmpty);
      for (final p in placeCatalog) {
        for (final e in p.extras) {
          expect(e.contains('Rp'), isFalse, reason: 'harga contoh tidak ditampilkan: $e');
        }
      }
    });

    test('foto katalog ada di assets/photos', () {
      for (final p in placeCatalog.where((p) => p.photo != null)) {
        expect(File('assets/photos/${p.photo}.jpg').existsSync(), isTrue, reason: p.id);
      }
    });

    test('stop itinerary contoh dikenali dari namanya dan mendapat titik dari katalog', () {
      final s = newState();
      final holbung = s.itinerary('toba').plan[0].firstWhere((x) => x.name == 'Bukit Holbung');
      expect(holbung.placeId, 'holbung');
      expect(holbung.lat, placeById('holbung')!.lat);
      final kapal = s.itinerary('toba').plan[0].first;
      expect(placeForStop(kapal)?.id, 'ajibata');
      // Ajibata belum punya titik: stop tetap tanpa titik, tidak diisi tebakan.
      expect(kapal.hasPoint, isFalse);
    });

    test('toStop mengisi biaya dengan tiket termurah dan menyimpan placeId', () {
      final st = placeById('prambanan')!.toStop(start: '08.00', end: '10.00');
      expect(st.placeId, 'prambanan');
      expect(st.cost, 50000);
      expect(st.hasPoint, isTrue);
      expect(placeById('masjidraya')!.toStop(start: '08.00', end: '09.00').cost, 0);
    });
  });

  group('Pesanan', () {
    test('tiket berjumlah 0 dibuang, tanggal berlaku ikut tersimpan', () {
      final s = newState();
      final p = placeById('prambanan')!;
      final tx = s.startPayment(p, [OrderLine(p.offers[0], 2), OrderLine(p.offers[1], 0)], method: 'QRIS', visitDate: s.today);
      expect(tx.lines.length, 1);
      expect(tx.amount, 100000);
      expect(sameDay(tx.visitDate!, s.today), isTrue);
      expect(tx.status, TxStatus.pending);
      expect(s.transactions.first, same(tx));
    });

    test('tempat di trip mendatang atau berjalan dikenali beserta harinya', () {
      final s = newState();
      final (trip, day) = s.tripVisit('holbung')!;
      expect(trip.id, 'toba-kampus');
      expect(day, 0);
      expect(s.tripVisit('tomok')!.$2, 1);
      // Trip Jogja sudah selesai: tidak dipakai untuk tanggal kunjungan.
      expect(s.tripVisit('tamansari'), isNull);
    });

    test('paidAt hanya menghitung pesanan berhasil pada tanggal itu', () {
      final s = newState();
      expect(s.paidAt('holbung', on: s.today).length, 1);
      expect(s.paidAt('holbung', on: s.today.add(const Duration(days: 1))), isEmpty);
      expect(s.paidAt('tomok'), isEmpty); // masih pending
    });

    test('simpan ke Firestore lalu baca lagi: isi tiket dari salinan, bukan katalog', () async {
      final db = FakeFirebaseFirestore();
      final s = newState();
      final p = placeById('prambanan')!;
      final tx = s.startPayment(p, [OrderLine(offer('prambanan', 'prambanan-tiket'), 3), OrderLine(offer('prambanan', 'prambanan-ramayana'), 1)],
          method: 'E-Wallet', visitDate: DateTime(2026, 11, 5), trip: s.trips.first);
      final data = DataService('pembeli01', db: db);
      await data.savePayment(tx);
      tx.status = TxStatus.berhasil;
      await data.savePayment(tx);

      final docs = (await db.collection('purchases').get()).docs;
      expect(docs.length, 1);
      final m = docs.first.data();
      expect(m['buyerId'], 'pembeli01');
      expect(m.containsKey('creatorId'), isFalse);
      expect(m['status'], 'berhasil');
      expect(m['amount'], 300000);

      final back = orderFromMap(docs.first.id, m);
      expect(back.placeId, 'prambanan');
      expect(back.summary, '3 Tiket masuk candi, 1 Tiket sendratari Ramayana');
      expect(back.lines.last.offer.price, 150000);
      expect(sameDay(back.visitDate!, DateTime(2026, 11, 5)), isTrue);
      expect(back.tripId, s.trips.first.id);
    });
  });

  group('Peringatan wilayah per hari', () {
    Stop at(String id, String start, String end) => placeById(id)!.toStop(start: start, end: end);

    test('jarak antar stop lebih lama dari jedanya', () {
      final s = newState();
      final w = dayWarnings(s.itinerary('toba').plan[1]);
      expect(w.keys, [1]);
      expect(w[1]!.single, startsWith('Dari Desa Tomok sekitar 23 km'));
    });

    test('jam di luar jam buka katalog', () {
      final w = dayWarnings([at('holbung', '05.00', '06.30'), at('tamansari', '14.00', '16.00')]);
      // Holbung ke Taman Sari beda pulau: peringatan jarak ikut muncul untuk stop kedua.
      expect(w[0], ['Baru buka pukul 06.00.']);
      expect(w[1]!.first, 'Tutup pukul 15.00, jadwal sampai 16.00.');
    });

    test('stop yang jauh dari wilayah hari itu ditandai, yang lain tidak', () {
      final day = [at('maimun', '08.00', '09.00'), at('masjidraya', '09.15', '10.00'), at('tjongafie', '10.30', '11.30'), at('gundaling', '18.00', '19.00')];
      final w = dayWarnings(day);
      expect(w.containsKey(0), isFalse);
      expect(w.containsKey(1), isFalse);
      expect(w.containsKey(2), isFalse);
      expect(w[3]!.any((x) => x.contains('km dari tempat lain di hari ini')), isTrue);
    });

    test('stop tanpa titik tidak menghasilkan peringatan jarak', () {
      final kapal = placeById('ajibata')!.toStop(start: '08.00', end: '08.30');
      expect(dayWarnings([kapal, at('holbung', '08.35', '10.00')]), isEmpty);
    });

    test('katalog diurutkan dari yang terdekat dengan stop di hari itu', () {
      final day = [at('holbung', '08.00', '09.00'), at('parbaba', '10.00', '11.00')];
      final sorted = nearestFirst(placeCatalog, day);
      expect(sorted.take(4).every((p) => p.city == 'Samosir'), isTrue);
      expect(sorted.last.hasPoint, isFalse); // Ajibata tanpa titik paling bawah
    });
  });
}
