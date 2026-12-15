// Split budget: (1) orang yang sudah bukan anggota (keluar, atau akunnya dihapus) tetap tampil dengan namanya dan
// labelnya, saldonya tetap dihitung, dan pelunasan dengannya dicatat/dikonfirmasi pemilik/editor seperti peserta
// tambahan, termasuk utang si pemilik/editor sendiri kepadanya. (2) "Hubungkan ke anggota": catatan peserta
// tambahan pindah ke uid anggota dalam satu batch.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/extras/split_budget_page.dart';
import 'package:ngikutaja/features/service/trip_store.dart';
import 'package:ngikutaja/widgets/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'split_test.dart' show as, ex, mem, own, st, third, trip;
import 'trip_store_test.dart' show settle, sharedTrip;

const gone = 'terhapusUji004';

Future<void> pump(WidgetTester tester, AppState app, Trip t) async {
  tester.view.physicalSize = const Size(390 * 3, 1800 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: app, child: MaterialApp(theme: buildTheme(), home: SplitBudgetPage(trip: t))));
  await tester.pump();
}

void main() {
  tearDown(Profiles.instance.clear);

  group('Bukan anggota lagi: mantan anggota dan akun dihapus', () {
    /// [third] keluar dari trip (akunnya masih ada), [gone] akunnya dihapus. Keduanya masih di catatan.
    Trip setup() {
      final t = trip(role: MemberRole.editor);
      t.members.removeWhere((x) => x.uid == third);
      Profiles.instance.put(gone, const ProfileInfo(deleted: true));
      t.split.expenses['x'] = ex('x', 400000, {third: 200000, gone: 200000}, {own: 100000, mem: 100000, third: 100000, gone: 100000})
        ..names.addAll({third: 'Ketiga Uji', gone: 'Dodi Terhapus'});
      return t;
    }

    test('tampil dengan nama dan label yang berbeda; saldo tetap dihitung', () {
      final b = SplitBook.of(setup());
      expect(b.person(third).kind, PersonKind.former);
      expect(b.person(third).label, 'mantan anggota');
      expect(b.person(gone).kind, PersonKind.deleted);
      expect(b.person(gone).name, 'Dodi Terhapus');
      expect(b.person(gone).label, 'akun dihapus');
      expect(b.person(gone).canConfirm, isFalse);
      expect(b.balance[gone], 100000);
      expect(b.balance[third], 100000);
      expect(b.active.map((p) => p.id), unorderedEquals([own, mem]));
    });

    test('editor mencatat utangnya sendiri ke mantan anggota / akun dihapus: langsung dikonfirmasi', () {
      final t = setup();
      final editor = as(mem)..trips.add(t);
      expect(editor.canRecordSettlement(t, mem, gone), isTrue);
      expect(editor.canRecordSettlement(t, mem, third), isTrue);
      expect(editor.recordSettlement(t, mem, gone, 100000)!.status, SettleStatus.confirmed);
      expect(SplitBook.of(t).balance[mem], 0);
      expect(SplitBook.of(t).balance[gone], 0);
      // Klaim yang menunggu konfirmasi ke orang yang sudah bukan anggota: pemilik/editor (termasuk dirinya) memutuskan.
      final p = st('p', mem, third, 1000, SettleStatus.pending);
      t.split.settlements['p'] = p;
      expect(editor.canDecide(t, p), isTrue);
    });

    test('anggota yang masih ada tetap tidak boleh dikonfirmasi oleh si pengutang', () {
      final t = setup();
      final editor = as(mem)..trips.add(t);
      expect(editor.canRecordSettlement(t, mem, own), isFalse);
      final p = st('p', mem, own, 1000, SettleStatus.pending);
      t.split.settlements['p'] = p;
      expect(editor.canDecide(t, p), isFalse);
      // Viewer tidak mencatat langsung, juga ke yang sudah bukan anggota.
      final v = trip(role: MemberRole.viewer)..split.expenses.addAll(t.split.expenses);
      v.members.removeWhere((x) => x.uid == third);
      final viewer = as(mem)..trips.add(v);
      expect(viewer.canRecordSettlement(v, mem, gone), isFalse);
    });

    testWidgets('Layar: label "akun dihapus" dan "mantan anggota"; editor "Catat lunas" untuk utangnya ke akun dihapus', (tester) async {
      final t = setup();
      // Saldo: mem berutang 100rb, own 100rb; third dan gone menerima 100rb.
      final app = as(mem)..trips.add(t);
      await pump(tester, app, t);
      expect(find.text('akun dihapus'), findsOneWidget);
      expect(find.text('mantan anggota'), findsOneWidget);
      expect(find.text('Dodi'), findsOneWidget);
      expect(find.text('Saya sudah transfer'), findsNothing, reason: 'utang editor ke yang bukan anggota dicatat langsung');
      expect(find.text('Catat lunas'), findsNWidgets(2));
    });
  });

  group('Hubungkan ke anggota', () {
    /// Peserta tambahan g1 ternyata [mem]. Satu pengeluaran memuat keduanya.
    Trip setup(MemberRole role) {
      final t = trip(role: role);
      t.split.guests['g1'] = SplitGuest(id: 'g1', name: 'Budi Tamu');
      t.split.expenses['a'] = ex('a', 90000, {'g1': 90000}, {'g1': 30000, own: 30000, third: 30000})
        ..names.addAll({'g1': 'Budi Tamu', own: 'Pemilik Uji', third: 'Ketiga Uji'});
      t.split.expenses['b'] = ex('b', 60000, {mem: 30000, 'g1': 30000}, {'g1': 20000, mem: 20000, own: 20000})
        ..mode = SplitMode.equal
        ..names.addAll({'g1': 'Budi Tamu', mem: 'Anggota Uji', own: 'Pemilik Uji'});
      t.split.expenses['c'] = ex('c', 30000, {own: 30000}, {own: 15000, third: 15000});
      // third berutang ke peserta tambahan (menunggu); peserta tambahan pernah membayar ke pemilik (dikonfirmasi);
      // peserta tambahan dan mem saling lunas (jadi orang yang sama: dihapus).
      t.split.settlements['p1'] = st('p1', third, 'g1', 10000, SettleStatus.pending)..names.addAll({third: 'Ketiga Uji', 'g1': 'Budi Tamu'});
      t.split.settlements['p2'] = st('p2', 'g1', own, 5000, SettleStatus.confirmed)..names.addAll({'g1': 'Budi Tamu', own: 'Pemilik Uji'});
      t.split.settlements['p3'] = st('p3', 'g1', mem, 7000, SettleStatus.confirmed);
      return t;
    }

    test('saldo gabungan benar; pengeluaran yang memuat keduanya digabung; peserta tambahan dihapus', () {
      final t = setup(MemberRole.viewer);
      final before = SplitBook.of(t);
      final combined = before.balance['g1']! + before.balance[mem]!;
      final others = {for (final id in [own, third]) id: before.balance[id]};
      final owner = as(own)..trips.add(t);

      expect(owner.linkGuestToMember(t, t.split.guests['g1']!, mem), isNull);
      final after = SplitBook.of(t);
      expect(after.people.containsKey('g1'), isFalse);
      expect(t.split.guests, isEmpty);
      expect(after.balance[mem], combined);
      expect({for (final id in [own, third]) id: after.balance[id]}, others);
      expect(after.total, before.total);

      final b = t.split.expenses['b']!;
      expect(b.paid, {mem: 60000});
      expect(b.shares, {mem: 40000, own: 20000});
      expect(b.mode, SplitMode.custom, reason: 'tidak rata lagi');
      expect(b.names.containsKey('g1'), isFalse);
      expect(b.names[mem], 'Anggota Uji');
      expect(validateExpense(b), isNull);
      expect(t.split.expenses['a']!.paid, {mem: 90000});
      expect(t.split.expenses['c']!.shares, {own: 15000, third: 15000}, reason: 'tidak memuat peserta itu');

      expect(t.split.settlements.containsKey('p3'), isFalse, reason: 'dari dan ke orang yang sama');
      final p1 = t.split.settlements['p1']!;
      expect((p1.from, p1.to, p1.status), (third, mem, SettleStatus.pending));
      expect(p1.names, {third: 'Ketiga Uji', mem: 'Anggota Uji'});
      final p2 = t.split.settlements['p2']!;
      expect((p2.from, p2.to, p2.status), (mem, own, SettleStatus.confirmed), reason: 'bukan utang si penghubung');
    });

    test('anggota itu mengonfirmasi pelunasan yang dulu atas nama peserta tambahan, dan bisa "Saya sudah transfer"', () {
      final t = setup(MemberRole.viewer);
      (as(own)..trips.add(t)).linkGuestToMember(t, t.split.guests['g1']!, mem);
      final m = as(mem)..trips.add(t);
      final p1 = t.split.settlements['p1']!;
      expect(m.canDecide(t, p1), isTrue, reason: 'sekarang penerimanya');
      expect(m.decideSettlement(t, p1, true), isTrue);
      // Utang anggota itu sendiri (dari bagian lamanya sebagai peserta tambahan dan sebagai anggota).
      t.split.expenses['d'] = ex('d', 400000, {own: 400000}, {own: 100000, mem: 300000});
      final debt = SplitBook.of(t).suggestions.where((x) => x.from == mem).toList();
      expect(debt, isNotEmpty);
      final claim = m.claimTransfer(t, debt.first.to, debt.first.amount)!;
      expect(claim.status, SettleStatus.pending);
    });

    test('pelunasan yang jadi utang si penghubung ke anggota kembali menunggu konfirmasi', () {
      final t = setup(MemberRole.editor);
      final editor = as(mem)..trips.add(t);
      expect(editor.linkGuestToMember(t, t.split.guests['g1']!, mem), isNull);
      final p2 = t.split.settlements['p2']!;
      expect((p2.from, p2.to), (mem, own));
      expect(p2.status, SettleStatus.pending);
      expect(p2.decidedBy, isNull);
      expect(editor.canDecide(t, p2), isFalse, reason: 'si pengutang tidak mengonfirmasi utangnya ke anggota');
      expect((as(own)..trips.add(t)).canDecide(t, p2), isTrue);
    });

    test('ditolak: viewer, anggota tanpa akun / bukan anggota, data lama belum dipindah', () {
      final t = setup(MemberRole.viewer);
      final g = t.split.guests['g1']!;
      expect((as(mem)..trips.add(t)).linkGuestToMember(t, g, own), isNotNull);
      final owner = as(own)..trips.add(t);
      expect(owner.linkGuestToMember(t, g, 'orangLuar'), isNotNull);
      t.members.add(Member(name: 'Tanpa Akun', handle: '', role: MemberRole.viewer, tint: 0));
      expect(owner.linkableMembers(t).map((m) => m.uid), [own, mem, third]);
      final legacy = trip(legacy: [Expense(id: 'old', name: 'Lama', amount: 1000, by: 'Pemilik', cat: ExpenseCat.makan, day: 0, time: '10.00')]);
      legacy.split.guests['g1'] = SplitGuest(id: 'g1', name: 'Budi Tamu');
      expect((as(own)..trips.add(legacy)).linkGuestToMember(legacy, legacy.split.guests['g1']!, mem), contains('belum selesai dipindah'));
      expect(t.split.guests.containsKey('g1'), isTrue, reason: 'tidak ada yang berubah');
    });

    group('Penyimpanan', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));
      tearDown(TripStore.stop);

      test('satu batch: pengeluaran dan pelunasan ditulis ulang, pelunasan diri sendiri dan peserta tambahan dihapus', () async {
        final db = FakeFirebaseFirestore();
        await db.doc('trips/t1').set(sharedTrip('Toba'));
        await db.doc('trips/t1/guests/g1').set(SplitGuest(id: 'g1', name: 'Budi Tamu').toMap());
        await db.doc('trips/t1/expenses/b').set(ex('b', 60000, {mem: 30000, 'g1': 30000}, {'g1': 20000, mem: 20000, own: 20000}).toMap());
        await db.doc('trips/t1/settlements/p1').set(st('p1', own, 'g1', 1000, SettleStatus.pending).toMap());
        await db.doc('trips/t1/settlements/p3').set(st('p3', 'g1', mem, 7000, SettleStatus.confirmed).toMap());
        final app = as(own);
        await TripStore.start(app, own, db: db);
        await settle();
        final t = app.trips.single;
        expect(app.linkGuestToMember(t, t.split.guests['g1']!, mem), isNull);
        await settle();
        expect((await db.doc('trips/t1/guests/g1').get()).exists, isFalse);
        final b = (await db.doc('trips/t1/expenses/b').get()).data()!;
        expect(b['paid'], {mem: 60000});
        expect(b['shares'], {mem: 40000, own: 20000});
        final p1 = (await db.doc('trips/t1/settlements/p1').get()).data()!;
        expect((p1['from'], p1['to'], p1['status']), (own, mem, 'pending'));
        expect((await db.doc('trips/t1/settlements/p3').get()).exists, isFalse);
      });
    });

    testWidgets('Layar: pemilik memilih anggota, konfirmasi, lalu peserta tambahan hilang', (tester) async {
      final t = setup(MemberRole.viewer);
      final app = as(own)..trips.add(t);
      await pump(tester, app, t);
      final link = find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Hubungkan Budi Tamu ke anggota');
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anggota Uji').last);
      await tester.pumpAndSettle();
      expect(find.text('Hubungkan ke Anggota Uji?'), findsOneWidget);
      await tester.tap(find.text('Hubungkan'));
      await tester.pumpAndSettle();
      expect(t.split.guests, isEmpty);
      expect(find.text('Budi Tamu sekarang tercatat sebagai Anggota Uji.'), findsOneWidget);

      // Viewer tidak melihat tombolnya.
      final v = setup(MemberRole.viewer);
      await pump(tester, as(mem)..trips.add(v), v);
      expect(find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Hubungkan Budi Tamu ke anggota'), findsNothing);
    });
  });

  group('Hubungkan akun dihapus / mantan anggota ke anggota', () {
    /// [gone] (Budi Lama) menghapus akunnya, membuat akun baru [baru] (Budi Santoso), dan diundang lagi.
    /// [third] keluar dari trip (mantan anggota).
    const baru = 'budiBaruUji005';
    Trip setup(MemberRole role) {
      final t = trip(role: role);
      t.members.removeWhere((x) => x.uid == third);
      t.members.add(Member(name: 'Budi Santoso', handle: '@budibaru', role: MemberRole.viewer, tint: 2, uid: baru));
      Profiles.instance.put(gone, const ProfileInfo(deleted: true));
      t.split.expenses['x'] = ex('x', 90000, {own: 90000}, {gone: 30000, baru: 30000, own: 30000})
        ..names.addAll({gone: 'Budi Lama', baru: 'Budi Santoso', own: 'Pemilik Uji'});
      t.split.expenses['y'] = ex('y', 40000, {gone: 40000}, {gone: 20000, mem: 20000})..names.addAll({gone: 'Budi Lama', mem: 'Anggota Uji'});
      t.split.expenses['z'] = ex('z', 20000, {third: 20000}, {third: 10000, own: 10000})..names.addAll({third: 'Ketiga Uji'});
      // mem berutang ke akun lama (menunggu); akun lama dan akun baru saling lunas (jadi orang yang sama: dihapus).
      t.split.settlements['p1'] = st('p1', mem, gone, 20000, SettleStatus.pending)..names.addAll({mem: 'Anggota Uji', gone: 'Budi Lama'});
      t.split.settlements['c1'] = st('c1', gone, baru, 5000, SettleStatus.confirmed)..names.addAll({gone: 'Budi Lama', baru: 'Budi Santoso'});
      return t;
    }

    test('akun dihapus ke akun baru: saldo gabungan benar, label hilang, catatan lama dipindah', () {
      final t = setup(MemberRole.viewer);
      final before = SplitBook.of(t);
      expect(before.person(gone).kind, PersonKind.deleted);
      final combined = before.balance[gone]! + before.balance[baru]!;
      final others = {for (final id in [own, mem, third]) id: before.balance[id]};
      final owner = as(own)..trips.add(t);

      expect(owner.linkToMember(t, gone, baru), isNull);
      final after = SplitBook.of(t);
      expect(after.people.containsKey(gone), isFalse, reason: 'label "akun dihapus" hilang');
      expect(after.people.values.where((p) => p.kind == PersonKind.deleted), isEmpty);
      expect(after.balance[baru], combined);
      expect(after.balance[baru], -40000);
      expect({for (final id in [own, mem, third]) id: after.balance[id]}, others);
      expect(after.total, before.total);

      final x = t.split.expenses['x']!;
      expect(x.shares, {baru: 60000, own: 30000});
      expect(x.mode, SplitMode.custom);
      expect(x.names.containsKey(gone), isFalse);
      expect(validateExpense(x), isNull);
      expect(t.split.expenses['y']!.paid, {baru: 40000});
      expect(t.split.settlements.containsKey('c1'), isFalse, reason: 'dari dan ke orang yang sama');
      final p1 = t.split.settlements['p1']!;
      expect((p1.from, p1.to, p1.status), (mem, baru, SettleStatus.pending));
      expect(p1.names, {mem: 'Anggota Uji', baru: 'Budi Santoso'});
      expect(t.split.guests, isEmpty, reason: 'tidak ada peserta tambahan yang dihapus');
    });

    test('akun baru mengonfirmasi pelunasan yang dulu ke akun lama, dan bisa "Saya sudah transfer"', () {
      final t = setup(MemberRole.viewer);
      (as(own)..trips.add(t)).linkToMember(t, gone, baru);
      final b = as(baru)..trips.add(t);
      final p1 = t.split.settlements['p1']!;
      expect(b.canDecide(t, p1), isTrue, reason: 'sekarang penerimanya');
      expect(b.decideSettlement(t, p1, true), isTrue);
      expect(SplitBook.of(t).balance[baru], -60000);
      final debt = SplitBook.of(t).suggestions.where((x) => x.from == baru).toList();
      expect(debt, isNotEmpty);
      expect(b.claimTransfer(t, debt.first.to, debt.first.amount)!.status, SettleStatus.pending);
    });

    test('pelunasan yang jadi utang si penghubung ke anggota kembali menunggu konfirmasi', () {
      final t = setup(MemberRole.editor);
      // Editor mem pernah membayar akun lama (boleh langsung dikonfirmasi: akun dihapus tidak bisa mengonfirmasi).
      final editor = as(mem)..trips.add(t);
      final c2 = editor.recordSettlement(t, mem, gone, 1000)!;
      expect(c2.status, SettleStatus.confirmed);
      expect(editor.linkToMember(t, gone, baru), isNull);
      final s = t.split.settlements[c2.id]!;
      expect((s.from, s.to, s.status, s.decidedBy), (mem, baru, SettleStatus.pending, null));
      expect(editor.canDecide(t, s), isFalse);
      expect((as(baru)..trips.add(t)).canDecide(t, s), isTrue);
    });

    test('mantan anggota dihubungkan ke anggota: label "mantan anggota" hilang, saldo digabung', () {
      final t = setup(MemberRole.viewer);
      final before = SplitBook.of(t);
      expect(before.person(third).kind, PersonKind.former);
      final combined = before.balance[third]! + before.balance[mem]!;
      expect((as(own)..trips.add(t)).linkToMember(t, third, mem), isNull);
      final after = SplitBook.of(t);
      expect(after.people.containsKey(third), isFalse);
      expect(after.people.values.where((p) => p.kind == PersonKind.former), isEmpty);
      expect(after.balance[mem], combined);
      expect(t.split.expenses['z']!.paid, {mem: 20000});
      expect(t.split.expenses['z']!.names[mem], 'Anggota Uji');
    });

    test('ditolak: viewer, tujuan bukan anggota / tanpa akun / id sama, sumber anggota aktif; tidak ada yang berubah', () {
      final t = setup(MemberRole.viewer);
      final snapshot = {for (final e in t.split.expenses.values) e.id: e.toMap()};
      expect((as(mem)..trips.add(t)).linkToMember(t, gone, baru), isNotNull, reason: 'viewer');
      final owner = as(own)..trips.add(t);
      expect(owner.linkToMember(t, gone, 'orangLuar'), isNotNull, reason: 'tujuan bukan anggota');
      expect(owner.linkToMember(t, gone, third), isNotNull, reason: 'mantan anggota bukan tujuan');
      expect(owner.linkToMember(t, gone, gone), isNotNull, reason: 'id sama');
      expect(owner.linkToMember(t, mem, baru), isNotNull, reason: 'anggota aktif tidak dipindah');
      expect(owner.linkToMember(t, 'tidakAda', baru), isNotNull, reason: 'tidak tercatat');
      t.members.add(Member(name: 'Masih Diundang', handle: '@undangan', role: MemberRole.viewer, tint: 0, invitedUid: 'undanganUji006'));
      expect(owner.linkToMember(t, gone, 'undanganUji006'), isNotNull, reason: 'belum bergabung');
      expect({for (final e in t.split.expenses.values) e.id: e.toMap()}, snapshot);
      expect(SplitBook.of(t).person(gone).kind, PersonKind.deleted);
    });

    group('Penyimpanan', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));
      tearDown(TripStore.stop);

      test('satu batch: catatan akun dihapus pindah ke anggota, tanpa menyentuh peserta tambahan', () async {
        final db = FakeFirebaseFirestore();
        await db.doc('trips/t1').set(sharedTrip('Toba'));
        Profiles.instance.put(gone, const ProfileInfo(deleted: true));
        await db.doc('trips/t1/guests/g1').set(SplitGuest(id: 'g1', name: 'Pak Sopir').toMap());
        await db.doc('trips/t1/expenses/b').set(ex('b', 60000, {gone: 60000}, {gone: 20000, mem: 20000, own: 20000}).toMap());
        await db.doc('trips/t1/settlements/p1').set(st('p1', own, gone, 1000, SettleStatus.pending).toMap());
        await db.doc('trips/t1/settlements/p3').set(st('p3', gone, mem, 7000, SettleStatus.confirmed).toMap());
        final app = as(own);
        await TripStore.start(app, own, db: db);
        await settle();
        final t = app.trips.single;
        expect(SplitBook.of(t).person(gone).kind, PersonKind.deleted);
        expect(app.linkToMember(t, gone, mem), isNull);
        await settle();
        expect((await db.doc('trips/t1/guests/g1').get()).exists, isTrue);
        final b = (await db.doc('trips/t1/expenses/b').get()).data()!;
        expect(b['paid'], {mem: 60000});
        expect(b['shares'], {mem: 40000, own: 20000});
        final p1 = (await db.doc('trips/t1/settlements/p1').get()).data()!;
        expect((p1['from'], p1['to'], p1['status']), (own, mem, 'pending'));
        expect((await db.doc('trips/t1/settlements/p3').get()).exists, isFalse);
      });
    });

    testWidgets('Layar: pemilik memindah catatan akun dihapus dengan konfirmasi dua nama; viewer tanpa tombol', (tester) async {
      final t = setup(MemberRole.viewer);
      final app = as(own)..trips.add(t);
      await pump(tester, app, t);
      expect(find.text('akun dihapus'), findsOneWidget);
      final link = find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Hubungkan Budi Lama ke anggota');
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Budi Santoso').last);
      await tester.pumpAndSettle();
      expect(find.text('Pindahkan semua catatan Budi Lama (akun dihapus) ke Budi Santoso?'), findsOneWidget);
      await tester.tap(find.text('Pindahkan'));
      await tester.pumpAndSettle();
      expect(find.text('Budi Lama sekarang tercatat sebagai Budi Santoso.'), findsOneWidget);
      expect(find.text('akun dihapus'), findsNothing);
      expect(SplitBook.of(t).people.containsKey(gone), isFalse);

      // Viewer tidak melihat tombolnya.
      final v = setup(MemberRole.viewer);
      await pump(tester, as(mem)..trips.add(v), v);
      expect(find.text('akun dihapus'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Hubungkan Budi Lama ke anggota'), findsNothing);
    });
  });
}
