// Itinerary berbayar: dokumen publik hanya memuat Hari 1, jadwal lengkap di itineraries/{id}/paid/full,
// akses pembeli di users/{uid}/unlocked/{id} (ditulis backend setelah Midtrans mengonfirmasi).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/create/publish_page.dart';
import 'package:ngikutaja/features/service/data_service.dart';

AppState account(String uid, String name) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: name, handle: '@$name');

Stop stop(String name, int cost) => Stop(start: '08.00', end: '09.00', name: name, cat: Category.budaya, cost: cost);

Itinerary paid(Creator by, {int price = 25000}) => Itinerary(
  id: 'medan3',
  title: 'Medan 3 Hari',
  city: 'Medan',
  region: 'Sumatera Utara',
  days: 3,
  cover: null,
  creator: by,
  price: price,
  plan: [
    [stop('Istana Maimun', 10000), stop('Masjid Raya', 0)],
    [stop('Tjong A Fie', 35000)],
    [stop('Danau Siombak', 5000), stop('Kesawan', 0), stop('Merdeka Walk', 20000)],
  ],
);

void main() {
  group('isi dokumen', () {
    final me = Creator(id: 'ani', name: 'Ani', handle: '@ani', tint: 0, bio: '', followers: 0, following: 0);

    test('berbayar: dokumen publik hanya Hari 1, jumlah yang terkunci per hari, estimasi dari jadwal lengkap', () {
      final it = paid(me);
      final doc = itineraryDoc(it, creatorId: 'ani', creator: me);
      expect(doc['price'], 25000);
      final plan = doc['plan'] as List;
      expect(((plan[0] as Map)['stops'] as List).length, 2);
      expect(((plan[1] as Map)['stops'] as List), isEmpty);
      expect(((plan[2] as Map)['stops'] as List), isEmpty);
      expect(doc['lockedStops'], [0, 1, 3]);
      expect(doc['estimate'], 70000);
      expect(doc['places'], 6);
      final full = paidPlanDoc(it)['plan'] as List;
      expect([for (final d in full) ((d as Map)['stops'] as List).length], [2, 1, 3]);
    });

    test('gratis: jadwal lengkap di dokumen publik, tanpa field cuplikan', () {
      final doc = itineraryDoc(paid(me, price: 0), creatorId: 'ani', creator: me);
      expect(doc['price'], 0);
      expect(doc.containsKey('lockedStops'), isFalse);
      expect(((doc['plan'] as List)[2] as Map)['stops'] as List, hasLength(3));
    });

    test('dokumen dari fitur berbayar versi lama (price tanpa lockedStops) tetap dianggap gratis', () {
      expect(paidPrice({'price': 10000}), 0);
      expect(paidPrice({'price': 10000, 'lockedStops': [0, 2]}), 10000);
      expect(paidPrice({'lockedStops': [0]}), 0);
    });

    test('pesanan itinerary: kind dan itineraryId, tanpa placeId; dibaca lagi utuh', () {
      final tx = Transaction(
        id: 'TRX-1',
        placeId: '',
        itineraryId: 'medan3',
        placeName: 'Medan 3 Hari',
        city: 'Sumatera Utara',
        lines: [const OrderLine(Offer('itinerary-medan3', 'Akses itinerary 3 hari', 25000, 'akses'), 1)],
        date: DateTime(2026, 11, 4),
        method: 'Midtrans',
        status: TxStatus.pending,
        gateway: 'midtrans',
      );
      final m = orderToMap(tx, 'budi');
      expect(m['kind'], 'itinerary');
      expect(m['itineraryId'], 'medan3');
      expect(m.containsKey('placeId'), isFalse);
      expect(m['amount'], 25000);
      final back = orderFromMap('budi_1', m);
      expect(back.isItinerary, isTrue);
      expect(back.itineraryId, 'medan3');
      expect(back.placeId, '');
    });
  });

  group('akses', () {
    test('canOpen: gratis, milik sendiri, atau sudah dibeli', () {
      final s = account('budiBuyer', 'budi');
      final other = Creator(id: 'ani', name: 'Ani', handle: '@ani', tint: 0, bio: '', followers: 0, following: 0);
      expect(s.canOpen(paid(other, price: 0)), isTrue);
      expect(s.canOpen(paid(other)), isFalse);
      expect(s.canOpen(paid(s.me)), isTrue);
      s.unlocked.add('medan3');
      expect(s.canOpen(paid(other)), isTrue);
    });

    test('pembayaran berhasil (status dari server) menandai itinerary terbeli', () {
      final s = account('budiBuyer', 'budi');
      final other = Creator(id: 'ani', name: 'Ani', handle: '@ani', tint: 0, bio: '', followers: 0, following: 0);
      final tx = s.startItineraryPayment(paid(other));
      expect(tx.amount, 25000);
      expect(tx.viaMidtrans, isTrue);
      expect(s.unlocked, isEmpty);
      s.applyPaymentUpdate(tx, TxStatus.berhasil, method: 'QRIS');
      expect(s.unlocked, contains('medan3'));
    });

    test('adopt ditolak kalau belum dibeli', () async {
      final s = account('budiBuyer', 'budi');
      final other = Creator(id: 'ani', name: 'Ani', handle: '@ani', tint: 0, bio: '', followers: 0, following: 0);
      expect(
        () => s.adopt(paid(other), DateTime(2026, 11, 10), remindDayBefore: false, remindEach: false, offset: 0, offline: false),
        throwsStateError,
      );
    });
  });

  test('syarat publish berbayar: minimal 2 hari dan harga Rp5.000 sampai Rp1.000.000', () {
    final s = account('aniCreator', 'ani');
    final it = paid(s.me, price: 1000);
    bool check(String prefix) => publishChecks(it, app: s).firstWhere((c) => c.$1.startsWith(prefix)).$2;
    expect(check('Harga'), isFalse);
    it.price = 25000;
    expect(check('Harga'), isTrue);
    expect(check('Berbayar: minimal 2 hari'), isTrue);
    it.plan = [it.plan.first];
    expect(check('Berbayar: minimal 2 hari'), isFalse);
    it.price = 0;
    expect(publishChecks(it, app: s).any((c) => c.$1.startsWith('Harga')), isFalse);
  });

  test('Firestore: pembeli memuat jadwal lengkap, akun lain hanya Hari 1', () async {
    final db = FakeFirebaseFirestore();
    final creator = account('aniCreator', 'ani');
    final it = paid(creator.me);
    await DataService('aniCreator', db: db).publish(it);
    expect((await db.doc('itineraries/medan3/paid/full').get()).exists, isTrue);

    final stranger = account('malloryOther', 'mallory');
    await DataService('malloryOther', db: db).load(stranger);
    final seen = stranger.itineraries.firstWhere((x) => x.id == 'medan3');
    expect(seen.locked, isTrue);
    expect(seen.plan[1], isEmpty);
    expect(seen.lockedOn(2), 3);
    expect(seen.places, 6);
    expect(seen.estimate, 70000);

    await db.doc('users/budiBuyer/unlocked/medan3').set({'orderId': 'budi_1'});
    final buyer = account('budiBuyer', 'budi');
    await DataService('budiBuyer', db: db).load(buyer);
    final full = buyer.itineraries.firstWhere((x) => x.id == 'medan3');
    expect(buyer.unlocked, contains('medan3'));
    expect(full.locked, isFalse);
    expect([for (final d in full.plan) d.length], [2, 1, 3]);
  });

  test('Firestore: setelah pembayaran berhasil jadwal lengkap langsung dimuat, juga untuk id draft- yang sudah terbit', () async {
    final db = FakeFirebaseFirestore();
    final creator = account('aniCreator', 'ani');
    final it = paid(creator.me);
    final published = Itinerary(
      id: 'draft-1797421497372768',
      title: it.title,
      city: it.city,
      region: it.region,
      days: it.days,
      cover: null,
      creator: creator.me,
      price: it.price,
      plan: it.plan,
    );
    await DataService('aniCreator', db: db).publish(published);

    final buyer = account('budiBuyer', 'budi');
    final svc = DataService('budiBuyer', db: db)..connect(buyer);
    await svc.load(buyer);
    final seen = buyer.itineraries.firstWhere((x) => x.id == published.id);
    expect(seen.locked, isTrue);

    // Backend menulis akses, lalu status pesanan berubah jadi berhasil.
    await db.doc('users/budiBuyer/unlocked/${published.id}').set({'orderId': 'budi_1'});
    final tx = buyer.startItineraryPayment(seen);
    buyer.applyPaymentUpdate(tx, TxStatus.berhasil, method: 'Kartu');
    for (var i = 0; i < 20 && seen.locked; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(seen.locked, isFalse);
    expect([for (final d in seen.plan) d.length], [2, 1, 3]);
  });

  test('Firestore: creator menjadikannya gratis, jadwal lengkap pindah ke dokumen publik', () async {
    final db = FakeFirebaseFirestore();
    final creator = account('aniCreator', 'ani');
    final it = paid(creator.me);
    final svc = DataService('aniCreator', db: db);
    await svc.publish(it);
    final copy = it.copyForEdit()..price = 0;
    await svc.updateItinerary(copy, creator.me, wasPaid: true);
    final doc = (await db.doc('itineraries/medan3').get()).data()!;
    expect(doc['price'], 0);
    expect(doc.containsKey('lockedStops'), isFalse);
    expect(((doc['plan'] as List)[2] as Map)['stops'] as List, hasLength(3));
    expect((await db.doc('itineraries/medan3/paid/full').get()).exists, isFalse);
  });
}
