import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../travel_mode/notification_service.dart';

/// Satu pengingat lokal yang akan dijadwalkan di HP.
@immutable
class Reminder {
  const Reminder(this.id, this.when, this.title, this.body);
  final int id;
  final DateTime when;
  final String title, body;

  @override
  bool operator ==(Object other) =>
      other is Reminder && other.id == id && other.when == when && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(id, when, title, body);
}

/// Isi pengingat H-1, memakai centang packing list milik akun ini (bukan centang anggota lain).
String _packNote(Trip t) {
  final left = t.packCount - t.packedCount;
  if (t.packCount == 0 || left == 0) return '${t.title} dimulai besok. Cek lagi packing list-mu.';
  return '${t.title} dimulai besok. Masih ada $left barang yang belum kamu centang di packing list.';
}

/// iOS menyimpan paling banyak 64 notifikasi terjadwal per aplikasi.
const maxReminders = 60;

/// Jam pengingat H-1, sama dengan teks di halaman Pengaturan.
const dayBeforeHour = 19;

/// Pengingat untuk trip yang belum selesai: H-1 keberangkatan pukul 19.00 dan
/// [Trip.remindOffset] menit sebelum tiap aktivitas yang belum di-check-in.
/// [dayBefore] dan [each] berasal dari halaman Pengaturan; tiap trip juga punya saklarnya sendiri.
List<Reminder> remindersFor(Iterable<Trip> trips, {required DateTime now, bool dayBefore = true, bool each = true}) {
  final out = <Reminder>[];
  for (final t in trips) {
    final start = t.start;
    if (start == null) continue;
    if (dayBefore && t.remindDayBefore) {
      out.add(Reminder(
        _id('${t.id}|h1'),
        DateTime(start.year, start.month, start.day - 1, dayBeforeHour),
        'Besok berangkat',
        _packNote(t),
      ));
    }
    if (!each || !t.remindEach) continue;
    for (var d = 0; d < t.plan.length; d++) {
      for (var i = 0; i < t.plan[d].length; i++) {
        if (t.isChecked(d, i)) continue;
        final s = t.plan[d][i];
        final at = DateTime(start.year, start.month, start.day + d).add(Duration(minutes: s.startMin));
        out.add(Reminder(
          _id('${t.id}|$d|$i'),
          at.subtract(Duration(minutes: t.remindOffset)),
          s.name,
          'Mulai pukul ${s.start}, ${t.remindOffset} menit lagi.',
        ));
      }
    }
  }
  final upcoming = out.where((r) => r.when.isAfter(now)).toList()..sort((a, b) => a.when.compareTo(b.when));
  return upcoming.take(maxReminders).toList();
}

/// Id notifikasi stabil dari teks, supaya jadwal ulang menimpa pengingat yang sama.
int _id(String s) {
  var h = 0;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// Menjadwalkan ulang pengingat setiap kali trip atau pengaturan berubah.
class ReminderScheduler {
  ReminderScheduler._(this.app, this.apply, this.clock);

  final AppState app;
  final Future<void> Function(List<Reminder>) apply;
  final DateTime Function() clock;
  List<Reminder> _last = const [];
  Timer? _debounce;

  static ReminderScheduler? _active;

  /// [apply] dan [clock] bisa diganti di tes; bawaannya memakai NotificationService (Travel Mode).
  static ReminderScheduler start(
    AppState app, {
    Future<void> Function(List<Reminder>)? apply,
    DateTime Function()? clock,
    Duration delay = const Duration(seconds: 1),
  }) {
    _active?.stop();
    final s = _active = ReminderScheduler._(app, apply ?? _toPlugin, clock ?? DateTime.now);
    s._delay = delay;
    app.addListener(s._changed);
    s._changed();
    return s;
  }

  Duration _delay = const Duration(seconds: 1);

  void stop() {
    app.removeListener(_changed);
    _debounce?.cancel();
    if (_active == this) _active = null;
  }

  // Banyak perubahan berurutan (misalnya saat data akun dimuat) cukup dijadwalkan sekali.
  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(_delay, reschedule);
  }

  Future<void> reschedule() async {
    final list = remindersFor(
      app.loggedIn ? app.trips : const [],
      now: clock(),
      dayBefore: app.settings['remindDayBefore'] ?? true,
      each: app.settings['remindEach'] ?? true,
    );
    if (listEquals(list, _last)) return;
    _last = list;
    try {
      await apply(list);
    } catch (e) {
      debugPrint('Gagal menjadwalkan pengingat: $e');
    }
  }

  static Future<void> _toPlugin(List<Reminder> list) async {
    final n = NotificationService.instance;
    // Izin notifikasi baru diminta saat memang ada trip yang perlu diingatkan.
    if (list.isNotEmpty) await n.init();
    await n.replaceAll([for (final r in list) (id: r.id, when: r.when, title: r.title, body: r.body)]);
  }
}
