import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter/foundation.dart' show VoidCallback, debugPrint;

import '../../core/format.dart' show monthsShort;
import '../../data/app_state.dart';
import '../../data/models.dart';
import 'data_service.dart' show isPermissionDenied;

typedef _Json = Map<String, dynamic>;

/// Undangan trip bersama di invites/{tripId}_{toUid} (lihat [TripInvite]).
///
/// MASA TRANSISI: rules invites/ dan izin bergabung di trips/ belum tentu terpasang di server.
/// Ditolak (permission-denied) = fitur belum aktif: kirim kembali ke cara sementara (anggota "Diundang"
/// di legacyMembers), pantauan dianggap kosong tanpa pesan di layar.
class InviteService {
  InviteService(this.uid, {fs.FirebaseFirestore? db}) : _db = db ?? fs.FirebaseFirestore.instance;
  final String uid;
  final fs.FirebaseFirestore _db;

  static StreamSubscription<Object?>? _incoming;
  static final Map<String, StreamSubscription<Object?>> _outgoing = {};
  static final Set<String> _reloading = {};
  static AppState? _app;
  static VoidCallback? _listener;

  fs.CollectionReference<_Json> get _invites => _db.collection('invites');

  void connect(AppState app) {
    // Setelah keluar akun (atau jadi tamu) hook lama tidak menulis apa pun.
    const out = 'Masuk dulu untuk mengatur undangan trip.';
    app
      ..onSendInvite = ((i) => app.writesAs(uid) ? send(i) : Future.error(StateError(out)))
      ..onCancelInvite = ((i) => app.writesAs(uid) ? _invites.doc(i.id).delete().timeout(const Duration(seconds: 15)) : Future.error(StateError(out)))
      ..onAnswerTripInvite = ((i, accept) async => !app.writesAs(uid) ? out : accept ? acceptInvite(app, i) : declineInvite(i))
      ..onMemberRemoved = ((t, m) {
        if (!app.writesAs(uid)) return;
        _invites
            .doc(TripInvite.docId(t.id, m.uid!))
            .delete()
            .catchError((Object e) => debugPrint('Undangan anggota yang dikeluarkan tidak dihapus: $e'));
      });
  }

  /// Tulis undangan pending. Mengundang ulang orang yang pernah menolak menimpa dokumen yang sama.
  /// False = invites/ belum aktif di server (permission-denied). Error lain dilempar.
  Future<bool> send(TripInvite i) async {
    try {
      await _invites.doc(i.id).set(inviteDoc(i)).timeout(const Duration(seconds: 15));
      return true;
    } catch (e) {
      if (isPermissionDenied(e)) return false;
      rethrow;
    }
  }

  /// Penerima: undangan menunggu untuk akun ini. Ditolak = dianggap kosong.
  void watchIncoming(AppState app) {
    _incoming?.cancel();
    _incoming = _invites.where('toUid', isEqualTo: uid).where('status', isEqualTo: 'pending').snapshots().listen(
      (snap) {
        final list = [for (final d in snap.docs) inviteFrom(d.data())]
          ..sort((a, b) => (b.createdAt ?? DateTime(9999)).compareTo(a.createdAt ?? DateTime(9999)));
        app.applyIncomingInvites(uid, list);
      },
      onError: (Object e) {
        debugPrint('Undangan masuk belum bisa dimuat: $e');
        app.applyIncomingInvites(uid, const []);
      },
    );
  }

  /// Pemilik: pantau undangan tiap trip milik akun ini (tripId == X, fromUid == uid), mengikuti
  /// daftar trip di AppState. Undangan yang BERUBAH jadi 'accepted' sejak pemantauan dimulai: trip dimuat
  /// ulang sekali per undangan supaya anggota baru dan version terbaru. Yang sudah accepted di snapshot
  /// pertama tidak memicu muat ulang (TripStore sudah memuat trip dari server).
  void watchOwned(AppState app) {
    _stopOwned();
    void sync() {
      if (app.uid != uid || !app.loggedIn) return _cancelOutgoing();
      final ids = {for (final t in app.trips) if (t.ownerId == uid) t.id};
      for (final id in _outgoing.keys.where((k) => !ids.contains(k)).toList()) {
        _outgoing.remove(id)?.cancel();
      }
      for (final id in ids.where((k) => !_outgoing.containsKey(k)).toList()) {
        _outgoing[id] = _watchTrip(app, id);
      }
    }

    _app = app;
    app.addListener(_listener = sync);
    sync();
  }

  StreamSubscription<Object?> _watchTrip(AppState app, String tripId) {
    // Id undangan accepted yang sudah diproses (accepted di snapshot sebelumnya). Null = snapshot pertama
    // belum datang. Diundang ulang lalu menerima lagi (accepted -> pending -> accepted) diproses lagi.
    Set<String>? handled;
    return _invites.where('tripId', isEqualTo: tripId).where('fromUid', isEqualTo: uid).snapshots().listen(
        (snap) {
          final list = [for (final d in snap.docs) inviteFrom(d.data())];
          app.applyTripInvites(uid, tripId, list);
          final accepted = {for (final i in list) if (i.status == 'accepted') i.id};
          final seen = handled;
          handled = accepted;
          if (seen == null || accepted.difference(seen).isEmpty) return;
          final t = app.trips.where((x) => x.id == tripId).firstOrNull;
          if (t != null && _reloading.add(tripId)) {
            app.reloadTrip(t).catchError((Object e) => debugPrint('Gagal memuat ulang trip $tripId: $e')).whenComplete(() => _reloading.remove(tripId));
          }
        },
        onError: (Object e) {
          debugPrint('Undangan trip $tripId belum bisa dimuat: $e');
          app.applyTripInvites(uid, tripId, const []);
        },
      );
  }

  static void _cancelOutgoing() {
    for (final s in _outgoing.values) {
      s.cancel();
    }
    _outgoing.clear();
  }

  static void _stopOwned() {
    final l = _listener;
    if (l != null) _app?.removeListener(l);
    _listener = null;
    _app = null;
    _cancelOutgoing();
  }

  /// Berhenti memantau (ganti akun, tes).
  static void stop() {
    _incoming?.cancel();
    _incoming = null;
    _stopOwned();
  }

  /// Terima undangan: SATU batch tanpa membaca trip (penerima belum anggota, jadi belum boleh membacanya):
  /// tambah diri sendiri ke trips/{id} (memberIds, `roles.<uid>`, `memberInfo.<uid>`, version +1) dan tandai
  /// undangan 'accepted'. Berhasil: trip dimuat ke Trip Saya. Null = berhasil; selain itu pesan untuk pengguna.
  Future<String?> acceptInvite(AppState app, TripInvite i) async {
    final TripInvite fresh;
    try {
      final snap = await _invites.doc(i.id).get().timeout(const Duration(seconds: 15));
      final m = snap.data();
      if (m == null || m['status'] != 'pending') return 'Undangan ini sudah dibatalkan pemilik atau sudah dijawab.';
      fresh = inviteFrom(m);
    } catch (e) {
      debugPrint('Gagal membaca undangan ${i.id}: $e');
      return _reason(e);
    }
    try {
      await joinBatch(fresh, app.me).commit().timeout(const Duration(seconds: 15));
    } catch (e) {
      debugPrint('Gagal bergabung ke trip ${i.tripId}: $e');
      if (e is fs.FirebaseException && e.code == 'not-found') return 'Trip ini sudah dihapus pemiliknya.';
      if (isPermissionDenied(e)) {
        return 'Belum bisa bergabung. Trip mungkin sudah penuh (maksimal $maxTripMembers orang), undangan sudah dibatalkan, '
            'atau fitur bergabung lewat undangan belum aktif.';
      }
      return _reason(e);
    }
    try {
      await app.onFetchTrip?.call(fresh.tripId);
    } catch (e) {
      debugPrint('Trip ${fresh.tripId} belum bisa dimuat: $e');
    }
    return null;
  }

  /// Batch bergabung (lihat [acceptInvite]). Peran hanya editor atau viewer.
  fs.WriteBatch joinBatch(TripInvite i, Creator me) {
    final now = DateTime.now();
    return _db.batch()
      ..update(_db.collection('trips').doc(i.tripId), {
        'memberIds': fs.FieldValue.arrayUnion([uid]),
        'roles.$uid': i.role == MemberRole.editor ? MemberRole.editor.name : MemberRole.viewer.name,
        'memberInfo.$uid': {'name': me.name, 'handle': me.handle, 'tint': me.tint, 'joined': '${now.day} ${monthsShort[now.month - 1]} ${now.year}'},
        'version': fs.FieldValue.increment(1),
        'updatedAt': fs.FieldValue.serverTimestamp(),
      })
      ..update(_invites.doc(i.id), {'status': 'accepted', 'answeredAt': fs.FieldValue.serverTimestamp()});
  }

  /// Tolak undangan. Null = berhasil; selain itu pesan untuk pengguna.
  Future<String?> declineInvite(TripInvite i) async {
    try {
      await _invites.doc(i.id).update({'status': 'declined', 'answeredAt': fs.FieldValue.serverTimestamp()}).timeout(const Duration(seconds: 15));
      return null;
    } catch (e) {
      debugPrint('Gagal menolak undangan ${i.id}: $e');
      if (e is fs.FirebaseException && e.code == 'not-found') return 'Undangan ini sudah dibatalkan pemilik.';
      return _reason(e);
    }
  }

  String _reason(Object e) {
    if (e is TimeoutException) return 'Server tidak menjawab. Cek koneksi lalu coba lagi.';
    if (isPermissionDenied(e)) return 'Fitur undangan belum aktif. Coba lagi nanti.';
    return 'Undangan belum bisa dijawab. Coba lagi.';
  }
}

/// Isi dokumen undangan baru (status pending, createdAt jam server).
Map<String, dynamic> inviteDoc(TripInvite i) => {
  'tripId': i.tripId,
  'tripTitle': i.tripTitle,
  'fromUid': i.fromUid,
  'fromName': i.fromName,
  'toUid': i.toUid,
  'toName': i.toName,
  'toHandle': i.toHandle,
  'toTint': i.toTint,
  'role': i.role.name,
  'status': 'pending',
  'createdAt': fs.FieldValue.serverTimestamp(),
};

TripInvite inviteFrom(Map<String, dynamic> m) => TripInvite(
  tripId: m['tripId'] as String? ?? '',
  tripTitle: m['tripTitle'] as String? ?? 'Trip',
  fromUid: m['fromUid'] as String? ?? '',
  fromName: m['fromName'] as String? ?? 'Pengguna',
  toUid: m['toUid'] as String? ?? '',
  toName: m['toName'] as String? ?? 'Anggota',
  toHandle: m['toHandle'] as String? ?? '',
  toTint: (m['toTint'] as num?)?.toInt() ?? 0,
  role: m['role'] == MemberRole.editor.name ? MemberRole.editor : MemberRole.viewer,
  status: m['status'] as String? ?? 'pending',
  createdAt: (m['createdAt'] as fs.Timestamp?)?.toDate(),
);
