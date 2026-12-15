import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';

const owner = 'pemilikUji001';
const me = 'akunUji002';

AppState account() =>
    AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
      ..onboarded = true
      ..signInExternal(uid: me, name: 'Uji', handle: '@uji');

/// Trip milik [owner] dengan akun ini sebagai [role].
Trip sharedTrip(MemberRole role) => Trip(
  id: 't1',
  title: 'Medan',
  city: 'Medan',
  region: 'Medan, Sumatera Utara',
  start: DateTime(2026, 12, 12),
  cover: null,
  plan: [[]],
  ownerId: owner,
  members: [
    Member(name: 'Pemilik', handle: '@pemilik', role: MemberRole.owner, tint: 0, uid: owner),
    Member(name: 'Uji', handle: '@uji', role: role, tint: 1, uid: me),
  ],
  expenses: [Expense(id: 'e1', name: 'Makan', cat: ExpenseCat.values.first, amount: 50000, by: 'Pemilik', day: 0, time: '12.00')],
);

/// Pengeluaran format baru (subkoleksi), dibayar pemilik dan dibagi dua.
SplitExpense biaya(String id) => SplitExpense(
  id: id,
  name: 'Bensin',
  cat: ExpenseCat.values.first,
  amount: 20000,
  day: 0,
  time: '13.00',
  paid: {owner: 20000},
  shares: {owner: 10000, me: 10000},
);

TripPhoto photo() => TripPhoto(src: 'foto.jpg', day: 0, caption: 'Danau', time: '10.00', publicVisible: false);

void main() {
  group('Viewer (Hanya lihat) tidak bisa mengubah isi trip', () {
    test('check-in, pengeluaran, foto, dan updateTrip tidak melakukan apa-apa', () {
      final app = account();
      final t = sharedTrip(MemberRole.viewer);
      app.trips.add(t);
      expect(app.canEdit(t), isFalse);
      var notified = 0;
      app.addListener(() => notified++);

      app.checkIn(t, 0, 0);
      t.split.expenses['x1'] = biaya('x1');
      final saved = app.saveExpense(t, biaya('x2'));
      final deleted = app.deleteExpense(t, t.split.expenses['x1']!);
      final guest = app.saveGuest(t, 'Sopir');
      final recorded = app.recordSettlement(t, me, owner, 10000);
      app.addPhoto(t, photo());
      final changed = app.updateTrip(t, () => t.story = 'Ditulis viewer');

      expect(t.checkins, isEmpty);
      expect(t.expenses.map((e) => e.id), ['e1']);
      expect([saved, deleted, guest, recorded], [false, false, null, null]);
      expect(t.split.expenses.keys, ['x1']);
      expect(t.split.guests, isEmpty);
      expect(t.split.settlements, isEmpty);
      expect(t.photos, isEmpty);
      expect(changed, isFalse);
      expect(t.story, '');
      expect(notified, 0);
    });

    test('simpan jadwal Customize ditolak, jadwal tidak berubah', () async {
      final app = account();
      final t = sharedTrip(MemberRole.viewer);
      app.trips.add(t);
      await expectLater(app.saveTripPlan(t, [[], []], ['Hari 1', 'Hari 2']), throwsStateError);
      expect(t.plan, hasLength(1));
    });
  });

  test('editor tetap bisa mengubah isi trip', () {
    final app = account();
    final t = sharedTrip(MemberRole.editor);
    app.trips.add(t);
    expect(app.canEdit(t), isTrue);

    app.checkIn(t, 0, 0);
    app.addPhoto(t, photo());
    expect(app.saveExpense(t, biaya('x2')), isTrue);
    expect(app.deleteExpense(t, t.split.expenses['x2']!), isTrue);
    expect(app.saveExpense(t, biaya('x3')), isTrue);
    expect(app.updateTrip(t, () => t.story = 'Ditulis editor'), isTrue);

    expect(t.checkins.keys, ['0-0']);
    expect(t.photos, hasLength(1));
    expect(t.split.expenses.keys, ['x3']);
    expect(t.expenses.map((e) => e.id), ['e1'], reason: 'data lama tidak diubah, hanya diteruskan');
    expect(t.story, 'Ditulis editor');
  });
}
