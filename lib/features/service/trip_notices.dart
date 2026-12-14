import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models.dart';

/// Pemberitahuan trip yang dibuat di HP ini (bukan backend), disimpan per akun di SharedPreferences:
/// akun ini dikeluarkan dari trip ('trip_removed') atau tripnya dihapus pemiliknya ('trip_deleted').
/// Tidak ditulis ke users/{uid}/notifications (koleksi itu dibuat backend).
///
/// Id = 'trip_gone_{tripId}_v{version}': kejadian yang sama terdeteksi dua kali (mis. dari salinan offline
/// saat start lalu dari muat ulang) tidak dobel; dikeluarkan lagi setelah diundang ulang (version lain) tetap
/// tercatat.
class TripNotices {
  TripNotices._();

  static const max = 50;

  static String _key(String uid) => 'tripNotices_$uid';

  static String idFor(String tripId, int version) => 'trip_gone_${tripId}_v$version';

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
    required bool deleted,
    required String ownerId,
    required String ownerName,
    required DateTime at,
  }) {
    final id = idFor(tripId, version);
    if (list.any((a) => a.id == id)) return null;
    return [
      Activity(id: id, kind: deleted ? 'trip_deleted' : 'trip_removed', at: at, actorId: ownerId, actorName: ownerName, text: title),
      ...list,
    ].take(max).toList();
  }
}
