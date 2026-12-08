import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../data/models.dart';

/// Client id Jamendo (devportal.jamendo.com), diisi saat build:
/// `--dart-define=JAMENDO_CLIENT_ID=<client id>`. Kosong = musik postingan belum aktif.
const jamendoClientId = String.fromEnvironment('JAMENDO_CLIENT_ID');

/// Satu lagu dari katalog Jamendo.
class JamendoTrack {
  const JamendoTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.audio,
    required this.duration,
    this.image = '',
    this.url = '',
    this.license = '',
  });
  final String id;
  final String title;
  final String artist;
  final String audio;

  /// Panjang lagu dalam detik.
  final int duration;
  final String image;
  final String url;
  final String license;

  PostMusic toMusic(int start, int end) =>
      PostMusic(id: id, title: title, artist: artist, audio: audio, image: image, url: url, license: license, start: start, end: end);

  static JamendoTrack? fromJson(Map<String, dynamic> m) {
    final audio = m['audio'];
    if (audio is! String || !audio.startsWith('https://')) return null;
    String t(Object? x) => x is String ? unescapeHtml(x) : '';
    final image = t(m['image']).isNotEmpty ? t(m['image']) : t(m['album_image']);
    return JamendoTrack(
      id: '${m['id'] ?? ''}',
      title: t(m['name']).isEmpty ? 'Tanpa judul' : t(m['name']),
      artist: t(m['artist_name']),
      audio: audio,
      duration: m['duration'] is num ? (m['duration'] as num).toInt() : 0,
      image: image,
      url: t(m['shareurl']),
      license: t(m['license_ccurl']),
    );
  }
}

/// Jamendo mengirim sebagian nama dengan kode HTML (`Bessonn&amp;sa`). Kembalikan ke teks biasa.
String unescapeHtml(String s) {
  if (!s.contains('&')) return s;
  return s
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)))
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}

/// Musik belum bisa dimuat. [message] siap ditampilkan.
class MusicProblem implements Exception {
  const MusicProblem(this.message, {this.notConfigured = false});
  final String message;

  /// Build tanpa client id Jamendo.
  final bool notConfigured;
}

/// Cari lagu di Jamendo. Tanpa kata kunci: lagu terpopuler minggu ini.
Future<List<JamendoTrack>> searchJamendo(String query, {http.Client? client, String clientId = jamendoClientId}) async {
  if (clientId.isEmpty) {
    throw const MusicProblem(
      'Musik postingan belum aktif di build ini. Build aplikasi dengan --dart-define=JAMENDO_CLIENT_ID=<client id dari devportal.jamendo.com>.',
      notConfigured: true,
    );
  }
  final q = query.trim();
  final uri = Uri.https('api.jamendo.com', '/v3.0/tracks/', {
    'client_id': clientId,
    'format': 'json',
    'limit': '30',
    // mp31: 96 kbps bitrate tetap, lebih kecil dan cepat dilompati ke awal bagian lagu.
    'audioformat': 'mp31',
    'imagesize': '200',
    if (q.isEmpty) 'order': 'popularity_week' else 'search': q,
  });
  final c = client ?? http.Client();
  try {
    final r = await c.get(uri).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw MusicProblem('Katalog musik sedang tidak bisa dihubungi (${r.statusCode}). Coba lagi nanti.');
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    final head = body['headers'] as Map<String, dynamic>? ?? const {};
    if (head['status'] != 'success') {
      throw MusicProblem('Katalog musik menolak permintaan: ${head['error_message'] ?? 'tanpa keterangan'}.');
    }
    return [
      for (final x in body['results'] as List? ?? const [])
        if (x is Map<String, dynamic>) ?JamendoTrack.fromJson(x),
    ];
  } on MusicProblem {
    rethrow;
  } catch (_) {
    throw const MusicProblem('Lagu belum bisa dimuat. Cek koneksi internet lalu coba lagi.');
  } finally {
    if (client == null) c.close();
  }
}
