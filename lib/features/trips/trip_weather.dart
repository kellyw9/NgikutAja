import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../service/weather_api.dart';
import 'schedule_logic.dart' show dayCenter;

/// Prakiraan cuaca per hari trip dari Open-Meteo. Lokasi tiap hari = pusat titik stop hari itu.
/// [onlyDay]: hanya satu hari (Travel Mode menampilkan cuaca hari ini).
class TripWeather extends StatefulWidget {
  const TripWeather({super.key, required this.trip, this.onlyDay});
  final Trip trip;
  final int? onlyDay;

  @override
  State<TripWeather> createState() => _TripWeatherState();
}

class _TripWeatherState extends State<TripWeather> {
  Future<List<(int, DayWeather)>>? _future;
  bool _inRange = true;

  List<int> get _days => widget.onlyDay != null ? [widget.onlyDay!] : [for (var d = 0; d < widget.trip.days; d++) d];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_future != null) return;
    final app = AppScope.read(context);
    final today = DateTime(app.today.year, app.today.month, app.today.day);
    final last = today.add(const Duration(days: forecastDays - 1));
    _inRange = _days.any((d) {
      final date = widget.trip.dayDate(d);
      return date != null && !date.isBefore(today) && !date.isAfter(last);
    });
    if (_inRange) _future = _load(today);
  }

  Future<List<(int, DayWeather)>> _load(DateTime today) async {
    final t = widget.trip;
    final whole = dayCenter([for (final day in t.plan) ...day]);
    // Hari-hari di wilayah yang sama (dibulatkan sekitar 10 km) diminta sekaligus.
    final groups = <String, ((double, double), List<int>)>{};
    for (final d in _days) {
      if (t.dayDate(d) == null) continue;
      final c = dayCenter(t.plan[d]) ?? whole;
      if (c == null) continue;
      groups.putIfAbsent('${c.$1.toStringAsFixed(1)},${c.$2.toStringAsFixed(1)}', () => (c, <int>[])).$2.add(d);
    }
    final out = <(int, DayWeather)>[];
    for (final (c, days) in groups.values) {
      final dates = [for (final d in days) t.dayDate(d)!]..sort();
      final list = await dailyForecast(c.$1, c.$2, from: dates.first, to: dates.last, today: today);
      for (final d in days) {
        final w = list.where((x) => sameDay(x.date, t.dayDate(d)!)).firstOrNull;
        if (w != null) out.add((d, w));
      }
    }
    return out..sort((a, b) => a.$1.compareTo(b.$1));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.onlyDay != null ? 'Cuaca hari ini' : 'Prakiraan cuaca';
    if (!_inRange) {
      return _card(title, [Text('Prakiraan cuaca muncul paling lambat $forecastDays hari sebelum tanggal perjalanan.', style: AppText.small.muted)]);
    }
    return FutureBuilder<List<(int, DayWeather)>>(
      future: _future,
      builder: (context, s) {
        if (s.connectionState == ConnectionState.waiting) {
          return _card(title, [Text('Memuat prakiraan cuaca...', style: AppText.small.muted)]);
        }
        final rows = s.data ?? const [];
        if (s.hasError || rows.isEmpty) {
          if (s.hasError) debugPrint('Cuaca gagal dimuat: ${s.error}');
          return _card(title, [Text('Prakiraan cuaca belum bisa dimuat. Cek koneksi internet.', style: AppText.small.muted)]);
        }
        return _card(title, [
          for (var k = 0; k < rows.length; k++) ...[
            if (k > 0) const SizedBox(height: 10),
            _row(rows[k].$1, rows[k].$2),
          ],
        ]);
      },
    );
  }

  Widget _row(int d, DayWeather w) {
    final date = widget.trip.dayDate(d)!;
    final head = widget.onlyDay != null ? w.label : 'Hari ${d + 1}, ${dateShort(date)}';
    final detail = [if (widget.onlyDay == null) w.label, ?w.tempText].join(', ');
    return Semantics(
      container: true,
      label: '$head. $detail${w.rainChance == null ? '' : '. Peluang hujan ${w.rainChance} persen'}',
      child: ExcludeSemantics(
        child: Row(
          children: [
            AppIcon(w.icon, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(head, style: AppText.bodyStrong),
                  if (detail.isNotEmpty) Text(detail, style: AppText.small.muted),
                ],
              ),
            ),
            if (w.rainChance != null) ...[
              const SizedBox(width: 8),
              const AppIcon('water_drop', size: 16, color: AppColors.muted),
              const SizedBox(width: 2),
              Text('${w.rainChance}%', style: AppText.small.muted),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card(String title, List<Widget> body) => NgCard(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppText.bodyStrong),
        const SizedBox(height: 10),
        ...body,
        const SizedBox(height: 10),
        // Lisensi Open-Meteo (CC BY 4.0) meminta sumber data dicantumkan.
        Text('Data cuaca: Open-Meteo.com', style: AppText.small.muted),
      ],
    ),
  );
}
