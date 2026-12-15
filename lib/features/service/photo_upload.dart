import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../data/app_state.dart';
import '../../data/services.dart' show PhotoStore;
import 'payment_api.dart' show paymentApi;

/// Unggah foto pilihan pengguna ke Cloudinary, lalu ganti kuncinya (`mem:`) dengan alamat foto.
///
/// Tanpa ini, foto disimpan sebagai base64 di dalam dokumen Firestore (maksimal 1 MB per dokumen,
/// foto di atas 400 KB tidak ikut), dan foto kenangan, struk, serta jurnal hanya tersimpan selama
/// aplikasi terbuka. Tanda tangan unggahan dibuat backend (`/api/upload-sign`), jadi API Secret
/// Cloudinary tidak ada di aplikasi. Kalau backend belum mengatur Cloudinary (balasan 501),
/// pengunggah berhenti dan cara lama tetap dipakai.
class PhotoUploader {
  PhotoUploader({this.api = paymentApi, Future<String?> Function()? idToken, this.client, DateTime Function()? now})
    : _idToken = idToken ?? (() async => FirebaseAuth.instance.currentUser?.getIdToken()),
      _now = now ?? DateTime.now;

  final String api;
  final http.Client? client;
  final Future<String?> Function() _idToken;
  final DateTime Function() _now;

  /// Unggahan yang sedang atau sudah berjalan, per kunci foto.
  final _jobs = <String, Future<String?>>{};
  final _failedAt = <String, DateTime>{};
  bool _disabled = false;

  bool get enabled => api.isNotEmpty && !_disabled;

  /// Pengunggah yang sedang aktif. Masuk akun lagi melepas yang lama, supaya foto tidak terunggah dua kali.
  static (AppState, VoidCallback)? _active;

  /// Pantau AppState: setiap foto baru di draft, itinerary, atau trip diunggah di latar belakang.
  void connect(AppState app) {
    final prev = _active;
    if (prev != null) prev.$1.removeListener(prev.$2);
    _active = null;
    if (api.isEmpty) return;
    app.onPreparePhotos = (it) => uploadAll(app, app.pendingPhotoKeys(it));
    // Foto profil (Edit profil): ditunggu, supaya alamatnya bisa disimpan di profil.
    app.onUploadPhoto = upload;
    // Foto dan pesan suara di chat.
    app.onUploadMedia = (bytes, kind) =>
        kind == 'audio' ? uploadBytes(bytes, resource: 'video', filename: 'suara.m4a') : uploadBytes(bytes);
    void listener() => scan(app);
    app.addListener(listener);
    _active = (app, listener);
    scan(app);
  }

  /// Mulai mengunggah foto yang belum diunggah. Tidak menunggu.
  void scan(AppState app) {
    if (!enabled) return;
    for (final key in app.pendingPhotoKeys()) {
      if (_jobs.containsKey(key)) continue;
      final failed = _failedAt[key];
      // Gagal (misalnya offline): dicoba lagi paling cepat semenit kemudian.
      if (failed != null && _now().difference(failed) < const Duration(minutes: 1)) continue;
      upload(key).then((url) {
        if (url != null) app.replacePhotoKey(key, url);
      });
    }
  }

  /// Unggah beberapa foto lalu ganti kuncinya. Dipakai sebelum publish.
  Future<void> uploadAll(AppState app, Iterable<String> keys) async {
    if (!enabled) return;
    await Future.wait([
      for (final key in keys)
        upload(key).then((url) {
          if (url != null) app.replacePhotoKey(key, url);
        }),
    ]);
  }

  /// Alamat foto (atau video, kunci `vid:`) di Cloudinary, atau null kalau gagal atau Cloudinary belum diatur.
  Future<String?> upload(String key) {
    if (!enabled || !(key.startsWith('mem:') || key.startsWith('vid:'))) return Future.value(null);
    return _jobs.putIfAbsent(key, () async {
      final url = await _upload(key);
      if (url == null) {
        _jobs.remove(key);
        _failedAt[key] = _now();
      }
      return url;
    });
  }

  Future<String?> _upload(String key) async {
    if (key.startsWith('vid:')) {
      final path = key.substring(4);
      // Video dikirim langsung dari berkasnya, tidak dibaca utuh ke memori.
      return _send(resource: 'video', timeout: const Duration(minutes: 5), file: () => http.MultipartFile.fromPath('file', path));
    }
    final bytes = PhotoStore.get(key);
    if (bytes == null) return null;
    return uploadBytes(bytes);
  }

  /// Unggah berkas ke Cloudinary. [resource] 'image' untuk foto, 'video' untuk video dan suara
  /// (Cloudinary menyimpan audio di jenis video). Mengembalikan alamat berkas, atau null.
  Future<String?> uploadBytes(Uint8List bytes, {String resource = 'image', String filename = 'foto.jpg'}) =>
      _send(resource: resource, file: () async => http.MultipartFile.fromBytes('file', bytes, filename: filename));

  Future<String?> _send({
    required String resource,
    required Future<http.MultipartFile> Function() file,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    if (!enabled) return null;
    final c = client ?? http.Client();
    try {
      final token = await _idToken();
      if (token == null) {
        debugPrint('Unggah $resource ditunda: belum masuk akun.');
        return null;
      }
      final sign = await c
          .post(Uri.parse('$api/api/upload-sign'), headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 15));
      if (sign.statusCode == 501) {
        _disabled = true;
        debugPrint('Cloudinary belum diatur di backend: foto tetap disimpan di dokumen Firestore.');
        return null;
      }
      if (sign.statusCode != 200) {
        debugPrint('Tanda tangan unggah ditolak: ${sign.statusCode}');
        return null;
      }
      final t = jsonDecode(sign.body) as Map<String, dynamic>;
      final req = http.MultipartRequest('POST', Uri.parse('https://api.cloudinary.com/v1_1/${t['cloudName']}/$resource/upload'))
        ..fields.addAll({
          'api_key': '${t['apiKey']}',
          'timestamp': '${t['timestamp']}',
          'signature': '${t['signature']}',
          'folder': '${t['folder']}',
        })
        ..files.add(await file());
      final res = await c.send(req).timeout(timeout);
      final body = await res.stream.bytesToString();
      if (res.statusCode != 200) {
        debugPrint('Unggah $resource gagal: ${res.statusCode} $body');
        return null;
      }
      final url = (jsonDecode(body) as Map<String, dynamic>)['secure_url'];
      return url is String && url.startsWith('https://') ? url : null;
    } catch (e) {
      debugPrint('Unggah $resource gagal: $e');
      return null;
    } finally {
      if (client == null) c.close();
    }
  }
}
