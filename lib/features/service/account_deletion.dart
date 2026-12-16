import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter/foundation.dart' show debugPrint;

import '../../core/profile_rules.dart' show usernameKey, validateUsername;
import 'data_service.dart' show isPermissionDenied;
import 'friend_service.dart' show phoneKey, normalizePhone;

/// Gagal saat menghapus akun. [message] siap ditampilkan; [canceled] = pengguna membatalkan login ulang.
class DeletionFailure implements Exception {
  const DeletionFailure(this.message, {this.canceled = false});
  final String message;
  final bool canceled;

  @override
  String toString() => message;
}

/// Cara masuk akun ini, untuk login ulang sebelum menghapus akun.
enum ReauthMethod { password, google }

/// Akun Firebase Auth yang dihapus. Implementasi Firebase ada di auth_service.dart; tes memakai tiruan.
abstract class DeletionAuth {
  String? get uid;
  String get email;

  /// Null = cara masuk tidak dikenal (login ulang dilewati; Firebase yang memutuskan).
  ReauthMethod? get method;

  /// Login ulang. Melempar [DeletionFailure] dengan pesan jelas (password salah, dibatalkan, offline).
  Future<void> reauthenticate({String? password});

  /// Hapus akun Auth. Melempar [DeletionFailure].
  Future<void> deleteUser();

  /// Keluar dari Firebase dan Google (setelah akun dihapus, atau Batal pada akun baru).
  Future<void> signOut();
}

/// Ringkasan pembersihan: trip yang dipindahkan ke anggota lain, dan bagian yang tidak bisa dihapus dari aplikasi.
class DeletionReport {
  final List<({String tripId, String title, String to, String toName})> transferred = [];
  final List<String> deletedTrips = [];
  final List<String> skipped = [];
}

typedef _Json = Map<String, dynamic>;

/// Bersihkan data akun [uid] di Firestore sebelum akun Auth dihapus. Setiap langkah bisa diulang
/// (idempoten): kalau terputus, "Lanjutkan hapus akun" menjalankan ulang dari awal tanpa merusak apa pun.
///
/// 1. Tanda dihapus: profiles/{uid} TIDAK dihapus, diganti {name, bio: '', deleted: true} (tanpa username dan
///    foto), handles/{username} dilepas, users/{uid}.deleting = true. Rules menolak follow, permintaan teman,
///    chat, dan undangan ke akun ini.
/// 1b. Itinerary milik akun ini: salinan username (creatorHandle) dihapus dan diberi tanda creatorDeleted,
///    supaya username lama (yang bisa dipakai akun baru) tidak tampil lagi, juga bagi tamu.
/// 2. Trip: trip bersama milik akun ini pindah ke editor yang paling lama bergabung (urutan memberIds),
///    kalau tidak ada ke anggota yang paling lama bergabung; akun ini keluar dalam tulisan yang sama.
///    Trip pribadi dihapus beserta split budget dan centang packing. Trip orang lain: keluar.
/// 3. Data sosial yang ditulis akun ini: following (dan entri pengikut di akun yang diikuti), pertemanan,
///    permintaan teman, undangan, cerita, presence, phoneIndex.
/// 4. Data privat users/{uid} (draft, trip lama, wishlist, notifikasi) lalu users/{uid} sendiri (berisi token push).
///
/// Itinerary yang dipublish, komentar, dan ulasan TIDAK dihapus (itinerary tetap bisa dilihat dan diadopsi).
/// Komentar dan ulasan hanya menyimpan nama. Salinan username di dokumen yang ditulis akun lain tidak bisa
/// diubah dari aplikasi (rules): users/{x}/following/{uid}, kredit basedOn di itinerary orang lain, dan
/// origin.creatorHandle di trip (origin tidak bisa diubah setelah terisi). Tampilan menyembunyikannya lewat
/// tanda dihapus di profiles/{uid} (lihat shownHandle di profile_directory.dart).
class AccountDeletion {
  AccountDeletion(this.uid, {fs.FirebaseFirestore? db, this.fallbackName = 'Pengguna'}) : _db = db ?? fs.FirebaseFirestore.instance;

  final String uid;
  final fs.FirebaseFirestore _db;

  /// Nama untuk profil tanda dihapus kalau profil dan users/{uid} sudah tidak punya nama.
  final String fallbackName;

  fs.DocumentReference<_Json> get _user => _db.collection('users').doc(uid);
  fs.DocumentReference<_Json> get _profile => _db.collection('profiles').doc(uid);

  /// Jalankan semua langkah. Gagal di langkah 1 atau 2 (mis. offline) melempar error; akun Auth jangan dihapus.
  Future<DeletionReport> run() async {
    final report = DeletionReport();
    // Nomor HP dibaca sebelum users/{uid} diubah (kunci phoneIndex dihitung dari nomor itu).
    final phone = await _phone();
    await markDeleted();
    await _optional('username di itinerary', report, _itineraries);
    await _trips(report);
    await _optional('pertemanan dan pesan', report, _social);
    await _optional('undangan trip', report, _invites);
    await _optional('cerita', report, _stories);
    await _optional('status aktif dan nomor HP', report, () => _presenceAndPhone(phone));
    await _optional('data privat', report, _private);
    return report;
  }

  /// Langkah 1. Bisa diulang: profil yang sudah bertanda tetap bertanda.
  Future<void> markDeleted() => _db.runTransaction((tx) async {
    final u = await tx.get(_user);
    final p = await tx.get(_profile);
    final handles = {
      for (final h in [u.data()?['handle'], p.data()?['handle']])
        if (h is String && validateUsername(usernameKey(h)) == null) usernameKey(h),
    };
    final claims = [for (final k in handles) await tx.get(_db.collection('handles').doc(k))];
    final name = [p.data()?['name'], u.data()?['name']].whereType<String>().where((n) => n.trim().isNotEmpty).firstOrNull ?? fallbackName;
    // Username dilepas dari users/{uid} dulu (rules handles: klaim hanya boleh dihapus kalau users.handle sudah lain).
    tx.set(_user, {'deleting': true, 'handle': fs.FieldValue.delete()}, fs.SetOptions(merge: true));
    for (final c in claims) {
      if (c.exists && c.data()?['uid'] == uid) tx.delete(c.reference);
    }
    tx.set(_profile, {'name': name, 'bio': '', 'deleted': true, 'deletedAt': fs.FieldValue.serverTimestamp()});
  });

  Future<String?> _phone() async {
    try {
      return (await _user.get()).data()?['phone'] as String?;
    } catch (e) {
      debugPrint('Nomor HP akun tidak terbaca: $e');
      return null;
    }
  }

  /// Bagian yang gagal karena izin dicatat di [DeletionReport.skipped]; gagal lainnya (offline) dilempar.
  Future<void> _optional(String what, DeletionReport report, Future<void> Function() job) async {
    try {
      await job();
    } catch (e) {
      if (!isPermissionDenied(e)) rethrow;
      debugPrint('Hapus akun: $what dilewati: $e');
      report.skipped.add(what);
    }
  }

  Future<void> _deleteAll(Iterable<fs.DocumentReference<_Json>> refs) async {
    final list = refs.toList();
    for (var i = 0; i < list.length; i += 400) {
      final batch = _db.batch();
      for (final r in list.skip(i).take(400)) {
        batch.delete(r);
      }
      await batch.commit();
    }
  }

  Future<List<fs.QueryDocumentSnapshot<_Json>>> _docs(fs.Query<_Json> q) async => (await q.get()).docs;

  // ---------------------------------------------------------------- ITINERARY

  /// Langkah 1b. Hanya creatorHandle dan creatorDeleted; angka gabungan tidak disentuh (rules countersValid).
  Future<void> _itineraries() async {
    final mine = await _docs(_db.collection('itineraries').where('creatorId', isEqualTo: uid));
    final list = [for (final d in mine) if (d.data().containsKey('creatorHandle') || d.data()['creatorDeleted'] != true) d.reference];
    for (var i = 0; i < list.length; i += 400) {
      final batch = _db.batch();
      for (final r in list.skip(i).take(400)) {
        batch.update(r, {'creatorHandle': fs.FieldValue.delete(), 'creatorDeleted': true});
      }
      await batch.commit();
    }
  }

  // ---------------------------------------------------------------- TRIP

  /// Anggota yang menerima kepemilikan: editor yang paling lama bergabung (urutan memberIds = urutan
  /// bergabung), kalau tidak ada anggota yang paling lama bergabung. Null = tidak ada anggota lain.
  static String? successor(List<String> memberIds, Map<String, dynamic> roles, String owner) {
    final others = memberIds.where((m) => m != owner).toList();
    return others.where((m) => roles[m] == 'editor').firstOrNull ?? others.firstOrNull;
  }

  Future<void> _trips(DeletionReport report) async {
    final trips = await _docs(_db.collection('trips').where('memberIds', arrayContains: uid));
    for (final d in trips) {
      final ref = d.reference;
      // Centang sendiri dihapus selagi masih anggota (sesudahnya rules menolak).
      await ref.collection('packChecks').doc(uid).delete().catchError((Object e) => debugPrint('Centang packing ${d.id} tidak dihapus: $e'));
      final m = d.data();
      final title = m['title'] as String? ?? '';
      if (m['ownerId'] != uid) {
        await ref.update({
          'memberIds': fs.FieldValue.arrayRemove([uid]),
          'roles.$uid': fs.FieldValue.delete(),
          'memberInfo.$uid': fs.FieldValue.delete(),
          'version': fs.FieldValue.increment(1),
          'updatedAt': fs.FieldValue.serverTimestamp(),
        });
        continue;
      }
      final moved = await _transfer(ref);
      if (moved != null) {
        report.transferred.add((tripId: d.id, title: title, to: moved.$1, toName: moved.$2));
        continue;
      }
      // Trip pribadi: split budget dulu (rules membaca keanggotaan dari dokumen trip), lalu tripnya.
      for (final sub in ['expenses', 'settlements', 'guests', 'splitMeta']) {
        await _deleteAll((await _docs(ref.collection(sub))).map((x) => x.reference));
      }
      await ref.delete();
      report.deletedTrips.add(title);
    }
    // Folder trip lama users/{uid}/trips (masa transisi).
    await _deleteAll((await _docs(_user.collection('trips'))).map((x) => x.reference));
  }

  /// Pindahkan trip milik akun ini ke [successor] dan keluarkan akun ini, dalam satu transaksi dengan cek
  /// version. Hasil: (uid, nama) pemilik baru, atau null kalau tidak ada anggota lain.
  Future<(String, String)?> _transfer(fs.DocumentReference<_Json> ref) => _db.runTransaction((tx) async {
    final snap = await tx.get(ref);
    final m = snap.data();
    if (m == null || m['ownerId'] != uid) return null;
    final ids = [for (final x in (m['memberIds'] as List? ?? const [])) '$x'];
    final roles = Map<String, dynamic>.from(m['roles'] as Map? ?? const {});
    final to = successor(ids, roles, uid);
    if (to == null) return null;
    final info = Map<String, dynamic>.from(m['memberInfo'] as Map? ?? const {});
    // Per kunci (bukan seluruh peta): hanya peran pemilik lama dan baru yang berubah.
    tx.update(ref, {
      'ownerId': to,
      'memberIds': [to, for (final x in ids) if (x != to && x != uid) x],
      'roles.$uid': fs.FieldValue.delete(),
      'roles.$to': 'owner',
      'memberInfo.$uid': fs.FieldValue.delete(),
      'version': ((m['version'] as num?)?.toInt() ?? 0) + 1,
      'updatedAt': fs.FieldValue.serverTimestamp(),
    });
    final name = (info[to] as Map?)?['name'];
    return (to, name is String ? name : '');
  });

  // ---------------------------------------------------------------- SOSIAL

  Future<void> _social() async {
    // Mengikuti: users/{uid}/following/{t} dan users/{t}/followers/{uid}, keduanya ditulis akun ini.
    final following = await _docs(_user.collection('following'));
    await _deleteAll([
      for (final f in following) ...[f.reference, _db.collection('users').doc(f.id).collection('followers').doc(uid)],
    ]);
    final friendships = await _docs(_db.collection('friendships').where('members', arrayContains: uid));
    final reqs = [
      ...await _docs(_db.collection('friendRequests').where('from', isEqualTo: uid)),
      ...await _docs(_db.collection('friendRequests').where('to', isEqualTo: uid)),
    ];
    await _deleteAll([for (final d in [...friendships, ...reqs]) d.reference]);
  }

  Future<void> _invites() async {
    final docs = [
      ...await _docs(_db.collection('invites').where('fromUid', isEqualTo: uid)),
      ...await _docs(_db.collection('invites').where('toUid', isEqualTo: uid)),
    ];
    await _deleteAll(docs.map((d) => d.reference));
  }

  Future<void> _stories() async {
    for (final col in ['stories', 'closeStories']) {
      await _deleteAll((await _docs(_db.collection(col).where('uid', isEqualTo: uid))).map((d) => d.reference));
    }
  }

  Future<void> _presenceAndPhone(String? phone) async {
    await _db.collection('presence').doc(uid).delete();
    if (phone != null && normalizePhone(phone).isNotEmpty) {
      final ref = _db.collection('phoneIndex').doc(phoneKey(phone));
      final snap = await ref.get();
      if (snap.data()?['uid'] == uid) await ref.delete();
    }
  }

  /// Data privat. users/{uid}/likes TIDAK dihapus: rules mewajibkan angka suka itinerary ikut turun bersamanya.
  Future<void> _private() async {
    for (final sub in ['drafts', 'wishlist', 'notifications', 'unlocked']) {
      await _deleteAll((await _docs(_user.collection(sub))).map((d) => d.reference));
    }
    await _user.delete();
  }
}

/// Urutan hapus akun: (a) online, (b) login ulang, (c) bersihkan data, (d) hapus akun Auth.
/// Login ulang gagal = tidak ada data yang disentuh. Pembersihan gagal = akun Auth tidak dihapus (bisa
/// dilanjutkan). [beforeCleanup] dipanggil tepat sebelum langkah (c) (mis. menghentikan tulisan layanan).
Future<DeletionReport> deleteAccountNow({
  required DeletionAuth auth,
  required bool online,
  String? password,
  fs.FirebaseFirestore? db,
  String fallbackName = 'Pengguna',
  FutureOr<void> Function()? beforeCleanup,
}) async {
  final uid = auth.uid;
  if (uid == null) throw const DeletionFailure('Kamu belum masuk.');
  if (!online) throw const DeletionFailure('Tidak ada koneksi internet. Hapus akun butuh koneksi.');
  await auth.reauthenticate(password: password);
  await beforeCleanup?.call();
  final DeletionReport report;
  try {
    report = await AccountDeletion(uid, db: db, fallbackName: fallbackName).run().timeout(const Duration(minutes: 2));
  } catch (e) {
    debugPrint('Pembersihan data akun gagal: $e');
    throw DeletionFailure(
      isPermissionDenied(e)
          ? 'Sebagian data akun ditolak server. Akun belum dihapus; coba lagi nanti.'
          : 'Koneksi terputus saat menghapus data. Akunmu belum dihapus; masuk lagi lalu pilih "Lanjutkan hapus akun".',
    );
  }
  await auth.deleteUser();
  return report;
}
