import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';

import '../../data/app_state.dart';
import '../../data/places.dart';
import 'tunas_tools.dart';

/// Model Gemini untuk Tunas. Bisa diganti saat build: `--dart-define=GEMINI_MODEL=<nama model>`.
const geminiModel = String.fromEnvironment('GEMINI_MODEL', defaultValue: 'gemini-4-hydrogen');

/// Token debug App Check dari dart_defines.json, didaftarkan sekali di Firebase Console > App Check >
/// Manage debug tokens. Selama APK dibagikan langsung (bukan lewat Play Store), Play Integrity tidak
/// akan lolos, jadi token ini juga dipakai di build rilis. Kosongkan saat rilis ke Play Store.
const _appCheckDebugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');

Future<void>? _appCheckReady;

/// Firebase mewajibkan App Check untuk AI Logic. Dinyalakan saat Tunas pertama kali ditanya, bukan
/// saat aplikasi dibuka: kalau token belum terdaftar, tukar token bisa makan belasan detik dan
/// Firestore ikut menunggu, sehingga feed gagal dimuat.
Future<void> _ensureAppCheck() => _appCheckReady ??= () async {
  final token = _appCheckDebugToken.isEmpty ? null : _appCheckDebugToken;
  final debug = token != null || !kReleaseMode;
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: debug ? AndroidDebugProvider(debugToken: token) : const AndroidPlayIntegrityProvider(),
      providerApple: debug ? AppleDebugProvider(debugToken: token) : const AppleAppAttestProvider(),
    );
  } catch (e) {
    debugPrint('App Check belum aktif: $e');
  }
}();

/// Dikirim kalau Gemini membalas kosong setelah memanggil fungsi.
const _answerNudge =
    'Jawab pertanyaan tadi sekarang berdasarkan data yang sudah kamu terima. Kalau datanya kosong, bilang belum ada di NgikutAja dan sarankan pertanyaan lain.';

/// Batas waktu satu pertanyaan Tunas (aktivasi App Check dan semua putaran ke Gemini).
const tunasTimeout = Duration(seconds: 45);

/// Jalankan [work] paling lama [limit]; lewat batas = [TunasProblem] (gelembung kendala dengan Coba lagi).
Future<T> withTunasTimeout<T>(Future<T> work, {Duration limit = tunasTimeout}) =>
    work.timeout(limit, onTimeout: () => throw const TunasProblem('Tunas kelamaan menjawab. Coba lagi, ya.'));

/// Jawaban Tunas: teks, dan itinerary atau tempat wisata yang disebut (ditampilkan sebagai kartu).
class TunasAnswer {
  const TunasAnswer(this.text, {this.itineraryIds = const [], this.placeIds = const []});
  final String text;
  final List<String> itineraryIds;
  final List<String> placeIds;
}

/// Tunas belum bisa menjawab. [message] siap ditampilkan.
class TunasProblem implements Exception {
  const TunasProblem(this.message);
  final String message;
}

/// Otak chatbot. Diganti otak tiruan di tes.
abstract class TunasBrain {
  Future<TunasAnswer> ask(String question);

  /// Mulai percakapan baru.
  void reset();
}

/// Tunas memakai Gemini lewat Firebase AI Logic, dan membaca data aplikasi lewat pemanggilan fungsi.
class GeminiBrain implements TunasBrain {
  GeminiBrain(this.app) : tools = TunasTools(app);
  final AppState app;
  final TunasTools tools;
  ChatSession? _chat;

  static final _declarations = [
    FunctionDeclaration(
      'cari_itinerary',
      'Mencari itinerary perjalanan yang sudah terbit di NgikutAja. Pakai untuk rekomendasi itinerary.',
      parameters: {
        'kota': Schema.string(description: 'Nama kota atau wilayah, misalnya Medan, Danau Toba, Yogyakarta'),
        'kata_kunci': Schema.string(description: 'Kata kunci tema atau tempat, misalnya kuliner, pantai, sejarah'),
        'maks_hari': Schema.integer(description: 'Jumlah hari paling lama'),
        'maks_budget': Schema.integer(description: 'Estimasi biaya per orang paling banyak, dalam Rupiah'),
      },
      optionalParameters: ['kota', 'kata_kunci', 'maks_hari', 'maks_budget'],
    ),
    FunctionDeclaration(
      'detail_itinerary',
      'Membaca jadwal lengkap satu itinerary per hari (jam, tempat, biaya).',
      parameters: {'id': Schema.string(description: 'Id itinerary dari hasil cari_itinerary')},
    ),
    FunctionDeclaration(
      'cari_tempat_wisata',
      'Mencari tempat wisata di katalog NgikutAja: jam buka dan harga tiket masuk.',
      parameters: {
        'kota': Schema.string(description: 'Nama kota atau wilayah'),
        'kata_kunci': Schema.string(description: 'Nama tempat atau jenisnya, misalnya museum, air terjun'),
      },
      optionalParameters: ['kota', 'kata_kunci'],
    ),
    FunctionDeclaration('trip_saya', 'Membaca trip milik pengguna yang sedang masuk akun: judul, tanggal mulai, status.', parameters: {}),
  ];

  String get _instruction {
    final now = app.clock;
    return 'Kamu Tunas, maskot dan pemandu wisata aplikasi NgikutAja (aplikasi itinerary perjalanan di Indonesia). '
        'Sifatmu ceria, ramah, dan singkat. Jawab dalam bahasa Indonesia santai. Hari ini ${now.day}-${now.month}-${now.year}. '
        'Selalu panggil fungsi untuk membaca data aplikasi sebelum menyebut itinerary, tempat wisata, harga, jam buka, atau trip pengguna. '
        'Jangan mengarang itinerary, tempat, harga, atau jam yang tidak ada di hasil fungsi; kalau tidak ada, bilang terus terang dan sarankan mencari di tab Cari. '
        'Sebut judul itinerary dan nama tempat persis seperti di data. Tulis harga seperti Rp35.000. '
        'Jawaban paling banyak sekitar 120 kata; boleh daftar pendek dengan tanda - di awal baris. '
        'Jangan memakai format markdown seperti **tebal** atau judul #, dan jangan memakai tanda titik tengah atau tanda pisah panjang. '
        'Cara pakai aplikasi: buka postingan itinerary lalu tekan Adopt itinerary dan pilih tanggal; buat itinerary sendiri lewat tombol Create; '
        'tiket tempat wisata dibeli di halaman tempatnya; saat trip berjalan, buka Travel Mode untuk check-in. '
        'Untuk pertanyaan di luar perjalanan dan NgikutAja, jawab singkat lalu ajak kembali membahas perjalanan.';
  }

  ChatSession _session() => _chat ??= FirebaseAI.googleAI()
      .generativeModel(
        model: geminiModel,
        tools: [Tool.functionDeclarations(_declarations)],
        systemInstruction: Content.system(_instruction),
        generationConfig: GenerationConfig(temperature: .6, maxOutputTokens: 700),
      )
      .startChat();

  @override
  void reset() => _chat = null;

  int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

  /// Jalankan satu pemanggilan fungsi dari Gemini, catat itinerary dan tempat yang dibaca.
  Map<String, Object?> _call(FunctionCall c, Set<String> itins, Set<String> places) {
    final a = c.args;
    final Map<String, Object?> result = switch (c.name) {
      'cari_itinerary' => tools.cariItinerary(
        kota: '${a['kota'] ?? ''}',
        kataKunci: '${a['kata_kunci'] ?? ''}',
        maksHari: _int(a['maks_hari']),
        maksBudget: _int(a['maks_budget']),
      ),
      'detail_itinerary' => tools.detailItinerary('${a['id'] ?? ''}'),
      'cari_tempat_wisata' => tools.cariTempatWisata(kota: '${a['kota'] ?? ''}', kataKunci: '${a['kata_kunci'] ?? ''}'),
      'trip_saya' => tools.tripSaya(),
      _ => {'error': 'Fungsi tidak dikenal.'},
    };
    for (final x in [...?(result['itinerary'] as List?), if (result['jadwal'] != null) result]) {
      if (x is Map && x['id'] is String) itins.add(x['id'] as String);
    }
    for (final x in [...?(result['tempat'] as List?)]) {
      if (x is Map && x['id'] is String && x['nama'] is String) places.add(x['id'] as String);
    }
    return result;
  }

  @override
  Future<TunasAnswer> ask(String question) async {
    // App Check web butuh kunci reCAPTCHA yang belum ada, jadi permintaan dari web pasti ditolak.
    if (kIsWeb) throw const TunasProblem('Tunas baru bisa diajak ngobrol di aplikasi NgikutAja di HP.');
    final itins = <String>{}, places = <String>{};
    try {
      final text = await withTunasTimeout(() async {
        // App Check harus aktif sebelum model dibuat: FirebaseAI mengambil layanan App Check saat itu.
        await _ensureAppCheck();
        // Satu sesi untuk seluruh pertanyaan ini: kalau obrolan direset di tengah jalan, jawaban fungsi
        // tidak dikirim ke sesi baru.
        final chat = _session();
        var response = await chat.sendMessage(Content.text(question));
        // Gemini bisa meminta beberapa fungsi berturut-turut sebelum menjawab.
        for (var round = 0; round < 5 && response.functionCalls.isNotEmpty; round++) {
          final replies = [for (final c in response.functionCalls) FunctionResponse(c.name, _call(c, itins, places), id: c.id)];
          response = await chat.sendMessage(Content.functionResponses(replies));
        }
        // Kadang Gemini membalas kosong setelah membaca data (misalnya hasil pencarian kosong): minta sekali lagi.
        if ((response.text ?? '').trim().isEmpty && response.functionCalls.isEmpty) {
          response = await chat.sendMessage(Content.text(_answerNudge));
        }
        return tidyAnswer(response.text ?? '');
      }());
      if (text.isEmpty) throw const TunasProblem('Tunas bingung menjawabnya. Coba tanya dengan kata lain, ya.');
      return TunasAnswer(text, itineraryIds: _mentioned(text, itins, isPlace: false), placeIds: _mentioned(text, places, isPlace: true));
    } on TunasProblem {
      rethrow;
    } on ServiceApiNotEnabled {
      throw const TunasProblem('Tunas belum diaktifkan. Pemilik aplikasi perlu menyalakan AI Logic di Firebase Console.');
    } on QuotaExceeded {
      throw const TunasProblem('Tunas sedang kebanyakan pertanyaan. Coba lagi sebentar lagi, ya.');
    } catch (e) {
      debugPrint('Tunas gagal menjawab: $e');
      final s = '$e'.toLowerCase();
      if (s.contains('app check') || s.contains('app-check') || s.contains('app_check') || s.contains('appcheck')) {
        throw const TunasProblem('Tunas menolak permintaan karena verifikasi aplikasi (App Check) belum lolos. Daftarkan token debug di Firebase Console.');
      }
      throw const TunasProblem('Tunas belum bisa menjawab. Cek koneksi internet, lalu coba lagi.');
    }
  }

  /// Hanya itinerary dan tempat yang benar-benar disebut di jawaban yang dijadikan kartu.
  List<String> _mentioned(String text, Set<String> ids, {required bool isPlace}) {
    final lower = text.toLowerCase();
    return [
      for (final id in ids)
        if (isPlace ? _placeName(id) : _itineraryTitle(id) case final name? when name.isNotEmpty && lower.contains(name.toLowerCase())) id,
    ].take(3).toList();
  }

  String? _itineraryTitle(String id) => app.itineraries.where((x) => x.id == id).firstOrNull?.title;
  String? _placeName(String id) => placeById(id)?.name;
}

/// Rapikan jawaban: buang tanda markdown dan pemisah yang tidak dipakai di teks NgikutAja.
String tidyAnswer(String s) => s
    .replaceAll('**', '')
    .replaceAll('__', '')
    .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
    .replaceAll(RegExp(r'^\s*[*•]\s+', multiLine: true), '- ')
    .replaceAll(' · ', ', ')
    .replaceAll('·', ',')
    .replaceAll(' — ', ', ')
    .replaceAll('—', ', ')
    .trim();
