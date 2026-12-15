import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models.dart';

/// Pemberitahuan trip yang dibuat di HP ini (bukan backend), disimpan per akun di SharedPreferences.
/// Jenis ([kindDeleted], [kindNoAccess], [kindRemoved]) hanya sepasti yang diketahui HP:
/// - 'trip_deleted': server memastikan dokumen trip tidak ada (bukan dari cache).
/// - 'trip_no_access': ditolak (permission-denied) atau server tidak lagi mengembalikan trip. Bisa dikeluarkan,
///   keluar dari HP lain, atau trip dihapus: kalimatnya netral.
/// - 'trip_removed' ("X mengeluarkanmu"): tidak dibuat HP karena tidak bisa dipastikan; disiapkan untuk
///   notifikasi dari backend.
/// Tidak ditulis ke users/{uid}/notifications (koleksi itu dibuat backend).
///
/// Id = 'trip_gone_{tripId}_v{version}': kejadian yang sama terdeteksi dua kali (mis. dari salinan offline
/// saat start lalu dari muat ulang) tidak dobel; dikeluarkan lagi setelah diundang ulang (version lain) tetap
/// tercatat.
class TripNotices {
  TripNotices._();

  static const max = 50;

  static String _key(String uid) => 'tripNotices_$uid';

  static const kindDeleted = 'trip_deleted';
  static const kindNoAccess = 'trip_no_access';
  static const kindRemoved = 'trip_removed';

  /// Pemilik trip berganti ("Jadikan pemilik", atau pemilik menghapus akunnya). [kindOwnerLeft]: pemilik
  /// lama sudah bukan anggota (akunnya dihapus atau keluar).
  static const kindOwnerChanged = 'trip_owner_changed';
  static const kindOwnerLeft = 'trip_owner_left';

  static String idFor(String tripId, int version) => 'trip_gone_${tripId}_v$version';

  static String ownerIdFor(String tripId, int version) => 'trip_owner_${tripId}_v$version';

  /// Id trip dari id pemberitahuan pergantian pemilik ([ownerIdFor]). Null untuk jenis lain.
  static String? tripOfOwnerNotice(String id) {
    if (!id.startsWith('trip_owner_')) return null;
    final rest = id.substring('trip_owner_'.length);
    final v = rest.lastIndexOf('_v');
    return v <= 0 ? null : rest.substring(0, v);
  }

  /// [list] dengan pemberitahuan pemilik baru [ownerId] di depan, atau null kalau sudah ada.
  static List<Activity>? addOwnerChange(
    List<Activity> list, {
    required String tripId,
    required int version,
    required String title,
    required String ownerId,
    required String ownerName,
    required bool previousLeft,
    required DateTime at,
  }) {
    final id = ownerIdFor(tripId, version);
    if (list.any((a) => a.id == id)) return null;
    return [
      Activity(id: id, kind: previousLeft ? kindOwnerLeft : kindOwnerChanged, at: at, actorId: ownerId, actorName: ownerName, text: title),
      ...list,
    ].take(max).toList();
  }

  static List<Activity> read(SharedPreferences prefs, String uid) {
    final raw = prefs.getString(_key(uid));
    if (raw == null) return [];
    try {
      return [
        for (final x in jsonDecode(raw) as List)
          Activity(
            id: x['id'] as String,
            kind: x['kind'] as String,
            at: DateTime.fromMillisecondsSinceEpoch((x['at'] as num).toInt()),
            actorId: x['actorId'] as String? ?? '',
            actorName: x['actorName'] as String? ?? '',
            text: x['title'] as String? ?? '',
            read: x['read'] == true,
          ),
      ];
    } catch (e) {
      debugPrint('Pemberitahuan trip di HP rusak, diabaikan: $e');
      return [];
    }
  }

  static Future<void> write(SharedPreferences prefs, String uid, List<Activity> list) => prefs.setString(
    _key(uid),
    jsonEncode([
      for (final a in list.take(max))
        {'id': a.id, 'kind': a.kind, 'at': a.at.millisecondsSinceEpoch, 'actorId': a.actorId, 'actorName': a.actorName, 'title': a.text, 'read': a.read},
    ]),
  );

  /// [list] dengan pemberitahuan baru di depan, atau null kalau id-nya sudah ada (tidak dobel).
  static List<Activity>? add(
    List<Activity> list, {
    required String tripId,
    required int version,
    required String title,
    required String kind,
    required String ownerId,
    required String ownerName,
    required DateTime at,
  }) {
    final id = idFor(tripId, version);
    if (list.any((a) => a.id == id)) return null;
    return [
      Activity(id: id, kind: kind, at: at, actorId: ownerId, actorName: ownerName, text: title),
      ...list,
    ].take(max).toList();
  }
}
