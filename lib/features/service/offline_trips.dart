import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models.dart';

/// Salinan trip yang ditandai "Simpan untuk offline", disimpan di HP per akun.
/// Firestore punya cache sendiri, tapi cache itu bisa dibersihkan sistem kapan saja;
/// salinan ini memastikan trip yang dipilih tetap bisa dibuka tanpa sinyal.
class OfflineTrips {
  OfflineTrips._();

  /// Ukuran salinan tiap trip dalam byte, untuk halaman Data offline dan Pengaturan.
  static final Map<String, int> bytes = {};

  static String _key(String uid) => 'offlineTrips_$uid';

  /// Isi salinan: id trip -> data trip dengan format yang sama seperti dokumen Firestore.
  static Map<String, Map<String, dynamic>> read(SharedPreferences prefs, String uid) {
    final raw = prefs.getString(_key(uid));
    if (raw == null) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final out = {for (final e in m.entries) e.key: Map<String, dynamic>.from(e.value as Map)};
      bytes
        ..clear()
        ..addAll({for (final e in out.entries) e.key: utf8.encode(jsonEncode(e.value)).length});
      return out;
    } catch (e) {
      debugPrint('Salinan offline rusak, diabaikan: $e');
      return {};
    }
  }

  /// Hapus salinan milik [uid] dari HP (dipakai saat akun dihapus), juga daftar trip orang lain yang terakhir
  /// terlihat (TripStore, untuk pemberitahuan trip dihapus pemiliknya).
  static Future<void> forget(String uid) async {
    bytes.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(uid));
      await prefs.remove('tripSeen_$uid');
    } catch (e) {
      debugPrint('Gagal menghapus salinan offline: $e');
    }
  }

  static Future<void> write(SharedPreferences prefs, String uid, Map<String, Map<String, dynamic>> trips) async {
    bytes
      ..clear()
      ..addAll({for (final e in trips.entries) e.key: utf8.encode(jsonEncode(e.value)).length});
    if (trips.isEmpty) {
      await prefs.remove(_key(uid));
    } else {
      await prefs.setString(_key(uid), jsonEncode(trips));
    }
  }
}

/// "840 KB", "1,4 MB".
String sizeLabel(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// Ukuran salinan offline sebuah trip. Null kalau belum tersimpan di HP ini.
String? offlineSizeOf(Trip t) {
  final b = OfflineTrips.bytes[t.id];
  return b == null ? null : sizeLabel(b);
}
