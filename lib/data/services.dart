import 'dart:async';
import 'dart:io' show Socket;
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Foto yang diambil pengguna disimpan di memori selama aplikasi berjalan
/// dan dirujuk dengan kunci `mem:<id>` (foto bawaan memakai nama aset, misalnya "holbung").
class PhotoStore {
  PhotoStore._();
  static final Map<String, Uint8List> _mem = {};
  static int _n = 0;

  static String put(Uint8List bytes) {
    final key = 'mem:${_n++}';
    _mem[key] = bytes;
    return key;
  }

  static Uint8List? get(String key) => _mem[key];
}

/// Alamat Cloudinary dengan ukuran dan format yang pas untuk ditampilkan: lebar [width] piksel,
/// format dan kualitas dipilih otomatis (lebih hemat kuota). Alamat lain dikembalikan apa adanya.
String sizedPhotoUrl(String url, int width) {
  const marker = '/image/upload/';
  if (!url.contains('res.cloudinary.com') || !url.contains(marker)) return url;
  return url.replaceFirst(marker, '${marker}f_auto,q_auto,c_limit,w_$width/');
}

enum PhotoSource { camera, gallery }

/// Buka kamera atau galeri. Mengembalikan kunci foto, atau null kalau dibatalkan.
Future<String?> pickPhoto(PhotoSource source) async {
  final x = await ImagePicker().pickImage(
    source: source == PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1600,
    imageQuality: 85,
  );
  if (x == null) return null;
  return PhotoStore.put(await x.readAsBytes());
}

/// Batas video itinerary: 60 detik dan 40 MB. Di atas 40 MB, Cloudinary paket gratis tidak lagi
/// membuat gambar sampul dari video secara langsung.
const maxVideoSeconds = 60;
const maxVideoBytes = 40 * 1024 * 1024;

/// Video terlalu besar untuk diunggah.
class VideoTooLarge implements Exception {
  const VideoTooLarge(this.bytes);
  final int bytes;
}

/// Rekam atau pilih video. Mengembalikan kunci `vid:<path>`, atau null kalau dibatalkan.
/// Melempar [VideoTooLarge] kalau berkasnya di atas [maxVideoBytes].
Future<String?> pickVideo(PhotoSource source) async {
  final x = await ImagePicker().pickVideo(
    source: source == PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
    maxDuration: const Duration(seconds: maxVideoSeconds),
  );
  if (x == null) return null;
  final size = await x.length();
  if (size > maxVideoBytes) throw VideoTooLarge(size);
  return 'vid:${x.path}';
}

/// Gambar diam dari video Cloudinary (bingkai pertama, JPG), untuk sampul. Null untuk alamat lain.
String? videoThumbUrl(String url) {
  const marker = '/video/upload/';
  if (!url.contains('res.cloudinary.com') || !url.contains(marker)) return null;
  final dot = url.lastIndexOf('.');
  final base = dot > url.lastIndexOf('/') ? url.substring(0, dot) : url;
  return '${base.replaceFirst(marker, '${marker}so_0,w_900,c_limit/')}.jpg';
}

Future<void> shareText(String text, {String? subject}) async {
  await SharePlus.instance.share(ShareParams(text: text, subject: subject));
}

/// Alamat Google Maps untuk mencari tempat atau rute. Kalau titik [lat]/[lng] ada, titik itu yang dipakai
/// (lebih tepat daripada nama tempat).
String mapsUrl(String query, {bool directions = false, double? lat, double? lng}) {
  final q = lat != null && lng != null ? '$lat,$lng' : Uri.encodeComponent(query);
  return directions ? 'https://www.google.com/maps/dir/?api=1&destination=$q' : 'https://www.google.com/maps/search/?api=1&query=$q';
}

/// Buka Google Maps (aplikasi atau browser) untuk mencari tempat atau rute.
/// Buka alamat web di browser atau aplikasinya. False kalau gagal atau alamatnya kosong.
Future<bool> openLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

Future<bool> openMaps(String query, {bool directions = false, double? lat, double? lng}) =>
    launchUrl(Uri.parse(mapsUrl(query, directions: directions, lat: lat, lng: lng)), mode: LaunchMode.externalApplication);

/// Status koneksi perangkat. Dipakai untuk banner offline dan simpan ke server.
///
/// Wi-Fi atau data seluler yang aktif belum tentu berarti internet tersedia, jadi setiap
/// status "ada jaringan" divalidasi dengan membuka koneksi singkat ke server publik.
class Network {
  Network._();
  static final _c = Connectivity();

  // Dua tujuan berbeda supaya satu server yang sedang gangguan tidak dianggap offline.
  static const _probes = [('1.1.1.1', 443), ('8.8.8.8', 53)];

  /// Emit true/false setiap jaringan berubah. Event diproses berurutan.
  static Stream<bool> watch() => _c.onConnectivityChanged.asyncMap(_validated);

  /// Status saat ini (sudah divalidasi).
  static Future<bool> check() async => _validated(await _c.checkConnectivity());

  static Future<bool> _validated(List<ConnectivityResult> r) async {
    if (!r.any((x) => x != ConnectivityResult.none)) return false;
    return _canReachInternet();
  }

  static Future<bool> _canReachInternet() async {
    if (kIsWeb) return true; // dart:io Socket tidak ada di web; aplikasi ini ditujukan untuk Android.
    for (final p in _probes) {
      try {
        final socket = await Socket.connect(p.$1, p.$2, timeout: const Duration(seconds: 3));
        socket.destroy();
        return true;
      } catch (_) {
        // coba tujuan berikutnya
      }
    }
    return false;
  }
}
