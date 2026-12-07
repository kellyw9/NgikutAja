import '../models/trip_detail.dart';
import '../models/trip_stop_model.dart';
import 'time_utils.dart';

/// Dua stop yang rentang waktunya saling beririsan.
class ScheduleIssue {
  final String dayId;
  final String stopIdA;
  final String stopIdB;

  const ScheduleIssue({
    required this.dayId,
    required this.stopIdA,
    required this.stopIdB,
  });
}

/// Pengecek bentrok jadwal. Bersifat informatif: hasilnya hanya untuk
/// peringatan dan TIDAK boleh menghalangi penyimpanan.
///
/// TODO(KONFIRMASI): definisi bentrok masih asumsi.
/// - Stop tanpa jam diabaikan.
/// - Stop tanpa durasi dianggap berdurasi 0 menit.
/// - Bersentuhan di ujung (selesai 09.00, mulai 09.00) bukan bentrok.
/// Peringatan "jadwal padat" (jumlah/durasi aktivitas) belum ada
/// karena ambangnya belum disepakati.
class ScheduleConflictChecker {
  const ScheduleConflictChecker();

  /// [stopsInOrder] sebaiknya sudah terurut berdasarkan `order`.
  List<ScheduleIssue> checkDay({
    required String dayId,
    required List<TripStopModel> stopsInOrder,
  }) {
    final issues = <ScheduleIssue>[];

    for (var i = 0; i < stopsInOrder.length; i++) {
      final a = stopsInOrder[i];
      final startA = parseHHmm(a.startTime);
      if (startA == null) continue;
      final endA = startA + (a.durationMinutes ?? 0);

      for (var j = i + 1; j < stopsInOrder.length; j++) {
        final b = stopsInOrder[j];
        final startB = parseHHmm(b.startTime);
        if (startB == null) continue;
        final endB = startB + (b.durationMinutes ?? 0);

        if (_overlaps(startA, endA, startB, endB)) {
          issues.add(ScheduleIssue(dayId: dayId, stopIdA: a.id, stopIdB: b.id));
        }
      }
    }
    return issues;
  }

  /// Hasil per hari. Hari tanpa masalah tidak dimasukkan.
  Map<String, List<ScheduleIssue>> checkAll(TripDetail detail) {
    final result = <String, List<ScheduleIssue>>{};
    for (final day in detail.days) {
      final issues = checkDay(
        dayId: day.id,
        stopsInOrder: detail.stopsOfDay(day.id),
      );
      if (issues.isNotEmpty) result[day.id] = issues;
    }
    return result;
  }

  bool _overlaps(int startA, int endA, int startB, int endB) {
    if (startA == startB) return true;
    return startA < endB && startB < endA;
  }
}
