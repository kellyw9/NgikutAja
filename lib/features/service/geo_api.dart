import 'dart:convert';

import 'package:http/http.dart' as http;

/// Nama klien untuk layanan OpenStreetMap. Kebijakan Nominatim dan OSRM meminta User-Agent yang
/// menjelaskan aplikasinya (tanpa data pribadi pengguna).
const geoUserAgent = 'NgikutAja/1.0 (aplikasi perencana liburan, tugas kuliah)';

/// Hasil pencarian tempat.
class PlaceHit {
  const PlaceHit({required this.name, required this.address, required this.lat, required this.lng});
  final String name;
  final String address;
  final double lat;
  final double lng;
}

/// Cari tempat di Indonesia lewat Nominatim (OpenStreetMap), gratis tanpa key.
/// Dipanggil saat pengguna menekan cari, bukan setiap huruf diketik: kebijakan Nominatim
/// membatasi 1 permintaan per detik dan melarang pencarian otomatis per ketikan.
/// [city] ditambahkan ke kata kunci supaya "Istana Maimun" tidak tertukar dengan tempat di kota lain.
Future<List<PlaceHit>> searchPlaces(String query, {String city = '', http.Client? client}) async {
  final q = query.trim();
  if (q.length < 3) return const [];
  final c = client ?? http.Client();
  try {
    final withCity = city.trim().isNotEmpty && !q.toLowerCase().contains(city.trim().toLowerCase());
    var hits = await _nominatim(c, withCity ? '$q, ${city.trim()}' : q);
    // Nama kota di data trip kadang berbeda dengan di OpenStreetMap: coba lagi tanpa kota.
    if (hits.isEmpty && withCity) hits = await _nominatim(c, q);
    return hits;
  } finally {
    if (client == null) c.close();
  }
}

Future<List<PlaceHit>> _nominatim(http.Client c, String q) async {
  final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
    'q': q,
    'format': 'jsonv2',
    'countrycodes': 'id',
    'limit': '5',
    'accept-language': 'id',
  });
  final r = await c.get(uri, headers: {'User-Agent': geoUserAgent}).timeout(const Duration(seconds: 12));
  if (r.statusCode != 200) throw http.ClientException('Nominatim ${r.statusCode}', uri);
  final list = jsonDecode(r.body) as List;
  return [
    for (final m in list.whereType<Map<String, dynamic>>())
      if (double.tryParse('${m['lat']}') != null && double.tryParse('${m['lon']}') != null)
        PlaceHit(
          name: (m['name'] as String?)?.trim().isNotEmpty == true ? m['name'] as String : '${m['display_name']}'.split(',').first,
          address: '${m['display_name'] ?? ''}',
          lat: double.parse('${m['lat']}'),
          lng: double.parse('${m['lon']}'),
        ),
  ];
}

/// Jarak dan waktu tempuh lewat jalan.
class RoadRoute {
  const RoadRoute({required this.meters, required this.seconds});
  final double meters;
  final double seconds;

  /// Menit, minimal 1. Teksnya dibuat durationText di core/format.dart.
  int get minutes => (seconds / 60).round().clamp(1, 100000);
}

final _routeCache = <String, RoadRoute?>{};

/// Rute jalan dari OSRM (server demo project-osrm.org, profil mobil), gratis tanpa key.
/// Server demo ini untuk pemakaian ringan; hasil disimpan di memori supaya rute yang sama
/// tidak diminta berulang. Null kalau rute tidak ditemukan.
Future<RoadRoute?> roadRoute(double fromLat, double fromLng, double toLat, double toLng, {http.Client? client}) async {
  // Dibulatkan sekitar 100 m: posisi HP yang bergeser sedikit tidak meminta rute baru.
  String r(double v) => v.toStringAsFixed(3);
  final key = '${r(fromLat)},${r(fromLng)};${r(toLat)},${r(toLng)}';
  if (_routeCache.containsKey(key)) return _routeCache[key];
  final c = client ?? http.Client();
  try {
    final uri = Uri.parse('https://router.project-osrm.org/route/v1/driving/$fromLng,$fromLat;$toLng,$toLat?overview=false');
    final res = await c.get(uri, headers: {'User-Agent': geoUserAgent}).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw http.ClientException('OSRM ${res.statusCode}', uri);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final routes = body['routes'];
    RoadRoute? out;
    if (body['code'] == 'Ok' && routes is List && routes.isNotEmpty) {
      final first = routes.first as Map<String, dynamic>;
      out = RoadRoute(meters: (first['distance'] as num).toDouble(), seconds: (first['duration'] as num).toDouble());
    }
    _routeCache[key] = out;
    return out;
  } finally {
    if (client == null) c.close();
  }
}

final _pathCache = <String, List<(double, double)>?>{};

/// Bentuk jalan yang melewati semua titik berurutan (lat, lng), dari OSRM. Untuk garis rute di peta.
/// Null kalau OSRM tidak menemukan rute. Paling banyak 25 titik (batas wajar server demo).
Future<List<(double, double)>?> roadPath(List<(double, double)> points, {http.Client? client}) async {
  if (points.length < 2 || points.length > 25) return null;
  final key = points.map((p) => '${p.$1.toStringAsFixed(4)},${p.$2.toStringAsFixed(4)}').join(';');
  if (_pathCache.containsKey(key)) return _pathCache[key];
  final c = client ?? http.Client();
  try {
    final coords = points.map((p) => '${p.$2},${p.$1}').join(';');
    final uri = Uri.parse('https://router.project-osrm.org/route/v1/driving/$coords?overview=full&geometries=geojson');
    final res = await c.get(uri, headers: {'User-Agent': geoUserAgent}).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw http.ClientException('OSRM ${res.statusCode}', uri);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final routes = body['routes'];
    List<(double, double)>? out;
    if (body['code'] == 'Ok' && routes is List && routes.isNotEmpty) {
      final line = ((routes.first as Map)['geometry'] as Map?)?['coordinates'];
      if (line is List) {
        out = [
          for (final xy in line)
            if (xy is List && xy.length >= 2) ((xy[1] as num).toDouble(), (xy[0] as num).toDouble()),
        ];
      }
    }
    _pathCache[key] = out;
    return out;
  } finally {
    if (client == null) c.close();
  }
}
