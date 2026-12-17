import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter/foundation.dart' show debugPrint;

import '../../data/app_state.dart';
import '../../data/models.dart';
import 'data_service.dart';

typedef _Json = Map<String, dynamic>;

/// Split budget di Firestore (lihat split.dart), dipakai TripStore.
/// - Satu dokumen per catatan di subkoleksi trip: menulis tidak menaikkan version trip dan tidak bentrok
///   dengan simpanan isi trip. Tulisan tidak ditunggu: offline diantre SDK Firestore, isinya sudah ada di HP
///   dan ikut salinan offline (TripStore._saveOffline).
/// - Data lama (field expenses/settled di dokumen trip) dipindah SEKALI oleh pemilik/editor lewat transaksi
///   yang membaca trips/{id}/splitMeta/legacy: dua HP bersamaan, yang kedua melihat tandanya lalu berhenti.
///   Id hasil pindahan tetap (id pengeluaran lama, id peserta dari nama), jadi isi yang ditulis sama.
///   Field lama di dokumen trip TIDAK dihapus (HP berkode lama masih membacanya).
class SplitSync {
  SplitSync(this._db, this.uid, this.app, {required this.isCurrent, required this.firstWrite, required this.notice});
  final fs.FirebaseFirestore _db;
  final String uid;
  final AppState app;
  final bool Function() isCurrent;

  /// Tulisan pertama trip yang belum ada di server (rules memeriksa keanggotaan dari dokumen trip).
  final Future<void>? Function(Trip t) firstWrite;
  final void Function(String text) notice;

  static const _cols = ['expenses', 'settlements', 'guests'];

  /// Data split terakhir per trip (untuk menghapus catatannya saat pemilik menghapus trip).
  final Map<String, SplitData> _known = {};

  fs.CollectionReference<_Json> _col(String tripId, String name) => _db.collection('trips/$tripId/$name');
  fs.DocumentReference<_Json> _mark(String tripId) => _db.collection('trips/$tripId/splitMeta').doc('legacy');

  // ---------------------------------------------------------------- MUAT

  /// Muat split budget [t]: salinan offline ([local], kalau di HP belum ada), lalu Firestore (server atau
  /// cache). Hasil cache yang kosong tidak menghapus isi yang sudah ada. Lalu pindahkan data lama kalau perlu.
  Future<void> load(Trip t, Map<String, dynamic>? local) async {
    _known[t.id] = t.split;
    final saved = local?['split'];
    if (saved is Map && t.split.isEmpty) {
      try {
        t.split.readJson(saved);
      } catch (e) {
        debugPrint('Salinan offline split ${t.id} tidak bisa dibaca: $e');
      }
    }
    try {
      const wait = Duration(seconds: 10);
      final snaps = await Future.wait([for (final c in _cols) _col(t.id, c).get().timeout(wait)]);
      final mark = await _mark(t.id).get().timeout(wait);
      for (var k = 0; k < _cols.length; k++) {
        _applyCol(t, _cols[k], snaps[k]);
      }
      _applyMark(t, mark);
    } catch (e) {
      debugPrint('Split budget ${t.id} belum bisa dimuat: $e');
    }
    await migrate(t);
  }

  void _applyCol(Trip t, String name, fs.QuerySnapshot<_Json> snap) {
    final d = t.split;
    final empty = switch (name) {
      'expenses' => d.expenses.isEmpty,
      'settlements' => d.settlements.isEmpty,
      _ => d.guests.isEmpty,
    };
    if (snap.metadata.isFromCache && snap.docs.isEmpty && !empty) return;
    switch (name) {
      case 'expenses':
        d.replace(expenses: [for (final x in snap.docs) ?SplitExpense.fromMap(x.id, x.data())]);
      case 'settlements':
        d.replace(settlements: [for (final x in snap.docs) ?Settlement.fromMap(x.id, x.data())]);
      default:
        d.replace(guests: [for (final x in snap.docs) ?SplitGuest.fromMap(x.id, x.data())]);
    }
  }

  void _applyMark(Trip t, fs.DocumentSnapshot<_Json> snap) {
    if (snap.exists) {
      t.split.mark = LegacyMark.fromMap(snap.data());
    } else if (!snap.metadata.isFromCache) {
      t.split.mark = null;
    }
  }

  /// Pantau split budget [t] (selama layar split/pengeluaran terbuka). Mengembalikan fungsi berhenti.
  void Function() watch(Trip t) {
    _known[t.id] = t.split;
    void err(Object e) => debugPrint('Pantauan split ${t.id} berhenti: $e');
    final subs = <StreamSubscription<Object?>>[
      for (final c in _cols)
        _col(t.id, c).snapshots().listen((s) {
          if (!isCurrent()) return;
          _applyCol(t, c, s);
          app.touch();
        }, onError: err),
      _mark(t.id).snapshots().listen((s) {
        if (!isCurrent()) return;
        _applyMark(t, s);
        app.touch();
      }, onError: err),
    ];
    return () {
      for (final s in subs) {
        s.cancel();
      }
    };
  }

  // ---------------------------------------------------------------- TULIS

  /// Tulis satu catatan (data null = hapus). Ditolak server (mis. peran turun atau dikeluarkan): diberi tahu,
  /// lalu split budget trip ini dimuat ulang dari server.
  void write(Trip t, String col, String id, Map<String, dynamic>? data) {
    if (!isCurrent()) return;
    _known[t.id] = t.split;
    final ref = _col(t.id, col).doc(id);
    Future<void> run() => data == null ? ref.delete() : ref.set(data);
    final first = firstWrite(t);
    (first == null ? run() : first.catchError((_) {}).then((_) => run())).catchError((Object e) {
      debugPrint('Split budget ${t.id}/$col/$id belum tersimpan: $e');
      if (!isCurrent()) return;
      if (isPermissionDenied(e)) {
        notice('Catatan split budget di trip "${t.title}" ditolak server (aksesmu mungkin berubah). Data dimuat ulang.');
        load(t, null).then((_) => app.touch());
      } else {
        notice('Catatan split budget belum tersimpan ke server. ${serverReason(e)}');
      }
    });
  }

  /// Tulis beberapa catatan dalam satu batch (semua atau tidak sama sekali), mis. "Hubungkan ke anggota".
  /// Ditolak server: diberi tahu, lalu split budget dimuat ulang dari server (perubahan di HP dibatalkan).
  void writeBatch(Trip t, List<(String, String, Map<String, dynamic>?)> writes) {
    if (!isCurrent() || writes.isEmpty) return;
    _known[t.id] = t.split;
    Future<void> run() {
      final batch = _db.batch();
      for (final (col, id, data) in writes) {
        final ref = _col(t.id, col).doc(id);
        if (data == null) {
          batch.delete(ref);
        } else {
          batch.set(ref, data);
        }
      }
      return batch.commit();
    }

    final first = firstWrite(t);
    (first == null ? run() : first.catchError((_) {}).then((_) => run())).catchError((Object e) {
      debugPrint('Split budget ${t.id} (batch) belum tersimpan: $e');
      if (!isCurrent()) return;
      if (isPermissionDenied(e)) {
        notice('Perubahan split budget di trip "${t.title}" ditolak server. Data dimuat ulang.');
        load(t, null).then((_) => app.touch());
      } else {
        notice('Perubahan split budget belum tersimpan ke server. ${serverReason(e)}');
      }
    });
  }

  /// Dokumen catatan split [tripId] yang diketahui di HP (termasuk tanda pindah data lama), untuk dihapus
  /// bersama trip (TripStore.deleteTrip).
  List<fs.DocumentReference<Map<String, dynamic>>> knownRefs(String tripId) {
    final d = _known[tripId];
    return [
      if (d != null) ...[
        for (final id in d.expenses.keys) _col(tripId, 'expenses').doc(id),
        for (final id in d.settlements.keys) _col(tripId, 'settlements').doc(id),
        for (final id in d.guests.keys) _col(tripId, 'guests').doc(id),
      ],
      _mark(tripId),
    ];
  }

  /// Lupakan split [tripId] (trip sudah dihapus).
  void forget(String tripId) => _known.remove(tripId);

  /// Pemilik menghapus trip: catatan split yang diketahui ikut dihapus (sebelum dokumen trip, karena rules
  /// memeriksa keanggotaan dari dokumen trip). Gagal: hanya dicatat.
  void deleteAll(String tripId) {
    final d = _known.remove(tripId);
    if (d == null) return;
    final batch = _db.batch();
    for (final id in d.expenses.keys) {
      batch.delete(_col(tripId, 'expenses').doc(id));
    }
    for (final id in d.settlements.keys) {
      batch.delete(_col(tripId, 'settlements').doc(id));
    }
    for (final id in d.guests.keys) {
      batch.delete(_col(tripId, 'guests').doc(id));
    }
    batch.delete(_mark(tripId));
    batch.commit().catchError((Object e) => debugPrint('Split budget $tripId tidak dihapus: $e'));
  }

  // ---------------------------------------------------------------- DATA LAMA

  final Set<String> _migrating = {};

  /// Pindahkan pengeluaran lama dan tanda lunas lama ke subkoleksi. Hanya pemilik/editor, hanya kalau masih
  /// ada yang belum dipindah. Offline atau ditolak: dicoba lagi pada muat berikutnya; sementara itu data lama
  /// tetap tampil lewat SplitBook (dihitung dari dokumen trip).
  Future<void> migrate(Trip t) async {
    if (!isCurrent() || !app.canManageSplit(t) || !hasLegacyToMove(t) || !_migrating.add(t.id)) return;
    try {
      LegacySplit? moved;
      LegacyMark? mark;
      final markRef = _mark(t.id);
      await _db.runTransaction((tx) async {
        moved = null;
        final snap = await tx.get(markRef);
        final before = LegacyMark.fromMap(snap.data());
        final now = DateTime.now().millisecondsSinceEpoch;
        final conv = legacySplit(t, mark: before, by: uid, at: now);
        // Tanda lunas lama untuk utang akun ini sendiri ke anggota tidak boleh langsung dikonfirmasi akun ini
        // (rules selfConfirm): jadi catatan menunggu konfirmasi penerima atau pemilik/editor lain.
        final guestIds = {...t.split.guests.keys, for (final g in conv.guests) g.id};
        for (final s in conv.settlements) {
          if (s.from == uid && !guestIds.contains(s.to)) {
            s
              ..status = SettleStatus.pending
              ..decidedBy = null
              ..decidedAt = null;
          }
        }
        final ids = {...?before?.ids, for (final e in t.expenses) e.id};
        if (before != null && before.settled && before.ids.containsAll(ids)) {
          mark = before;
          return; // sudah dipindah HP lain
        }
        // Semua baca sebelum tulis (aturan transaksi): peserta yang sudah ada tidak ditimpa (bisa sudah diganti nama).
        final guestRefs = [for (final g in conv.guests) _col(t.id, 'guests').doc(g.id)];
        final exists = [for (final r in guestRefs) (await tx.get(r)).exists];
        for (var k = 0; k < guestRefs.length; k++) {
          if (!exists[k]) tx.set(guestRefs[k], conv.guests[k].toMap());
        }
        for (final e in conv.expenses) {
          tx.set(_col(t.id, 'expenses').doc(e.id), e.toMap());
        }
        for (final s in conv.settlements) {
          tx.set(_col(t.id, 'settlements').doc(s.id), s.toMap());
        }
        mark = LegacyMark(ids: ids, settled: true);
        tx.set(markRef, {...mark!.toMap(), 'by': uid, 'at': now});
        moved = conv;
      });
      if (!isCurrent()) return;
      final m = moved;
      if (m != null) {
        for (final g in m.guests) {
          t.split.guests.putIfAbsent(g.id, () => g);
        }
        for (final e in m.expenses) {
          t.split.expenses[e.id] = SplitExpense.fromMap(e.id, e.toMap())!;
        }
        for (final s in m.settlements) {
          t.split.settlements[s.id] = Settlement.fromMap(s.id, s.toMap())!;
        }
      }
      t.split.mark = mark;
      app.touch();
    } catch (e) {
      debugPrint('Data split lama ${t.id} belum dipindah: $e');
    } finally {
      _migrating.remove(t.id);
    }
  }
}
