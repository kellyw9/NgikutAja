// Layanan gratis tanpa key: Nominatim (cari tempat), OSRM (rute jalan), Open-Meteo (cuaca).
// Memakai klien HTTP tiruan, jadi tidak butuh internet.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/service/geo_api.dart';
import 'package:ngikutaja/features/service/weather_api.dart';
import 'package:ngikutaja/features/travel/travel_mode_page.dart';

void main() {
  group('Nominatim', () {
    test('cari dengan nama kota, kirim User-Agent aplikasi, baca hasil', () async {
      final asked = <Uri>[];
      final client = MockClient((r) async {
        asked.add(r.url);
        expect(r.headers['User-Agent'], geoUserAgent);
        return http.Response(
          jsonEncode([
            {'name': 'Istana Maimun', 'display_name': 'Istana Maimun, Jalan Brigjen Katamso, Medan', 'lat': '3.5752', 'lon': '98.6838'},
          ]),
          200,
        );
      });
      final hits = await searchPlaces('Istana Maimun', city: 'Medan', client: client);
      expect(hits.single.name, 'Istana Maimun');
      expect(hits.single.lat, closeTo(3.5752, 1e-6));
      expect(asked.single.host, 'nominatim.openstreetmap.org');
      expect(asked.single.queryParameters['q'], 'Istana Maimun, Medan');
      expect(asked.single.queryParameters['countrycodes'], 'id');
    });

    test('hasil kosong dengan nama kota: dicari ulang tanpa kota', () async {
      final queries = <String>[];
      final client = MockClient((r) async {
        queries.add(r.url.queryParameters['q']!);
        return http.Response(queries.length == 1 ? '[]' : jsonEncode([{'display_name': 'Bukit Holbung, Samosir', 'lat': '2.5', 'lon': '98.7'}]), 200);
      });
      final hits = await searchPlaces('Bukit Holbung', city: 'Danau Toba', client: client);
      expect(queries, ['Bukit Holbung, Danau Toba', 'Bukit Holbung']);
      expect(hits.single.name, 'Bukit Holbung', reason: 'tanpa field name, nama diambil dari display_name');
    });

    test('kata kunci terlalu pendek tidak dikirim', () async {
      final client = MockClient((r) async => fail('tidak boleh memanggil Nominatim'));
      expect(await searchPlaces('ab', client: client), isEmpty);
    });

    test('server menolak: dilempar sebagai error supaya layar bisa menampilkan pesan', () async {
      final client = MockClient((r) async => http.Response('Too Many Requests', 429));
      expect(searchPlaces('Istana Maimun', client: client), throwsA(isA<http.ClientException>()));
    });
  });

  group('OSRM', () {
    test('jarak dan waktu dibaca, rute yang sama tidak diminta lagi', () async {
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        expect(r.url.host, 'router.project-osrm.org');
        expect(r.url.path, '/route/v1/driving/98.7,2.6;98.71,2.55');
        return http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              {'distance': 8350.4, 'duration': 1102.5},
            ],
          }),
          200,
        );
      });
      final r = await roadRoute(2.6, 98.7, 2.55, 98.71, client: client);
      expect(r!.meters, 8350.4);
      expect(r.minutes, 18);
      await roadRoute(2.6, 98.7, 2.55, 98.71, client: client);
      expect(calls, 1);
    });

    test('tidak ada rute: null', () async {
      final client = MockClient((r) async => http.Response(jsonEncode({'code': 'NoRoute', 'routes': []}), 200));
      expect(await roadRoute(1, 1, 1.5, 1.5, client: client), isNull);
    });

    testWidgets('Travel Mode: setelah check-in, kartu berikutnya memakai rute jalan ke stop baru', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final osrm = <String>[];
      final mock = MockClient((r) async {
        if (r.url.host == 'router.project-osrm.org') {
          osrm.add(r.url.path);
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {'distance': 3098.3, 'duration': 251.3},
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'daily': {'time': <String>[], 'weather_code': <int>[]}}), 200);
      });
      Stop stop(String start, String name, double lat, double lng) =>
          Stop(start: start, end: start, name: name, cat: Category.budaya, lat: lat, lng: lng);
      final trip = Trip(
        id: 'rute',
        title: 'Trip Rute',
        city: 'Medan',
        region: 'Sumatera Utara',
        start: DateTime(2026, 11, 4),
        cover: null,
        plan: [
          [stop('07.30', 'Soto Kesawan', 3.5849748, 98.6802575), stop('09.00', 'Istana Maimun', 3.575232, 98.6838169)],
        ],
      );
      final app = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false, liveApis: true)
        ..onboarded = true
        ..loggedIn = true;
      app.trips.add(trip);
      await http.runWithClient(() async {
        await tester.pumpWidget(
          AppScope(
            state: app,
            child: MaterialApp(theme: buildTheme(), home: TravelModePage(trip: trip)),
          ),
        );
        await tester.pump();
        expect(osrm, isEmpty, reason: 'stop pertama tidak punya stop sebelumnya');

        app.checkIn(trip, 0, 0);
        await tester.pump();
        await tester.pump();
      }, () => mock);
      expect(osrm, ['/route/v1/driving/98.6802575,3.5849748;98.6838169,3.575232']);
      expect(find.text('3,1 km'), findsOneWidget);
      expect(find.text('4 menit'), findsOneWidget);
      expect(find.textContaining('sekitar'), findsNothing);
    });
  });

  group('Open-Meteo', () {
    final today = DateTime(2026, 12, 8);

    test('prakiraan harian dibaca jadi kalimat, ikon, suhu, dan peluang hujan', () async {
      final client = MockClient((r) async {
        expect(r.url.host, 'api.open-meteo.com');
        expect(r.url.queryParameters['start_date'], '2026-12-11');
        expect(r.url.queryParameters['end_date'], '2026-12-12');
        expect(r.url.queryParameters['timezone'], 'Asia/Jakarta');
        return http.Response(
          jsonEncode({
            'daily': {
              'time': ['2026-12-11', '2026-12-12'],
              'weather_code': [61, 2],
              'temperature_2m_max': [29.6, 31.2],
              'temperature_2m_min': [23.1, 23.8],
              'precipitation_probability_max': [80, 20],
            },
          }),
          200,
        );
      });
      final days = await dailyForecast(3.59, 98.67, from: DateTime(2026, 12, 11), to: DateTime(2026, 12, 12), today: today, client: client);
      expect(days.length, 2);
      expect(days.first.label, 'Hujan ringan');
      expect(days.first.icon, 'rainy');
      expect(days.first.tempText, '23 sampai 30°C');
      expect(days.first.rainChance, 80);
      expect(days.last.label, 'Cerah berawan');
    });

    test('tanggal di luar 16 hari ke depan tidak diminta', () async {
      final client = MockClient((r) async => fail('di luar jangkauan prakiraan'));
      final days = await dailyForecast(3.59, 98.67, from: DateTime(2027, 1, 20), to: DateTime(2027, 1, 22), today: today, client: client);
      expect(days, isEmpty);
    });

    test('rentang yang sebagian di luar jangkauan dipotong', () async {
      Uri? asked;
      final client = MockClient((r) async {
        asked = r.url;
        return http.Response(jsonEncode({'daily': {'time': <String>[], 'weather_code': <int>[]}}), 200);
      });
      await dailyForecast(2.6, 98.7, from: DateTime(2026, 12, 20), to: DateTime(2026, 12, 30), today: today, client: client);
      expect(asked!.queryParameters['start_date'], '2026-12-20');
      expect(asked!.queryParameters['end_date'], '2026-12-23', reason: 'hari ini + 15 hari');
    });

    test('kode cuaca WMO', () {
      expect(weatherLabel(0), 'Cerah');
      expect(weatherIcon(0), 'sunny');
      expect(weatherLabel(45), 'Berkabut');
      expect(weatherIcon(95), 'thunderstorm');
      expect(weatherLabel(82), 'Hujan lebat');
      expect(weatherIcon(3), 'cloud');
    });
  });
}
