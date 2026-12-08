import 'dart:convert';

import 'package:http/http.dart' as http;

/// Prakiraan cuaca satu hari.
class DayWeather {
  const DayWeather({required this.date, required this.code, this.tempMin, this.tempMax, this.rainChance});
  final DateTime date;

  /// Kode cuaca WMO dari Open-Meteo.
  final int code;
  final double? tempMin;
  final double? tempMax;

  /// Peluang hujan tertinggi hari itu, persen.
  final int? rainChance;

  String get label => weatherLabel(code);
  String get icon => weatherIcon(code);

  /// "24 sampai 31°C".
  String? get tempText => tempMin == null || tempMax == null ? null : '${tempMin!.round()} sampai ${tempMax!.round()}°C';
}

/// Kode WMO ke kalimat. https://open-meteo.com/en/docs (bagian WMO Weather interpretation codes)
String weatherLabel(int code) => switch (code) {
  0 => 'Cerah',
  1 || 2 => 'Cerah berawan',
  3 => 'Berawan',
  45 || 48 => 'Berkabut',
  51 || 53 || 55 || 56 || 57 => 'Gerimis',
  61 || 80 => 'Hujan ringan',
  63 || 81 || 66 => 'Hujan sedang',
  65 || 82 || 67 => 'Hujan lebat',
  71 || 73 || 75 || 77 || 85 || 86 => 'Salju',
  95 => 'Badai petir',
  96 || 99 => 'Badai petir dan hujan es',
  _ => 'Berawan',
};

/// Nama ikon di icon_paths.dart.
String weatherIcon(int code) => switch (code) {
  0 => 'sunny',
  1 || 2 => 'partly_cloudy_day',
  45 || 48 => 'foggy',
  >= 51 && <= 67 || >= 80 && <= 82 => 'rainy',
  >= 95 => 'thunderstorm',
  _ => 'cloud',
};

/// Open-Meteo memberi prakiraan sampai 16 hari ke depan (hari ini termasuk).
const forecastDays = 16;

final _cache = <String, (DateTime, List<DayWeather>)>{};

/// Prakiraan harian dari Open-Meteo (gratis, tanpa key) untuk tanggal [from] sampai [to].
/// Tanggal di luar jangkauan prakiraan dilewati. [today] dipakai untuk menghitung jangkauan itu.
Future<List<DayWeather>> dailyForecast(
  double lat,
  double lng, {
  required DateTime from,
  required DateTime to,
  required DateTime today,
  http.Client? client,
}) async {
  DateTime d(DateTime x) => DateTime(x.year, x.month, x.day);
  final first = d(from).isBefore(d(today)) ? d(today) : d(from);
  final limit = d(today).add(const Duration(days: forecastDays - 1));
  final last = d(to).isAfter(limit) ? limit : d(to);
  if (last.isBefore(first)) return const [];

  String ymd(DateTime x) => '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
  final key = '${lat.toStringAsFixed(2)},${lng.toStringAsFixed(2)},${ymd(first)},${ymd(last)}';
  final hit = _cache[key];
  // Prakiraan diperbarui beberapa kali sehari; 30 menit cukup.
  if (hit != null && DateTime.now().difference(hit.$1) < const Duration(minutes: 30)) return hit.$2;

  final c = client ?? http.Client();
  try {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': lat.toStringAsFixed(4),
      'longitude': lng.toStringAsFixed(4),
      'daily': 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max',
      'timezone': 'Asia/Jakarta',
      'start_date': ymd(first),
      'end_date': ymd(last),
    });
    final r = await c.get(uri).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw http.ClientException('Open-Meteo ${r.statusCode}', uri);
    final daily = (jsonDecode(r.body) as Map<String, dynamic>)['daily'] as Map<String, dynamic>;
    final dates = (daily['time'] as List).cast<String>();
    num? at(String k, int i) => (daily[k] as List?)?[i] as num?;
    final out = [
      for (var i = 0; i < dates.length; i++)
        if (at('weather_code', i) != null)
          DayWeather(
            date: DateTime.parse(dates[i]),
            code: at('weather_code', i)!.toInt(),
            tempMin: at('temperature_2m_min', i)?.toDouble(),
            tempMax: at('temperature_2m_max', i)?.toDouble(),
            rainChance: at('precipitation_probability_max', i)?.round(),
          ),
    ];
    _cache[key] = (DateTime.now(), out);
    return out;
  } finally {
    if (client == null) c.close();
  }
}
