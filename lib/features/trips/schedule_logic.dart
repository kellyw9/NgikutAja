import 'dart:math' as math;

import '../../core/format.dart';
import '../../data/models.dart';
import '../../data/places.dart';

/// Pasangan aktivitas yang jamnya tumpang tindih dalam satu hari (indeks).
List<(int, int)> conflictsIn(List<Stop> day) {
  final out = <(int, int)>[];
  for (var i = 0; i < day.length; i++) {
    for (var j = i + 1; j < day.length; j++) {
      if (day[i].startMin < day[j].endMin && day[j].startMin < day[i].endMin) out.add((i, j));
    }
  }
  return out;
}

Set<int> conflictIndexes(List<Stop> day) => {
  for (final (a, b) in conflictsIn(day)) ...[a, b],
};

int activeMinutes(List<Stop> day) => day.fold(0, (a, s) => a + s.duration);

/// Jeda paling pendek antar aktivitas berurutan (menurut jam), dalam menit.
int? shortestGap(List<Stop> day) {
  final s = [...day]..sort((a, b) => a.startMin.compareTo(b.startMin));
  int? best;
  for (var i = 1; i < s.length; i++) {
    final g = s[i].startMin - s[i - 1].endMin;
    if (g >= 0 && (best == null || g < best)) best = g;
  }
  return best;
}

bool isPacked(List<Stop> day) => activeMinutes(day) >= 8 * 60;

class Suggestion {
  Suggestion({required this.icon, required this.title, required this.sub, required this.apply});
  final String icon;
  final String title;
  final String sub;
  final void Function(List<List<Stop>> plan) apply;
}

class DayIssue {
  DayIssue({required this.day, required this.conflict, required this.title, required this.lines});
  final int day;
  final bool conflict;
  final String title;
  final List<String> lines;
}

/// Geser [target] ke [newStart] dan mundurkan aktivitas setelahnya yang jadi bertabrakan.
/// Mengembalikan nama + jam baru aktivitas lain yang ikut bergeser.
List<String> shiftCascade(List<Stop> day, Stop target, int newStart) {
  final moved = <String>[];
  final dur = target.duration;
  target
    ..start = fromMinutes(newStart)
    ..end = fromMinutes(newStart + dur);
  final later = day.where((s) => !identical(s, target) && s.startMin >= newStart).toList()..sort((a, b) => a.startMin.compareTo(b.startMin));
  var cursor = target.endMin;
  for (final s in later) {
    if (s.startMin < cursor) {
      final d = s.duration;
      final ns = cursor + 15;
      s
        ..start = fromMinutes(ns)
        ..end = fromMinutes(ns + d);
      moved.add('${s.name} ikut mundur ke ${s.start}–${s.end}');
    }
    cursor = s.endMin;
  }
  return moved;
}

(List<DayIssue>, List<Suggestion>) analyze(List<List<Stop>> plan) {
  final issues = <DayIssue>[];
  final tips = <Suggestion>[];
  for (var d = 0; d < plan.length; d++) {
    final day = plan[d];
    final cs = conflictsIn(day);
    if (cs.isNotEmpty) {
      final involved = conflictIndexes(day).toList()..sort();
      issues.add(
        DayIssue(
          day: d,
          conflict: true,
          title: 'Jadwal bertabrakan di Hari ${d + 1}',
          lines: [for (final i in involved) '${day[i].name}: ${day[i].start}–${day[i].end}'],
        ),
      );
      final (i, j) = cs.first;
      final a = day[i].startMin <= day[j].startMin ? day[i] : day[j];
      final b = identical(a, day[i]) ? day[j] : day[i];
      final ns = a.endMin + 15;
      // Pratinjau di salinan supaya teks saran sesuai hasil sebenarnya.
      final preview = [for (final s in day) s.copy()];
      final pb = preview[day.indexOf(b)];
      final others = shiftCascade(preview, pb, ns);
      tips.add(
        Suggestion(
          icon: 'schedule',
          title: 'Geser ${b.name} ke ${fromMinutes(ns)}',
          sub: others.isEmpty ? 'Durasi tetap ${durationText(b.duration)}' : 'Jadwal ${others.first}',
          apply: (p) {
            final target = p[d].firstWhere((s) => s.name == b.name && s.start == b.start);
            shiftCascade(p[d], target, ns);
          },
        ),
      );
    }
    if (isPacked(day)) {
      final s = [...day]..sort((x, y) => x.startMin.compareTo(y.startMin));
      final gap = shortestGap(day);
      issues.add(
        DayIssue(
          day: d,
          conflict: false,
          title: 'Jadwal terlalu padat di Hari ${d + 1}',
          lines: [
            '${durationText(activeMinutes(day))} aktivitas dari ${s.first.start} sampai ${s.last.end}'
                '${gap != null ? ', jeda tersisa paling pendek $gap menit' : ''}.',
          ],
        ),
      );
      if (plan.length > 1) {
        var lightest = d == 0 ? 1 : 0;
        for (var k = 0; k < plan.length; k++) {
          if (k != d && activeMinutes(plan[k]) < activeMinutes(plan[lightest])) lightest = k;
        }
        final longest = [...day]..sort((x, y) => y.duration.compareTo(x.duration));
        final pick = longest.first;
        tips.add(
          Suggestion(
            icon: 'drive_file_move',
            title: 'Pindahkan ${pick.name} ke Hari ${lightest + 1}',
            sub: 'Hari ${d + 1} menjadi ${durationText(activeMinutes(day) - pick.duration)}',
            apply: (p) {
              final from = p[d];
              final target = from.firstWhere((x) => x.name == pick.name && x.start == pick.start);
              from.remove(target);
              appendToDay(p[lightest], target);
            },
          ),
        );
      }
    }
  }
  return (issues, tips);
}

/// Hasil [reorderWithTimes]: [day] urutan baru, [stop] aktivitas yang digeser,
/// [moved] teks aktivitas lain yang ikut mundur.
class ReorderResult {
  ReorderResult(this.day, this.stop, this.moved);
  final List<Stop> day;
  final Stop stop;
  final List<String> moved;
}

/// Drag and drop dalam satu hari: jam aktivitas yang digeser ikut posisi barunya.
/// [to] = posisi akhir setelah aktivitas diangkat dari posisi [from].
///
/// - Ada aktivitas di atasnya: mulai = selesai aktivitas itu + 15 menit.
/// - Paling atas: mulai = mulai aktivitas di bawahnya − durasi − 15 menit (minimal 00.00).
/// - Aktivitas sesudahnya yang jadi bertabrakan ikut mundur ([shiftCascade]).
/// Durasi tidak berubah. Mengembalikan null jika jadwal akan melewati 23.59.
/// Objek [Stop] di [day] diubah langsung hanya jika hasilnya muat.
ReorderResult? reorderWithTimes(List<Stop> day, int from, int to) {
  const lastMinute = 24 * 60 - 1;
  final originals = [...day];
  final copies = [for (final s in day) s.copy()];
  final moving = originals.removeAt(from);
  final copy = copies.removeAt(from);
  final at = to.clamp(0, copies.length);

  final above = at > 0 ? copies[at - 1] : null;
  final below = at < copies.length ? copies[at] : null;
  final dur = copy.duration;
  final newStart = above != null
      ? above.endMin + 15
      : below != null
      ? (below.startMin - dur - 15).clamp(0, lastMinute)
      : copy.startMin;
  if (newStart + dur > lastMinute) return null;

  originals.insert(at, moving);
  copies.insert(at, copy);
  final durations = [for (final s in copies) s.duration];
  final moved = shiftCascade(copies, copy, newStart);
  // fromMinutes memotong jam di 23.59, jadi durasi yang menyusut berarti tidak muat.
  for (var i = 0; i < copies.length; i++) {
    if (copies[i].duration != durations[i]) return null;
  }

  for (var i = 0; i < originals.length; i++) {
    originals[i]
      ..start = copies[i].start
      ..end = copies[i].end;
  }
  // Urutan selalu mengikuti jam (jam sama: posisi setelah digeser).
  final pos = {for (var i = 0; i < originals.length; i++) originals[i]: i};
  originals.sort((a, b) {
    final c = a.startMin.compareTo(b.startMin);
    return c != 0 ? c : pos[a]!.compareTo(pos[b]!);
  });
  return ReorderResult(originals, moving, moved);
}

/// Taruh aktivitas di urutan terakhir hari tujuan, mulai 15 menit setelah aktivitas terakhir.
int appendToDay(List<Stop> day, Stop s) {
  final dur = s.duration;
  final last = day.isEmpty ? null : day.map((x) => x.endMin).reduce((a, b) => a > b ? a : b);
  final ns = last == null ? s.startMin : last + 15;
  s
    ..start = fromMinutes(ns)
    ..end = fromMinutes(ns + dur);
  day.add(s);
  return ns;
}

// ---------------- peringatan wilayah dan perjalanan ----------------
// Hanya peringatan: jadwal tetap bisa disimpan dan dipublish.

/// Stop yang lebih jauh dari ini (km, garis lurus) dari pusat tempat-tempat lain di hari yang sama
/// dianggap di luar wilayah hari itu.
const regionKm = 40.0;

/// Perkiraan perjalanan darat: jalan berkelok sekitar 1,3 kali garis lurus, rata-rata 30 km/jam.
const roadFactor = 1.3;
const roadKmh = 30.0;

double kmBetween(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

double _km(Stop a, Stop b) => kmBetween(a.lat!, a.lng!, b.lat!, b.lng!);

/// Menit perjalanan darat perkiraan untuk jarak garis lurus [km].
int travelMinutes(double km) => (km * roadFactor / roadKmh * 60).round();

/// Pusat wilayah satu hari: median lintang dan bujur titik-titik stop (tidak terseret satu stop yang jauh).
(double, double)? dayCenter(List<Stop> day) {
  final pts = day.where((s) => s.hasPoint).toList();
  if (pts.isEmpty) return null;
  double median(List<double> v) {
    v.sort();
    final m = v.length ~/ 2;
    return v.length.isOdd ? v[m] : (v[m - 1] + v[m]) / 2;
  }

  return (median([for (final s in pts) s.lat!]), median([for (final s in pts) s.lng!]));
}

/// Peringatan per stop dalam satu hari, kunci = indeks stop di [day].
Map<int, List<String>> dayWarnings(List<Stop> day) {
  final out = <int, List<String>>{};
  void add(int i, String w) => out.putIfAbsent(i, () => []).add(w);

  // Jam buka dari katalog.
  for (var i = 0; i < day.length; i++) {
    final h = placeForStop(day[i])?.hours;
    if (h == null) continue;
    if (day[i].startMin < toMinutes(h.$1)) {
      add(i, 'Baru buka pukul ${h.$1}.');
    } else if (day[i].endMin > toMinutes(h.$2)) {
      add(i, 'Tutup pukul ${h.$2}, jadwal sampai ${day[i].end}.');
    }
  }

  // Wilayah hari ini: minimal 3 titik supaya jelas mana yang menyimpang.
  final withPoint = [for (var i = 0; i < day.length; i++) if (day[i].hasPoint) i];
  if (withPoint.length >= 3) {
    for (final i in withPoint) {
      final others = [for (final k in withPoint) if (k != i) day[k]];
      final c = dayCenter(others)!;
      final km = kmBetween(day[i].lat!, day[i].lng!, c.$1, c.$2);
      if (km > regionKm) add(i, 'Sekitar ${km.round()} km dari tempat lain di hari ini.');
    }
  }

  // Jarak antar stop berurutan menurut jam dibanding jedanya.
  final order = [for (var i = 0; i < day.length; i++) i]..sort((a, b) => day[a].startMin.compareTo(day[b].startMin));
  for (var k = 1; k < order.length; k++) {
    final a = day[order[k - 1]], b = day[order[k]];
    if (!a.hasPoint || !b.hasPoint) continue;
    final gap = b.startMin - a.endMin;
    if (gap < 0) continue; // sudah ditandai sebagai jam bentrok
    final km = _km(a, b);
    final need = travelMinutes(km);
    // Toleransi 10 menit; jarak di bawah 2 km dianggap jalan kaki sebentar.
    if (km >= 2 && need > gap + 10) {
      add(order[k], 'Dari ${a.name} sekitar ${(km * roadFactor).round()} km (kira-kira ${durationText(need)} perjalanan), jedanya ${durationText(gap)}.');
    }
  }
  return out;
}

/// Urutkan tempat katalog dari yang paling dekat dengan stop di hari itu. Tanpa titik: urutan tetap.
List<Place> nearestFirst(List<Place> places, List<Stop> day) {
  final c = dayCenter(day);
  if (c == null) return places;
  double d(Place p) => p.hasPoint ? kmBetween(p.lat!, p.lng!, c.$1, c.$2) : double.infinity;
  return [...places]..sort((a, b) => d(a).compareTo(d(b)));
}
