// Split budget: pembagian, saldo, saran transfer, pelunasan per peran, mantan anggota, dan pemindahan data lama.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/extras/split_budget_page.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/split_sync.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_store_test.dart' show TripsDb, firestoreError, settle, sharedTrip;

const own = 'pemilikUji001'; // sama dengan owner di trip_store_test
const mem = 'anggotaUji002'; // sama dengan member di trip_store_test
const third = 'ketigaUji003';

AppState as(String uid) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: 'Uji $uid', handle: '@$uid');

Member m(String uid, String name, MemberRole role) => Member(name: name, handle: '@$uid', role: role, tint: 0, uid: uid);

/// Trip milik [own]: anggota [mem] dengan peran [role], dan [third] sebagai viewer.
Trip trip({MemberRole role = MemberRole.viewer, List<Expense>? legacy}) => Trip(
  id: 't1',
  title: 'Toba',
  city: 'Toba',
  region: 'Sumatera Utara',
  start: DateTime(2026, 11, 5),
  cover: null,
  plan: [[]],
  ownerId: own,
  members: [m(own, 'Pemilik Uji', MemberRole.owner), m(mem, 'Anggota Uji', role), m(third, 'Ketiga Uji', MemberRole.viewer)],
  expenses: legacy,
);

SplitExpense ex(String id, int amount, Map<String, int> paid, Map<String, int> shares) =>
    SplitExpense(id: id, name: 'Makan', cat: ExpenseCat.makan, amount: amount, day: 0, time: '12.00', paid: paid, shares: shares);

Settlement st(String id, String from, String to, int amount, SettleStatus status) =>
    Settlement(id: id, from: from, to: to, amount: amount, at: 1, status: status, createdBy: from);

void main() {
  group('Layar split budget', layar);

  group('Pembagian', () {
    test('rata: sisa pembulatan rupiah ke pembayar', () {
      expect(splitEqual(100000, ['a', 'b', 'c'], {'b': 100000}), {'a': 33333, 'b': 33334, 'c': 33333});
    });

    test('rata: pembayar tidak ikut menanggung, sisa ke orang pertama', () {
      expect(splitEqual(10, ['a', 'b', 'c'], {'x': 10}), {'a': 4, 'b': 3, 'c': 3});
    });

    test('rata: beberapa pembayar, sisa ke pembayar terbesar yang ikut', () {
      expect(splitEqual(100, ['a', 'b', 'c'], {'a': 30, 'c': 70}), {'a': 33, 'b': 33, 'c': 34});
    });

    test('per orang: hanya yang dipilih, jumlah harus sama dengan total', () {
      final e = ex('x', 90000, {'a': 90000}, {'a': 50000, 'b': 40000});
      expect(validateExpense(e), isNull);
      e.shares['b'] = 30000;
      expect(validateExpense(e), contains('Jumlah bagian'));
    });

    test('pajak persen dibagi sebanding bagian', () {
      final s = addTax({'a': 50000, 'b': 30000, 'c': 20000}, {'a': 110000}, percent: 10);
      expect(s, {'a': 55000, 'b': 33000, 'c': 22000});
      expect(sumOf(s), 110000);
    });

    test('pajak nominal: pembulatan, sisa ke pembayar, total tetap pas', () {
      final s = addTax({'a': 10000, 'b': 10000, 'c': 10000}, {'b': 30010}, nominal: 10);
      expect(s, {'a': 10003, 'b': 10004, 'c': 10003});
      // Persen pecahan (15,5%), menu beda.
      final p = addTax({'a': 47000, 'b': 23500}, {'a': 1}, percent: 15.5);
      expect(sumOf(p), 70500 + (70500 * 15.5 / 100).round());
      expect(p['b'], 23500 + 23500 * 10928 ~/ 70500);
    });

    test('beberapa pembayar: jumlahnya harus sama dengan total', () {
      final e = ex('x', 300000, {'a': 200000, 'b': 50000}, {'a': 100000, 'b': 100000, 'c': 100000});
      expect(validateExpense(e), contains('dibayar'));
      e.paid['b'] = 100000;
      expect(validateExpense(e), isNull);
    });
  });

  group('Saldo dan saran transfer', () {
    test('saldo = dibayar - bagian, beberapa pembayar', () {
      final t = trip();
      t.split.expenses['x'] = ex('x', 300000, {own: 200000, mem: 100000}, {own: 100000, mem: 100000, third: 100000});
      final b = SplitBook.of(t);
      expect(b.total, 300000);
      expect(b.balance, {own: 100000, mem: 0, third: -100000});
      expect(b.suggestions, [const Transfer(third, own, 100000)]);
    });

    test('saran transfer seminimal mungkin, nominal terbesar dulu', () {
      expect(suggestTransfers({'a': 50, 'b': 30, 'c': -60, 'd': -20}), [
        const Transfer('c', 'a', 50),
        const Transfer('d', 'b', 20),
        const Transfer('c', 'b', 10),
      ]);
      expect(suggestTransfers({'a': 0, 'b': 0}), isEmpty);
    });

    test('pelunasan sebagian dikonfirmasi mengurangi saldo; menunggu dan ditolak tidak', () {
      final t = trip();
      t.split.expenses['x'] = ex('x', 300000, {own: 300000}, {own: 100000, mem: 100000, third: 100000});
      t.split.settlements['s1'] = st('s1', mem, own, 40000, SettleStatus.confirmed);
      t.split.settlements['s2'] = st('s2', third, own, 100000, SettleStatus.pending);
      t.split.settlements['s3'] = st('s3', third, own, 100000, SettleStatus.rejected);
      final b = SplitBook.of(t);
      expect(b.balance, {own: 160000, mem: -60000, third: -100000});
      expect(b.suggestions, containsAll([const Transfer(mem, own, 60000), const Transfer(third, own, 100000)]));
      expect(b.pending.map((s) => s.id), ['s2']);
    });

    test('total tampil di recap trip (spending)', () {
      final t = trip();
      t.split.expenses['x'] = ex('x', 75000, {own: 75000}, {own: 75000});
      expect(t.spending(), 75000);
    });
  });

  group('Pelunasan per peran', () {
    Trip setup(AppState app, MemberRole role) {
      final t = trip(role: role);
      app.trips.add(t);
      t.split.expenses['x'] = ex('x', 300000, {own: 300000}, {own: 100000, mem: 100000, third: 100000});
      return t;
    }

    test('viewer yang berutang: "Saya sudah transfer" jadi menunggu, tidak mengurangi saldo', () {
      final app = as(mem);
      final t = setup(app, MemberRole.viewer);
      expect(app.recordSettlement(t, mem, own, 100000), isNull, reason: 'viewer tidak mencatat langsung');
      final s = app.claimTransfer(t, own, 60000)!;
      expect(s.status, SettleStatus.pending);
      expect(s.from, mem);
      expect(SplitBook.of(t).balance[mem], -100000);
      expect(app.canDecide(t, s), isFalse, reason: 'yang berutang tidak mengonfirmasi sendiri');
    });

    test('penerima (punya akun, viewer pun) mengonfirmasi; viewer lain tidak bisa', () {
      final t = trip(role: MemberRole.viewer);
      t.split.expenses['x'] = ex('x', 300000, {mem: 300000}, {own: 100000, mem: 100000, third: 100000});
      final s = st('s1', third, mem, 100000, SettleStatus.pending);
      t.split.settlements['s1'] = s;

      final other = as(third)..trips.add(t);
      expect(other.canDecide(t, s), isFalse);
      expect(other.decideSettlement(t, s, true), isFalse);

      final receiver = as(mem)..trips.add(t);
      expect(receiver.canDecide(t, s), isTrue);
      expect(receiver.decideSettlement(t, s, true), isTrue);
      expect(s.status, SettleStatus.confirmed);
      expect(s.decidedBy, mem);
      expect(SplitBook.of(t).balance[third], 0);
      expect(receiver.decideSettlement(t, s, false), isFalse, reason: 'sudah diputuskan');
    });

    test('ditolak: tetap tercatat dengan status Ditolak, saldo tidak berubah', () {
      final app = as(own);
      final t = setup(app, MemberRole.viewer);
      final s = st('s1', mem, own, 100000, SettleStatus.pending);
      t.split.settlements['s1'] = s;
      expect(app.decideSettlement(t, s, false), isTrue);
      expect(s.status, SettleStatus.rejected);
      expect(SplitBook.of(t).balance[mem], -100000);
    });

    test('pemilik/editor mencatat: langsung dikonfirmasi', () {
      final app = as(mem);
      final t = setup(app, MemberRole.editor);
      final s = app.recordSettlement(t, third, own, 50000)!;
      expect(s.status, SettleStatus.confirmed);
      expect(SplitBook.of(t).balance[third], -50000);
    });

    test('penerima peserta tambahan: hanya pemilik/editor yang mengonfirmasi', () {
      final t = trip(role: MemberRole.editor);
      t.split.guests['g1'] = SplitGuest(id: 'g1', name: 'Pak Sopir');
      final s = st('s1', third, 'g1', 1000, SettleStatus.pending);
      t.split.settlements['s1'] = s;
      expect((as(third)..trips.add(t)).canDecide(t, s), isFalse);
      expect((as(mem)..trips.add(t)).canDecide(t, s), isTrue, reason: 'editor');
      expect((as(own)..trips.add(t)).canDecide(t, s), isTrue, reason: 'pemilik');
    });

    test('editor yang berutang ke anggota tidak mengonfirmasi sendiri: klaim menunggu, pemilik mengonfirmasi', () {
      final t = trip(role: MemberRole.editor);
      t.split.expenses['x'] = ex('x', 300000, {own: 300000}, {own: 100000, mem: 100000, third: 100000});
      final editor = as(mem)..trips.add(t);
      expect(editor.canRecordSettlement(t, mem, own), isFalse);
      expect(editor.recordSettlement(t, mem, own, 100000), isNull);
      expect(editor.canRecordSettlement(t, third, own), isTrue, reason: 'utang orang lain boleh');
      final s = editor.claimTransfer(t, own, 100000)!;
      expect(s.status, SettleStatus.pending);
      expect(editor.canDecide(t, s), isFalse);
      expect(editor.decideSettlement(t, s, true), isFalse);

      final owner = as(own)..trips.add(t);
      expect(owner.canDecide(t, s), isTrue, reason: 'penerima sekaligus pemilik');
      expect(owner.decideSettlement(t, s, true), isTrue);
      expect(SplitBook.of(t).balance[mem], 0);
    });

    test('editor yang berutang ke peserta tambahan boleh mencatat langsung dikonfirmasi', () {
      final t = trip(role: MemberRole.editor);
      t.split.guests['g1'] = SplitGuest(id: 'g1', name: 'Pak Sopir');
      t.split.expenses['x'] = ex('x', 20000, {'g1': 20000}, {mem: 10000, 'g1': 10000});
      final editor = as(mem)..trips.add(t);
      expect(editor.canRecordSettlement(t, mem, 'g1'), isTrue);
      expect(editor.recordSettlement(t, mem, 'g1', 10000)!.status, SettleStatus.confirmed);
      // Peserta tambahan tidak punya akun, jadi pengutang yang pemilik/editor boleh memutuskan klaimnya sendiri.
      final pending = st('p', mem, 'g1', 1, SettleStatus.pending);
      t.split.settlements['p'] = pending;
      expect(editor.canDecide(t, pending), isTrue);
    });

    test('viewer tidak bisa mengelola pengeluaran dan peserta tambahan', () {
      final app = as(mem);
      final t = setup(app, MemberRole.viewer);
      expect(app.saveExpense(t, ex('y', 1, {own: 1}, {own: 1})), isFalse);
      expect(app.saveGuest(t, 'Sopir'), isNull);
      expect(app.deleteExpense(t, t.split.expenses['x']!), isFalse);
    });

    test('peserta tambahan yang masih tercatat tidak bisa dihapus', () {
      final app = as(own);
      final t = setup(app, MemberRole.viewer);
      final g = app.saveGuest(t, 'Pak Sopir')!;
      app.saveExpense(t, ex('y', 20000, {own: 20000}, {own: 10000, g.id: 10000}));
      expect(app.deleteGuest(t, g), contains('masih tercatat'));
      expect(SplitBook.of(t).person(g.id).label, 'peserta tambahan');
    });
  });

  test('nama tampilan dari anggota/peserta yang ada; names hanya cadangan untuk yang sudah tidak ada', () {
    final t = trip();
    t.split.guests['g1'] = SplitGuest(id: 'g1', name: 'Pak Sopir Baru');
    t.split.expenses['x'] = ex('x', 30000, {own: 30000}, {own: 10000, mem: 10000, 'g1': 10000})
      ..names.addAll({own: 'Nama Palsu', mem: 'Nama Lama', 'g1': 'Pak Sopir'});
    t.split.settlements['s'] = st('s', mem, own, 1, SettleStatus.pending)..names.addAll({own: 'Penipu', mem: 'Penipu'});
    final b = SplitBook.of(t);
    expect(b.person(own).name, 'Pemilik Uji');
    expect(b.person(mem).name, 'Anggota Uji');
    expect(b.person('g1').name, 'Pak Sopir Baru');
  });

  test('mantan anggota tetap tercatat dengan namanya', () {
    final t = trip();
    t.members.removeWhere((x) => x.uid == third); // dikeluarkan
    t.split.expenses['x'] = ex('x', 30000, {third: 30000}, {own: 15000, third: 15000})..names.addAll({third: 'Ketiga Uji'});
    final b = SplitBook.of(t);
    final p = b.person(third);
    expect(p.kind, PersonKind.former);
    expect(p.name, 'Ketiga Uji');
    expect(p.label, 'mantan anggota');
    expect(b.active.map((x) => x.id), isNot(contains(third)), reason: 'tidak dipilih di pengeluaran baru');
    expect(b.balance[third], 15000);
  });

  group('Data lama', () {
    // Anggota lama tanpa akun (Rina), pembayar yang bukan anggota (Joko), tanda lunas lama.
    Trip old() {
      final t = trip(
        legacy: [
          Expense(id: 'e1', name: 'Kapal', cat: ExpenseCat.transportasi, amount: 90000, by: 'Pemilik', day: 0, time: '08.00'),
          Expense(id: 'e2', name: 'Makan', cat: ExpenseCat.makan, amount: 60000, by: 'Joko', day: 0, time: '12.00'),
        ],
      );
      t.members.add(Member(name: 'Rina Lama', handle: '@rina', role: MemberRole.viewer, tint: 2));
      final old = legacySuggestions(t);
      t.settled.add('${old.first.$1}>${old.first.$2}');
      return t;
    }

    test('pembayar dicocokkan lewat nama, yang tidak cocok jadi peserta tambahan, lunas lama jadi pelunasan', () {
      final t = old();
      final old0 = legacySuggestions(t).first;
      final l = legacySplit(t, by: own, at: 5);
      expect(l.expenses.map((e) => e.id), ['e1', 'e2']);
      expect(l.expenses[0].paid, {own: 90000});
      final joko = legacyGuestId('Joko'), rina = legacyGuestId('Rina Lama');
      expect(l.expenses[1].paid, {joko: 60000});
      expect(l.expenses[0].shares.keys, [own, mem, third, rina], reason: 'dibagi rata ke semua anggota seperti dulu');
      expect(sumOf(l.expenses[0].shares), 90000);
      expect(l.guests.map((g) => g.name), containsAll(['Joko', 'Rina Lama']));
      final s = l.settlements.single;
      expect(s.status, SettleStatus.confirmed);
      expect(s.amount, old0.$3, reason: 'sebesar saran transfer lama saat itu');
      expect(legacySplit(t, by: own, at: 5).settlements.single.id, s.id, reason: 'id sama di semua HP');
    });

    test('sebelum dipindah tetap tampil (mis. viewer), sesudah ditandai tidak dobel', () {
      final t = old();
      expect(SplitBook.of(t).expenses, hasLength(2));
      expect(SplitBook.of(t).expenses.every((e) => e.legacy), isTrue);
      t.split.mark = LegacyMark(ids: {'e1', 'e2'}, settled: true);
      expect(SplitBook.of(t).expenses, isEmpty, reason: 'sudah dipindah; yang dihapus sesudahnya tidak muncul lagi');
    });

    test('pemilik memindahkan sekali lewat TripStore; version trip dan field lama tetap', () async {
      SharedPreferences.setMockInitialValues({});
      final db = FakeFirebaseFirestore();
      final doc = {
        ...sharedTrip('Toba', memberRole: 'editor'),
        'expenses': [
          {'id': 'e1', 'name': 'Kapal', 'cat': 'transportasi', 'amount': 90000, 'by': 'Pemilik', 'day': 0, 'time': '08.00', 'receipt': null},
          {'id': 'e2', 'name': 'Makan', 'cat': 'makan', 'amount': 60000, 'by': 'Joko', 'day': 0, 'time': '12.00', 'receipt': null},
        ],
        'settled': ['Anggota>Pemilik'],
      };
      await db.doc('trips/t1').set(doc);
      final app = as(own);
      await TripStore.start(app, own, db: db);
      await settle();

      final exp = await db.collection('trips/t1/expenses').get();
      expect(exp.docs.map((d) => d.id), unorderedEquals(['e1', 'e2']));
      expect((await db.collection('trips/t1/guests').get()).docs.single.data()['name'], 'Joko');
      final lunas = (await db.collection('trips/t1/settlements').get()).docs.single.data();
      expect(lunas['status'], 'confirmed');
      expect(lunas['amount'], 15000); // 150000/2 = 75000 bagian; Anggota bayar 0, Pemilik bayar 90000 -> 15000
      expect((await db.doc('trips/t1/splitMeta/legacy').get()).data()!['ids'], ['e1', 'e2']);
      final after = (await db.doc('trips/t1').get()).data()!;
      expect(after['version'], 3, reason: 'tidak menaikkan version trip');
      expect(after['expenses'], doc['expenses'], reason: 'HP berkode lama masih membaca field lama');
      expect(after['settled'], doc['settled']);
      expect(app.trips.single.split.expenses.values.every((e) => !e.legacy), isTrue);

      // Pengeluaran hasil pindahan dihapus, lalu editor membuka trip: tidak dipindah ulang.
      final t = app.trips.single;
      app.deleteExpense(t, t.split.expenses['e2']!);
      await settle();
      TripStore.stop();
      final editor = as(mem);
      await TripStore.start(editor, mem, db: db);
      await settle();
      expect((await db.collection('trips/t1/expenses').get()).docs.map((d) => d.id), ['e1']);
      expect((await db.collection('trips/t1/settlements').get()).docs, hasLength(1));
    });

    test('dua HP memindahkan bersamaan: hasilnya sama dengan sekali', () async {
      final db = FakeFirebaseFirestore();
      final a = as(own), b = as(mem);
      final ta = old(), tb = old();
      a.trips.add(ta);
      b.trips.add(tb..members[1].role = MemberRole.editor);
      SplitSync sync(AppState app, String uid) => SplitSync(db, uid, app, isCurrent: () => true, firstWrite: (_) => null, notice: (_) {});
      await Future.wait([sync(a, own).migrate(ta), sync(b, mem).migrate(tb)]);

      expect((await db.collection('trips/t1/expenses').get()).docs, hasLength(2));
      expect((await db.collection('trips/t1/settlements').get()).docs, hasLength(1));
      expect((await db.collection('trips/t1/guests').get()).docs, hasLength(2));
      expect(SplitBook.of(ta).total, SplitBook.of(tb).total);
    });

    test('tanda lunas lama untuk utang si pemindah sendiri ke anggota jadi menunggu konfirmasi', () async {
      // Lunas lama 'Anggota>Pemilik': dipindah editor Anggota = utangnya sendiri.
      final dbEditor = FakeFirebaseFirestore();
      final editor = as(mem);
      final te = old();
      te.members[1].role = MemberRole.editor;
      editor.trips.add(te);
      expect(te.settled.single, 'Anggota>Pemilik');
      await SplitSync(dbEditor, mem, editor, isCurrent: () => true, firstWrite: (_) => null, notice: (_) {}).migrate(te);
      final s1 = (await dbEditor.collection('trips/t1/settlements').get()).docs.single.data();
      expect(s1['status'], 'pending');
      expect(s1.containsKey('decidedBy'), isFalse);
      expect(SplitBook.of(te).pending, hasLength(1));

      // Dipindah pemilik (penerimanya): langsung dikonfirmasi.
      final dbOwner = FakeFirebaseFirestore();
      final owner = as(own);
      final to = old();
      owner.trips.add(to);
      await SplitSync(dbOwner, own, owner, isCurrent: () => true, firstWrite: (_) => null, notice: (_) {}).migrate(to);
      expect((await dbOwner.collection('trips/t1/settlements').get()).docs.single.data()['status'], 'confirmed');
    });

    test('viewer tidak memindahkan', () async {
      final db = FakeFirebaseFirestore();
      final app = as(mem);
      final t = old();
      app.trips.add(t);
      await SplitSync(db, mem, app, isCurrent: () => true, firstWrite: (_) => null, notice: (_) {}).migrate(t);
      expect((await db.collection('trips/t1/expenses').get()).docs, isEmpty);
      expect(SplitBook.of(t).expenses, hasLength(2), reason: 'tetap terlihat');
    });
  });

  group('Penyimpanan', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    tearDown(TripStore.stop);

    test('satu dokumen per catatan, tidak menaikkan version trip; terlihat di salinan offline', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set({...sharedTrip('Toba', memberRole: 'viewer'), 'offline': true});
      final app = as(own);
      await TripStore.start(app, own, db: db);
      await settle();
      final t = app.trips.single;

      expect(app.saveExpense(t, ex('x1', 50000, {own: 50000}, {own: 25000, mem: 25000})), isTrue);
      app.recordSettlement(t, mem, own, 25000);
      await settle();
      expect((await db.doc('trips/t1/expenses/x1').get()).data()!['shares'], {own: 25000, mem: 25000});
      expect((await db.collection('trips/t1/settlements').get()).docs.single.data()['status'], 'confirmed');
      expect((await db.doc('trips/t1').get()).data()!['version'], 3);
      expect(t.version, 3);

      // Viewer membuka trip sekali saat online (salinan offline miliknya ikut berisi split budget),
      // lalu tanpa koneksi: query trip dan subkoleksi gagal, split budget dari salinan offline.
      TripStore.stop();
      await TripStore.start(as(mem), mem, db: db);
      await settle();
      TripStore.stop();
      final offline = _OfflineDb();
      final viewer = as(mem);
      await TripStore.start(viewer, mem, db: offline);
      await settle();
      final b = SplitBook.of(viewer.trips.single);
      expect(b.total, 50000);
      expect(b.balance, {own: 0, mem: 0});
    });

    test('viewer: "Saya sudah transfer" ditulis sebagai catatan menunggu', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Toba'));
      await db.doc('trips/t1/expenses/x1').set(ex('x1', 50000, {own: 50000}, {own: 25000, mem: 25000}).toMap());
      final app = as(mem);
      await TripStore.start(app, mem, db: db);
      await settle();
      final t = app.trips.single;
      expect(SplitBook.of(t).suggestions, [const Transfer(mem, own, 25000)]);

      app.claimTransfer(t, own, 25000);
      await settle();
      final s = (await db.collection('trips/t1/settlements').get()).docs.single.data();
      expect(s['status'], 'pending');
      expect(s['from'], mem);
      expect(s['createdBy'], mem);
    });

    test('dokumen rusak diabaikan, tidak crash', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('trips/t1').set(sharedTrip('Toba'));
      await db.doc('trips/t1/expenses/bad').set({'name': 'x', 'amount': 'banyak'});
      await db.doc('trips/t1/settlements/bad').set({'amount': 1});
      final app = as(mem);
      await TripStore.start(app, mem, db: db);
      expect(SplitBook.of(app.trips.single).expenses, isEmpty);
    });
  });
}

void layar() {
  Future<void> pump(WidgetTester tester, AppState app, Trip t) async {
    tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppScope(state: app, child: MaterialApp(theme: buildTheme(), home: SplitBudgetPage(trip: t))));
    await tester.pump();
  }

  Trip withDebt(MemberRole role) {
    final t = trip(role: role);
    t.split.expenses['x'] = ex('x', 300000, {own: 300000}, {own: 100000, mem: 100000, third: 100000});
    return t;
  }

  testWidgets('viewer yang berutang: hanya "Saya sudah transfer" untuk utangnya, lalu menunggu konfirmasi', (tester) async {
    final app = as(mem);
    final t = withDebt(MemberRole.viewer);
    app.trips.add(t);
    await pump(tester, app, t);
    expect(find.text('Saya sudah transfer'), findsOneWidget);
    expect(find.text('Catat lunas'), findsNothing);
    expect(find.text('Tambah'), findsNothing, reason: 'viewer tidak mengelola peserta tambahan');

    await tester.tap(find.text('Saya sudah transfer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '40.000');
    await tester.pump();
    await tester.tap(find.text('Kirim untuk dikonfirmasi'));
    await tester.pumpAndSettle();
    expect(t.split.settlements.values.single.amount, 40000);
    expect(find.text('Menunggu konfirmasi'), findsWidgets);
    expect(find.text('Konfirmasi'), findsNothing, reason: 'yang berutang tidak mengonfirmasi sendiri');
  });

  testWidgets('editor yang berutang ke anggota: "Saya sudah transfer", bukan "Catat lunas" untuk utangnya', (tester) async {
    final app = as(mem);
    final t = withDebt(MemberRole.editor);
    app.trips.add(t);
    await pump(tester, app, t);
    expect(find.text('Saya sudah transfer'), findsOneWidget);
    expect(find.text('Catat lunas'), findsOneWidget, reason: 'hanya untuk utang Ketiga');
  });

  testWidgets('pemilik: "Catat lunas" untuk setiap saran, Konfirmasi untuk yang menunggu', (tester) async {
    final app = as(own);
    final t = withDebt(MemberRole.viewer);
    t.split.settlements['s1'] = st('s1', mem, own, 100000, SettleStatus.pending);
    app.trips.add(t);
    await pump(tester, app, t);
    expect(find.text('Catat lunas'), findsNWidgets(2));
    await tester.tap(find.text('Konfirmasi'));
    await tester.pump();
    expect(t.split.settlements['s1']!.status, SettleStatus.confirmed);
    expect(find.text('Catat lunas'), findsOneWidget, reason: 'utang Anggota sudah lunas');
  });
}

/// Tanpa koneksi dan cache kosong: query trips/ dan baca subkoleksi split gagal.
class _OfflineDb extends TripsDb {
  _OfflineDb() : super(list: (_) => Future.error(firestoreError('unavailable')));

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    if (RegExp(r'^trips/[^/]+/(expenses|settlements|guests|splitMeta)$').hasMatch(path)) throw firestoreError('unavailable');
    return super.collection(path);
  }
}
