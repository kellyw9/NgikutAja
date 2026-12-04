// Tes pengingat jadwal trip (Travel Mode): perhitungan jadwal dan penjadwalan ulang.
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/reminder_service.dart';

final now = DateTime(2026, 11, 4, 9, 41);

Stop stop(String start, String name) => Stop(start: start, end: start, name: name, cat: Category.budaya);

Trip trip(String id, DateTime start, List<List<Stop>> plan) =>
    Trip(id: id, title: 'Trip $id', city: 'Medan', region: 'Sumatera Utara', start: start, cover: null, plan: plan);

void main() {
  group('remindersFor', () {
    test('H-1 pukul 19.00 dan 30 menit sebelum tiap aktivitas, urut waktu', () {
      final t = trip('a', DateTime(2026, 11, 5), [
        [stop('08.00', 'Masjid Raya'), stop('10.30', 'Istana Maimun')],
        [stop('07.15', 'Pasar Petisah')],
      ]);
      final r = remindersFor([t], now: now);
      expect(r.map((x) => x.when), [
        DateTime(2026, 11, 4, 19),
        DateTime(2026, 11, 5, 7, 30),
        DateTime(2026, 11, 5, 10),
        DateTime(2026, 11, 6, 6, 45),
      ]);
      expect(r.first.title, 'Besok berangkat');
      expect(r[1].title, 'Masjid Raya');
      expect(r[1].body, 'Mulai pukul 08.00, 30 menit lagi.');
    });

    test('yang sudah lewat dan yang sudah di-check-in tidak dijadwalkan', () {
      final t = trip('b', DateTime(2026, 11, 4), [
        [stop('09.00', 'Sudah lewat'), stop('11.00', 'Sudah check-in'), stop('13.00', 'Berikutnya')],
      ])..checkins['0-1'] = '10.55';
      final r = remindersFor([t], now: now);
      expect(r.map((x) => x.title), ['Berikutnya']);
    });

    test('saklar di Pengaturan dan di trip mematikan pengingat, jarak menit mengikuti trip', () {
      final t = trip('c', DateTime(2026, 11, 6), [
        [stop('08.00', 'Danau Toba')],
      ])..remindOffset = 60;
      expect(remindersFor([t], now: now, dayBefore: false, each: false), isEmpty);
      expect(remindersFor([t], now: now, dayBefore: false).single.when, DateTime(2026, 11, 6, 7));
      t.remindEach = false;
      expect(remindersFor([t], now: now).single.title, 'Besok berangkat');
    });

    test('paling banyak 60 pengingat, yang terdekat didahulukan', () {
      final t = trip('d', DateTime(2026, 11, 10), [
        for (var d = 0; d < 10; d++) [for (var h = 8; h < 16; h++) stop('${'$h'.padLeft(2, '0')}.00', 'Tempat $d-$h')],
      ]);
      final r = remindersFor([t], now: now);
      expect(r, hasLength(maxReminders));
      expect(r.first.title, 'Besok berangkat');
      expect(r.last.when.isBefore(DateTime(2026, 11, 18)), true);
    });

    test('id tetap sama saat dihitung ulang', () {
      final t = trip('e', DateTime(2026, 11, 5), [
        [stop('08.00', 'A')],
      ]);
      expect(remindersFor([t], now: now).map((x) => x.id), remindersFor([t], now: now).map((x) => x.id));
    });
  });

  group('ReminderScheduler', () {
    test('menjadwalkan ulang saat trip atau pengaturan berubah, dan mengosongkan saat logout', () async {
      final app = AppState(null, now: now, watchNetwork: false)
        ..onboarded = true
        ..signInExternal(uid: 'ujiPengingat1', name: 'Uji');
      final applied = <List<Reminder>>[];
      final s = ReminderScheduler.start(app, apply: (l) async => applied.add(l), clock: () => now, delay: Duration.zero);
      addTearDown(s.stop);
      await Future<void>.delayed(Duration.zero);
      final before = applied.length;

      app.trips.add(trip('f', DateTime(2026, 11, 5), [
        [stop('08.00', 'A')],
      ]));
      app.setSetting('remindDayBefore', true); // memicu notifyListeners
      await Future<void>.delayed(Duration.zero);
      expect(applied.length, before + 1);
      expect(applied.last.map((r) => r.title), contains('A'));

      app.setSetting('remindEach', false);
      await Future<void>.delayed(Duration.zero);
      expect(applied.last.map((r) => r.title), isNot(contains('A')));

      final count = applied.length;
      app.setSetting('social', true); // tidak mengubah jadwal: tidak dikirim ulang
      await Future<void>.delayed(Duration.zero);
      expect(applied.length, count);

      app.logout();
      await Future<void>.delayed(Duration.zero);
      expect(applied.last, isEmpty);
    });
  });
}
