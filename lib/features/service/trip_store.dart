import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter/foundation.dart' show VoidCallback, debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/app_state.dart';
import '../../data/models.dart';
import 'data_service.dart';
import 'doc_size.dart';
import 'invite_service.dart' show inviteDoc;
import 'offline_trips.dart';
import 'photo_codec.dart';
import 'split_sync.dart';
import 'trip_notices.dart';

typedef _Json = Map<String, dynamic>;

/// Simpan draft itinerary di users/{uid}/drafts dan trip (hasil adopt) di trips/{tripId}.
/// Setiap AppState berubah, hanya dokumen yang isinya berbeda yang ditulis ulang.
///
/// Trip (Shared Trip):
/// - trips/{tripId} berisi ownerId, memberIds (UID, untuk query dan rules), roles {uid: owner/editor/viewer},
///   memberInfo {uid: nama, handle, ...}, legacyMembers (anggota lama tanpa UID), version, updatedAt.
/// - Dimuat dengan satu query: trips where memberIds array-contains uid (milik sendiri + dibagikan).
/// - Owner menulis isi + data anggota. Editor hanya menulis isi. Viewer tidak pernah menulis.
/// - Trip bersama, atau data anggota diubah: transaksi, ditolak kalau `version` di server sudah bukan versi
///   yang dimuat, lalu naik tepat +1. updatedAt diisi jam server, tidak dipakai untuk cek bentrok.
/// - Trip pribadi tanpa perubahan anggota: update biasa berisi isi saja + version increment(1), supaya tetap
///   antre saat offline dan tidak bisa menghapus anggota. Create pertama (trip baru di sesi ini): set.
/// - Data anggota hanya ikut dikirim kalau berbeda dari yang terakhir diketahui sama dengan server
///   (diubah lewat kelola anggota), supaya daftar anggota yang basi tidak menghapus anggota baru.
/// - Ditolak karena version beda atau permission-denied = bentrok: trip dimuat ulang, tidak diulang/ditimpa.
class TripStore {
  TripStore._(this.app, this.uid, this._db);
  final AppState app;
  final String uid;
  final fs.FirebaseFirestore _db;

  /// Isi terakhir tiap dokumen yang diketahui sama dengan server, kunci "drafts/id" atau "trips/id".
  final Map<String, String> _saved = {};

  /// Trip milik akun ini (hanya ini yang boleh dihapus dari server).
  final Set<String> _owned = {};

  /// Trip yang (mungkin) sudah ada di server: dimuat dari server atau dari salinan offline, atau sudah
  /// pernah ditulis. Tulisan ke trip ini wajib lewat cek version; selain itu = create pertama.
  final Set<String> _existing = {};

  /// Data anggota ([_membership]) terakhir yang diketahui sama dengan server, per id trip.
  final Map<String, String> _serverMembers = {};

  /// Tulisan trip yang sedang berjalan. Tulisan berikutnya untuk trip yang sama menunggu,
  /// supaya version naik berurutan dan tidak bentrok dengan tulisan sendiri.
  final Map<String, Future<void>> _writing = {};

  /// Split budget di subkoleksi trip (lihat split_sync.dart).
  late final SplitSync _split = SplitSync(
    _db,
    uid,
    app,
    isCurrent: () => _current,
    // Trip yang belum pernah ditulis ke server: catatan split menunggu tulisan pertamanya (seperti centang packing).
    firstWrite: (t) => _existing.contains(t.id) ? null : _writing[t.id],
    notice: (text) => _notice(text),
  );

  /// Salinan offline di HP (lihat offline_trips.dart). Null kalau penyimpanan lokal tidak tersedia.
  SharedPreferences? _prefs;
  String? _offlineSaved;

  static TripStore? _active;
  static VoidCallback? _listener;

  fs.CollectionReference<_Json> get _trips => _db.collection('trips');
  fs.CollectionReference<_Json> _userCol(String name) => _db.collection('users').doc(uid).collection(name);

  /// Muat dari Firestore, lalu mulai menyimpan otomatis. [db] untuk tes (fake_cloud_firestore).
  static Future<void> start(AppState app, String uid, {fs.FirebaseFirestore? db}) async {
    stop();
    final store = _active = TripStore._(app, uid, db ?? fs.FirebaseFirestore.instance);
    try {
      store._prefs = await SharedPreferences.getInstance();
    } catch (e) {
      debugPrint('Penyimpanan lokal tidak tersedia: $e');
    }
    final local = store._prefs == null ? const <String, _Json>{} : OfflineTrips.read(store._prefs!, uid);
    // Pemberitahuan trip yang tersimpan di HP (dikeluarkan / trip dihapus), sebelum ada yang baru.
    if (store._prefs != null) app.applyTripNotices(uid, TripNotices.read(store._prefs!, uid));
    store._owners = store._readOwners();
    store._seen = store._readSeen();
    app.onTripNoticesChanged = store._writeNotices;
    final failed = <Object>[];
    final drafts = await store._readDrafts(failed);
    // Sudah logout atau ganti akun selama memuat: jangan terapkan, jangan menulis apa pun (migrasi menulis).
    if (!store._current) return;
    await store._migrate(failed);
    final trips = await store._readTrips(failed);
    if (!store._current) return;
    if (failed.isNotEmpty) {
      // Jangan anggap daftar kosong: trip lama di server tetap utuh, dan bisa dimuat ulang.
      store._notice('Trip dan draft belum bisa dimuat. ${serverReason(failed.first)}', error: failed.first, retry: () => start(app, uid, db: db));
    }
    // Trip yang disimpan offline tetap muncul walau Firestore tidak bisa dihubungi dan cache-nya kosong.
    // Kalau server (atau cache Firestore) punya versinya, versi itu yang dipakai.
    final known = trips.map((t) => t.id).toSet();
    // Trip milik orang lain yang terakhir terlihat di HP ini tapi tidak lagi dikembalikan server: diperiksa
    // satu per satu (dihapus pemiliknya, atau tidak lagi punya akses). Hasil dari cache: belum bisa dipastikan,
    // jadi tetap diingat untuk start berikutnya.
    final vanished = <String, _Json>{
      for (final e in store._seen.entries)
        if (!known.contains(e.key) && e.value['ownerId'] != uid) e.key: e.value,
    };
    if (!store._listFromServer) {
      store._seenUnverified = {...vanished};
      vanished.clear();
    }
    for (final e in local.entries.where((e) => !known.contains(e.key))) {
      try {
        // Format sekarang sama dengan dokumen trips/{id} (ada memberIds), jadi peran ikut pulih.
        // Salinan format lama (field 'members' tanpa UID) hanya berisi trip milik akun ini.
        final m = e.value;
        // Server (bukan cache) tidak lagi mengembalikan trip milik orang lain ini: akun ini sudah dikeluarkan
        // atau tripnya dihapus (diperiksa di [_vanished]). Tidak dipulihkan; salinan offline ikut hilang saat
        // salinan ditulis ulang. Hasil dari cache atau query gagal: salinan tetap dipakai. Trip milik sendiri
        // tidak pernah dibuang.
        final ownerId = m['ownerId'];
        if (store._listFromServer && m.containsKey('memberIds') && ownerId is String && ownerId != uid) {
          final owner = (m['memberInfo'] as Map?)?[ownerId];
          vanished[e.key] = {
            'title': m['title'] as String? ?? '',
            'ownerId': ownerId,
            'ownerName': owner is Map ? owner['name'] as String? ?? '' : '',
            'version': (m['version'] as num?)?.toInt() ?? 0,
          };
          continue;
        }
        final t = m.containsKey('memberIds') ? _tripFromDoc(e.key, m, app) : _tripFrom(e.key, m, app);
        trips.add(t);
        // Bisa jadi sudah ada di server: tetap lewat cek version, dan anggotanya tidak dikirim ulang.
        store._existing.add(t.id);
        if (m.containsKey('memberIds')) store._serverMembers[t.id] = store._membersText(t);
      } catch (err) {
        debugPrint('Salinan offline ${e.key} tidak bisa dibaca: $err');
      }
    }
    await Future.wait([for (final e in vanished.entries) store._vanished(e.key, e.value)]);
    if (!store._current) return;
    for (final t in trips) {
      store._checkOwner(t);
    }
    store._writeOwners();
    await store._loadChecks(trips, local);
    if (!store._current) return; // sudah logout atau ganti akun saat masih memuat
    await Future.wait([for (final t in trips) store._split.load(t, local[t.id])]);
    if (!store._current) return;
    app
      ..onPackChecked = store.savePackChecks
      ..onSaveTripNow = store.saveNow
      ..onReloadTrip = store.reload
      ..onFetchTrip = store.fetch
      ..onLeaveTrip = store.leave
      ..onDeleteTrip = store.deleteTrip
      ..onTransferOwner = store.transferOwner
      ..onTripTooLarge = store.tooLarge
      ..onSplitWrite = store._split.write
      ..onSplitBatch = store._split.writeBatch
      ..onWatchSplit = store._split.watch;
    app.applyStored(uid, drafts: drafts, trips: trips);
    // Latar belakang: anggota "Diundang" cara sementara diubah jadi undangan sungguhan.
    for (final t in [...app.trips]) {
      store._convertInvites(t);
    }
    app.resolveTripSources(); // latar belakang: itinerary asal di luar feed
    app.addListener(_listener = store._save);
    store._save();
  }

  /// Berhenti menyimpan otomatis (ganti akun, tes).
  static void stop() {
    final a = _active;
    if (a != null && _listener != null) a.app.removeListener(_listener!);
    _active = null;
    _listener = null;
  }

  // ---------------------------------------------------------------- MUAT

  /// Store ini masih milik akun yang sedang masuk.
  bool get _current => _active == this && app.uid == uid && app.loggedIn;

  /// Jalankan [job]. Tepat setelah login, izin Firestore kadang belum mengikuti akun baru:
  /// permission-denied dicoba lagi sebentar (maksimal 3 kali), selama akun ini masih yang dipakai.
  Future<T> _retry<T>(Future<T> Function() job) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await job();
      } catch (e) {
        if (attempt < 3 && isPermissionDenied(e) && _current) {
          await Future<void>.delayed(Duration(seconds: attempt));
          continue;
        }
        rethrow;
      }
    }
  }

  Future<List<Itinerary>> _readDrafts(List<Object> failed) async {
    final result = <Itinerary>[];
    try {
      final snap = await _retry(() => _userCol('drafts').get().timeout(const Duration(seconds: 15)));
      // Id memuat waktu pembuatan, jadi urutan terbalik = terbaru di atas.
      for (final d in snap.docs.reversed) {
        try {
          result.add(_draftFrom(d.id, d.data(), app.me));
          _saved['drafts/${d.id}'] = jsonEncode(_sorted(d.data()));
        } catch (e) {
          debugPrint('Dokumen drafts/${d.id} tidak bisa dibaca: $e');
        }
      }
    } catch (e) {
      debugPrint('Gagal memuat drafts: $e');
      failed.add(e);
    }
    return result;
  }

  /// MASA TRANSISI: salin trip dari folder lama users/{uid}/trips ke trips/{id}.
  /// Hanya MENYALIN: folder lama tidak dihapus (anggota tim yang masih memakai kode lama menulis ke sana).
  /// Trip yang sudah ada di trips/{id} dilewati, tidak ditimpa.
  ///
  /// TODO(SHARED_TRIP-CLEANUP): setelah SEMUA anggota tim memakai kode baru, hapus folder lama
  /// users/{uid}/trips (dan blok rules-nya), lalu hapus fungsi ini. Selama masa transisi, perubahan
  /// yang dibuat kode lama di folder lama SETELAH trip disalin tidak ikut pindah.
  Future<void> _migrate(List<Object> failed) async {
    final List<fs.QueryDocumentSnapshot<_Json>> docs;
    try {
      docs = (await _retry(() => _userCol('trips').get().timeout(const Duration(seconds: 15)))).docs;
    } catch (e) {
      debugPrint('Gagal memeriksa trip lama: $e');
      failed.add(e);
      return;
    }
    for (final d in docs) {
      try {
        final t = _tripFrom(d.id, d.data(), app)..ownerId = uid;
        // Data lama: pemilik = anggota berperan owner tanpa UID.
        t.members = [
          for (final m in t.members)
            m.uid == null && m.role == MemberRole.owner
                ? Member(name: m.name, handle: m.handle, role: m.role, tint: m.tint, joined: m.joined, uid: uid)
                : m,
        ];
        final ref = _trips.doc(d.id);
        await _db.runTransaction((tx) async {
          if ((await tx.get(ref)).exists) return; // sudah pernah disalin (atau id dipakai): jangan ditimpa
          tx.set(ref, {..._tripContent(t), ..._membership(t), 'version': 0, 'updatedAt': fs.FieldValue.serverTimestamp()});
        });
      } catch (e) {
        debugPrint('Trip lama ${d.id} tidak bisa disalin: $e');
      }
    }
  }

  Future<List<Trip>> _readTrips(List<Object> failed) async {
    final result = <Trip>[];
    try {
      final snap = await _retry(() => _trips.where('memberIds', arrayContains: uid).get().timeout(const Duration(seconds: 15)));
      _listFromServer = !snap.metadata.isFromCache;
      // Id memuat waktu pembuatan, jadi urutan menurun = terbaru di atas.
      final docs = [...snap.docs]..sort((a, b) => b.id.compareTo(a.id));
      for (final d in docs) {
        try {
          final t = _tripFromDoc(d.id, d.data(), app);
          result.add(t);
          _remember(t);
        } catch (e) {
          debugPrint('Dokumen trips/${d.id} tidak bisa dibaca: $e');
        }
      }
    } catch (e) {
      debugPrint('Gagal memuat trips: $e');
      failed.add(e);
    }
    return result;
  }

  /// Catat isi trip yang sama dengan server (supaya tidak ditulis ulang tanpa perubahan).
  void _remember(Trip t) {
    _existing.add(t.id);
    _serverMembers[t.id] = _membersText(t);
    final role = app.roleOf(t);
    if (role == MemberRole.owner) _owned.add(t.id);
    final text = _text(t, role);
    text == null ? _saved.remove('trips/${t.id}') : _saved['trips/${t.id}'] = text;
  }

  /// True kalau isi [t] di HP belum ada di server: masih antre dikirim, gagal dikirim, atau belum dikirim.
  bool _unsent(Trip t) {
    final text = _text(t, app.roleOf(t));
    return text != null && (_writing.containsKey(t.id) || _saved['trips/${t.id}'] != text);
  }

  /// Muat ulang satu trip dari server; isi [t] diganti di tempat (referensi di layar tetap berlaku).
  /// Tulisan yang masih antre untuk trip ini ditunggu dulu. Tanpa [discardLocal], isi yang tetap belum
  /// terkirim (mis. tulisan gagal) TIDAK ditimpa: muat ulang dilewati. [discardLocal] hanya untuk
  /// permintaan pengguna (Customize "Muat ulang") dan bentrok trip bersama.
  /// Trip milik orang lain yang tidak lagi bisa dibaca (permission-denied) atau sudah tidak ada (not-found,
  /// bukan dari cache) dibuang dari Trip Saya lewat [_drop]. Trip milik sendiri tidak pernah dibuang.
  Future<void> reload(Trip t, {bool discardLocal = false}) async {
    await (_writing[t.id] ?? Future<void>.value()).catchError((_) {});
    if (!discardLocal && _unsent(t)) {
      debugPrint('Muat ulang trip ${t.id} dilewati: ada perubahan di HP yang belum terkirim.');
      return;
    }
    final fs.DocumentSnapshot<_Json> snap;
    try {
      snap = await _trips.doc(t.id).get();
    } catch (e) {
      if (isPermissionDenied(e) && _drop(t, deleted: false)) return;
      rethrow;
    }
    final m = snap.data();
    if (m == null) {
      if (!snap.metadata.isFromCache) _drop(t, deleted: true);
      return;
    }
    _assign(t, _tripFromDoc(snap.id, m, app));
    _remember(t);
    _checkOwner(t);
    _writeOwners();
    _convertInvites(t);
    await _split.load(t, null);
  }

  /// Muat satu trip dari server ke Trip Saya (mis. setelah menerima undangan). Sudah ada: diperbarui.
  Future<void> fetch(String id) async {
    final snap = await _retry(() => _trips.doc(id).get().timeout(const Duration(seconds: 15)));
    final m = snap.data();
    if (m == null || !_current) return;
    final fresh = _tripFromDoc(id, m, app);
    final t = app.trips.where((x) => x.id == id).firstOrNull;
    if (t != null) {
      // Sudah ada di HP: isi yang belum terkirim tidak ditimpa (sama dengan [reload]).
      await (_writing[t.id] ?? Future<void>.value()).catchError((_) {});
      if (_unsent(t)) return;
      _assign(t, fresh);
      _remember(t);
      _checkOwner(t);
      _writeOwners();
      await _split.load(t, null);
    } else {
      _remember(fresh);
      _checkOwner(fresh);
      _writeOwners();
      await _loadChecks([fresh], const {});
      await _split.load(fresh, null);
      if (!_current) return;
      app.trips.insert(0, fresh);
    }
    app.touch();
  }

  /// Keluar dari trip milik orang lain: SATU batch tanpa membaca trip (memberIds arrayRemove,
  /// `roles.<uid>` dan `memberInfo.<uid>` dihapus, version +1), lalu undangan akun ini di trip itu dihapus
  /// kalau ada (diam-diam kalau gagal). Dokumen trip TIDAK dihapus: bukan milik akun ini.
  /// Ditolak server (rules belum aktif): [FeatureNotActiveException]. Trip sudah tidak ada: dianggap berhasil.
  Future<void> leave(Trip t) async {
    if (t.ownerId == null || t.ownerId == uid) throw StateError('Pemilik tidak bisa keluar dari tripnya sendiri.');
    // Tulisan yang masih antre untuk trip ini diselesaikan dulu (hasilnya tidak penting lagi).
    await (_writing[t.id] ?? Future<void>.value()).catchError((_) {});
    // Centang packing sendiri dihapus selagi masih anggota (sesudahnya rules menolak). Terpisah dari batch keluar,
    // supaya keluar tetap bisa walau rules packChecks belum aktif di server.
    await _checks(t.id).delete().timeout(const Duration(seconds: 10)).catchError((Object e) => debugPrint('Centang packing ${t.id} tidak dihapus: $e'));
    try {
      final batch = _db.batch()
        ..update(_trips.doc(t.id), {
          'memberIds': fs.FieldValue.arrayRemove([uid]),
          'roles.$uid': fs.FieldValue.delete(),
          'memberInfo.$uid': fs.FieldValue.delete(),
          'version': fs.FieldValue.increment(1),
          'updatedAt': fs.FieldValue.serverTimestamp(),
        });
      await batch.commit().timeout(const Duration(seconds: 15));
    } on fs.FirebaseException catch (e) {
      if (isPermissionDenied(e)) throw const FeatureNotActiveException();
      if (e.code != 'not-found') rethrow;
    }
    _forget(t.id);
    _db
        .collection('invites')
        .doc(TripInvite.docId(t.id, uid))
        .delete()
        .catchError((Object e) => debugPrint('Undangan trip ${t.id} tidak dihapus: $e'));
  }

  /// "Jadikan pemilik": pindahkan kepemilikan [t] ke anggota [to] dalam satu transaksi dengan cek version.
  /// Pemilik lama (akun ini) jadi editor; isi trip tidak berubah. Rules: hanya pemilik sekarang, ke uid yang
  /// sudah ada di memberIds, version +1. Ditolak: [FeatureNotActiveException]; trip berubah: [TripConflictException].
  Future<void> transferOwner(Trip t, String to) async {
    if (app.roleOf(t) != MemberRole.owner || to == uid) throw StateError('Hanya pemilik yang bisa memindahkan kepemilikan.');
    // Isi yang masih antre dikirim dulu, supaya version di HP sama dengan server.
    await (_writing[t.id] ?? Future<void>.value()).catchError((_) {});
    final ref = _trips.doc(t.id);
    final int next;
    try {
      next = await _db
          .runTransaction((tx) async {
            final m = (await tx.get(ref)).data();
            if (m == null || m['ownerId'] != uid) throw const TripConflictException();
            final v = (m['version'] as num?)?.toInt() ?? 0;
            final ids = _strings(m['memberIds']);
            if (v != t.version || !ids.contains(to)) throw const TripConflictException();
            tx.update(ref, {
              'ownerId': to,
              'memberIds': [to, for (final x in ids) if (x != to) x],
              'roles.$uid': MemberRole.editor.name,
              'roles.$to': MemberRole.owner.name,
              'version': v + 1,
              'updatedAt': fs.FieldValue.serverTimestamp(),
            });
            return v + 1;
          })
          .timeout(const Duration(seconds: 15));
    } on fs.FirebaseException catch (e) {
      if (isPermissionDenied(e)) throw const FeatureNotActiveException();
      rethrow;
    }
    AppState.moveOwner(t, from: uid, to: to);
    t.version = next;
    _owned.remove(t.id);
    _remember(t);
    _owners[t.id] = to;
    _writeOwners();
    app.touch();
  }

  // ---------------------------------------------------------------- HAPUS TRIP

  /// Trip yang sedang atau sudah dihapus akun ini: tidak ditulis lagi (tulisan yang masih antre dibatalkan,
  /// dan transaksi tidak membuat ulang dokumennya), supaya trip tidak muncul lagi di server.
  final Set<String> _deleted = {};

  /// Pemilik menghapus [t] beserta catatan split (expenses, settlements, guests, splitMeta) dan centang packing
  /// akun ini, dalam batch dengan dokumen trip di batch terakhir. Rules membaca keanggotaan dari dokumen trip
  /// SEBELUM batch, jadi subkoleksi masih boleh dihapus di batch yang sama. Lalu undangan trip ini yang dikirim
  /// akun ini dihapus satu per satu (undangan yang sudah tidak ada ditolak rules, jadi tidak ikut batch).
  ///
  /// Trip bersama: tulisan yang masih antre ditunggu, isi subkoleksi dan undangan dibaca dari server, dan
  /// hasilnya ditunggu. Gagal = melempar ([FeatureNotActiveException] kalau ditolak), trip tetap ada.
  /// Trip pribadi: dibaca dari cache dan tidak ditunggu, jadi bisa offline (diantre SDK sesuai urutan).
  ///
  /// Tidak bisa dihapus dari HP ini (rules): centang packing anggota lain, dan undangan yang dikirim pemilik
  /// sebelumnya. Angka "diadopsi" di itinerary asal tidak disentuh.
  Future<void> deleteTrip(Trip t) async {
    if (!_current) throw StateError('Akun ini sudah tidak masuk.');
    if (app.roleOf(t) != MemberRole.owner) throw StateError('Hanya pemilik yang bisa menghapus trip.');
    final id = t.id;
    final shared = app.isShared(t);
    final ref = _trips.doc(id);
    _deleted.add(id);
    try {
      if (shared) {
        await (_writing[id] ?? Future<void>.value()).timeout(const Duration(seconds: 15)).catchError((_) {});
      }
      final options = fs.GetOptions(source: shared ? fs.Source.server : fs.Source.cache);
      final refs = <String, fs.DocumentReference<_Json>>{};
      final invites = <String, fs.DocumentReference<_Json>>{};
      for (final r in [..._split.knownRefs(id), _checks(id)]) {
        refs[r.path] = r;
      }
      final inv = _db.collection('invites');
      for (final i in app.tripInvites[id] ?? const <TripInvite>[]) {
        invites[i.id] = inv.doc(i.id);
      }
      Future<void> read(fs.Query<_Json> q, Map<String, fs.DocumentReference<_Json>> into) async {
        try {
          final snap = await q.get(options).timeout(const Duration(seconds: 15));
          for (final d in snap.docs) {
            into[d.reference.path] = d.reference;
          }
        } catch (e) {
          if (shared) rethrow;
          debugPrint('Isi trip $id di cache tidak terbaca: $e'); // dipakai yang diketahui di HP
        }
      }

      await Future.wait([
        for (final c in ['expenses', 'settlements', 'guests', 'splitMeta']) read(ref.collection(c), refs),
        read(inv.where('tripId', isEqualTo: id).where('fromUid', isEqualTo: uid), invites),
      ]);
      final list = refs.values.toList();
      for (var i = 0; i == 0 || i < list.length; i += 400) {
        final batch = _db.batch();
        for (final r in list.skip(i).take(400)) {
          batch.delete(r);
        }
        if (i + 400 >= list.length) batch.delete(ref);
        final done = batch.commit();
        if (shared) {
          await done.timeout(const Duration(seconds: 15));
        } else {
          done.catchError((Object e) => debugPrint('Trip $id belum terhapus di server: $e'));
        }
      }
      final gone = [
        for (final r in invites.values) r.delete().catchError((Object e) => debugPrint('Undangan ${r.id} tidak dihapus: $e')),
      ];
      if (shared) await Future.wait(gone).timeout(const Duration(seconds: 15), onTimeout: () => const <void>[]);
    } on fs.FirebaseException catch (e) {
      _deleted.remove(id);
      if (isPermissionDenied(e)) throw const FeatureNotActiveException();
      rethrow;
    } catch (_) {
      _deleted.remove(id);
      rethrow;
    }
    _forget(id);
    _split.forget(id);
    _owners.remove(id);
    _writeOwners();
  }

  /// Pemilik terakhir yang diketahui per trip (disimpan di HP per akun), untuk pemberitahuan pergantian pemilik.
  Map<String, String> _owners = {};

  String get _ownersKey => 'tripOwners_$uid';

  Map<String, String> _readOwners() {
    final raw = _prefs?.getString(_ownersKey);
    if (raw == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  void _writeOwners() {
    final prefs = _prefs;
    if (prefs == null || !_current) return;
    prefs.setString(_ownersKey, jsonEncode(_owners)).catchError((Object e) {
      debugPrint('Pemilik trip belum tersimpan di HP: $e');
      return false;
    });
  }

  /// Trip milik orang lain yang terakhir terlihat di HP ini (judul, pemilik, nama pemilik, version), disimpan
  /// per akun. Dipakai saat start untuk mengenali trip yang dihapus pemiliknya walau tidak disimpan offline.
  Map<String, _Json> _seen = {};

  /// Bagian [_seen] yang belum bisa diperiksa (daftar trip dari cache atau gagal dimuat): tetap diingat.
  Map<String, _Json> _seenUnverified = {};
  String? _seenSaved;

  String get _seenKey => 'tripSeen_$uid';

  Map<String, _Json> _readSeen() {
    final raw = _prefs?.getString(_seenKey);
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: Map<String, dynamic>.from(e.value as Map)};
    } catch (_) {
      return {};
    }
  }

  /// Tulis ulang [_seen] dari Trip Saya (trip yang hilang karena keluar sendiri atau sudah diberi tahu ikut hilang).
  void _writeSeen() {
    final prefs = _prefs;
    if (prefs == null || !_current) return;
    _seen = {
      ..._seenUnverified,
      for (final t in app.trips)
        if (t.ownerId != null && t.ownerId != uid && !_deleted.contains(t.id))
          t.id: {
            'title': t.title,
            'ownerId': t.ownerId,
            'ownerName': t.members.where((m) => m.uid != null && m.uid == t.ownerId).firstOrNull?.name ?? '',
            'version': t.version,
          },
    };
    final text = jsonEncode(_sorted(_seen));
    if (text == _seenSaved) return;
    _seenSaved = text;
    prefs.setString(_seenKey, text).catchError((Object e) {
      _seenSaved = null;
      debugPrint('Daftar trip belum tersimpan di HP: $e');
      return false;
    });
  }

  /// Trip [id] (milik orang lain) tidak lagi dikembalikan server. Dokumennya dibaca langsung: tidak ada
  /// (dari server, bukan cache) = dihapus pemiliknya; ditolak atau masih ada = tidak lagi punya akses
  /// (kalimat netral). [info]: judul, pemilik, dan version terakhir yang diketahui.
  Future<void> _vanished(String id, _Json info) async {
    var deleted = false;
    try {
      final snap = await _trips.doc(id).get().timeout(const Duration(seconds: 10));
      deleted = !snap.exists && !snap.metadata.isFromCache;
    } catch (e) {
      debugPrint('Trip $id tidak bisa diperiksa: $e');
    }
    if (!_current) return;
    _gone(
      id,
      info['title'] as String? ?? '',
      deleted: deleted,
      ownerId: info['ownerId'] as String? ?? '',
      ownerName: info['ownerName'] as String? ?? '',
      version: (info['version'] as num?)?.toInt() ?? 0,
    );
  }

  /// Pemilik [t] berbeda dari yang terakhir diketahui di HP ini: catat pemberitahuan di halaman Notifikasi
  /// (pemilik lama menghapus akunnya atau keluar = [TripNotices.kindOwnerLeft]). Yang memindahkan sendiri
  /// sudah mencatat pemilik barunya, jadi tidak diberi tahu.
  void _checkOwner(Trip t) {
    final now = t.ownerId;
    if (now == null) return;
    final before = _owners[t.id];
    _owners[t.id] = now;
    if (before == null || before == now) return;
    final owner = t.members.where((m) => m.uid == now).firstOrNull;
    final list = TripNotices.addOwnerChange(
      app.tripNotices,
      tripId: t.id,
      version: t.version,
      title: t.title,
      ownerId: now,
      ownerName: owner?.name ?? '',
      previousLeft: !t.members.any((m) => m.uid == before),
      at: DateTime.now(),
    );
    if (list == null) return;
    app.applyTripNotices(uid, list);
    _writeNotices(list);
  }

  /// Hasil query trip terakhir dari server, bukan dari cache (lihat start).
  bool _listFromServer = false;

  /// Trip yang sudah diberi tahu hilang (sekali saja per trip).
  final Set<String> _goneShown = {};

  /// Buang trip milik orang lain dari Trip Saya (akun ini dikeluarkan atau tripnya dihapus). Salinan offline
  /// dan pengingatnya ikut hilang karena keduanya dibuat dari daftar trip. Dokumen di server tidak disentuh.
  /// False (tidak dibuang) untuk trip milik sendiri.
  bool _drop(Trip t, {required bool deleted}) {
    if (t.ownerId == null || t.ownerId == uid) return false;
    _forget(t.id);
    app.trips.remove(t);
    app.tripInvites.remove(t.id);
    final owner = t.members.where((m) => m.uid != null && m.uid == t.ownerId).firstOrNull;
    _gone(t.id, t.title, deleted: deleted, ownerId: t.ownerId!, ownerName: owner?.name ?? '', version: t.version);
    app.touch();
    return true;
  }

  /// Beri tahu (snack sekali per sesi) dan catat pemberitahuan di halaman Notifikasi (disimpan di HP per akun,
  /// tidak dobel untuk kejadian yang sama, lihat [TripNotices]). [deleted]: server memastikan trip sudah tidak
  /// ada. Selain itu (ditolak, atau tidak lagi dikembalikan query) tidak pasti dikeluarkan: kalimatnya netral.
  void _gone(String id, String title, {required bool deleted, required String ownerId, required String ownerName, required int version}) {
    final list = TripNotices.add(
      app.tripNotices,
      tripId: id,
      version: version,
      title: title,
      kind: deleted ? TripNotices.kindDeleted : TripNotices.kindNoAccess,
      ownerId: ownerId,
      ownerName: ownerName,
      at: DateTime.now(),
    );
    if (list != null) {
      app.applyTripNotices(uid, list);
      _writeNotices(list);
    }
    if (!_goneShown.add(id)) return;
    _notice(deleted ? 'Trip "$title" sudah dihapus pemiliknya.' : 'Kamu tidak lagi punya akses ke trip "$title".');
  }

  void _writeNotices(List<Activity> list) {
    final prefs = _prefs;
    if (prefs == null || !_current) return;
    TripNotices.write(prefs, uid, list).catchError((Object e) {
      debugPrint('Pemberitahuan trip belum tersimpan di HP: $e');
      return false;
    });
  }

  /// Pesan di layar. Tanpa layar (tes tanpa binding) cukup dicatat.
  void _notice(String text, {Object? error, VoidCallback? retry, Duration duration = const Duration(seconds: 6)}) {
    try {
      showSyncMessage(text, error: error, retry: retry, duration: duration);
    } catch (e) {
      debugPrint('$text ($e)');
    }
  }

  /// Lupakan semua catatan trip [id] di store ini (trip sudah bukan milik/anggota akun ini).
  /// Juga dikeluarkan dari [_owned], supaya hilangnya trip dari daftar tidak pernah menghapus dokumennya.
  void _forget(String id) {
    _saved.remove('trips/$id');
    _owned.remove(id);
    _existing.remove(id);
    _serverMembers.remove(id);
    _tooLargeShown.remove('trips/$id');
  }

  /// Trip yang sedang dikonversi (lihat [_convertInvites]).
  final Set<String> _converting = {};

  /// Pemilik: entri legacyMembers yang punya invitedUid (cara sementara) diubah jadi undangan di invites/
  /// (kalau belum ada) dan dihapus dari legacyMembers, dalam SATU transaksi dengan cek version (ini
  /// perubahan data anggota). Isi yang dipakai diambil dari server di dalam transaksi.
  /// invites/ belum aktif (ditolak), bentrok, atau offline: entri sementara dibiarkan, tanpa pesan.
  Future<void> _convertInvites(Trip t) async {
    if (t.ownerId != uid || app.roleOf(t) != MemberRole.owner) return;
    if (!t.members.any((m) => m.uid == null && m.invitedUid != null)) return;
    if (!_current || !_converting.add(t.id)) return;
    final key = 'trips/${t.id}';
    final ref = _trips.doc(t.id);
    final converted = <String>{};
    var next = t.version;
    try {
      await _db.runTransaction((tx) async {
        converted.clear();
        final snap = await tx.get(ref);
        final m = snap.data();
        final current = (m?['version'] as num?)?.toInt();
        if (m == null || current == null || current != t.version) throw const TripConflictException();
        final legacy = _maps(m['legacyMembers']);
        final invited = [for (final x in legacy) if (x['invitedUid'] is String) x];
        if (invited.isEmpty) return;
        final refs = [for (final x in invited) _db.collection('invites').doc(TripInvite.docId(t.id, x['invitedUid'] as String))];
        final existing = [for (final r in refs) await tx.get(r)];
        for (var k = 0; k < invited.length; k++) {
          final x = invited[k];
          converted.add(x['invitedUid'] as String);
          if (existing[k].exists) continue;
          tx.set(
            refs[k],
            inviteDoc(
              TripInvite(
                tripId: t.id,
                tripTitle: m['title'] as String? ?? t.title,
                fromUid: uid,
                fromName: app.me.name,
                toUid: x['invitedUid'] as String,
                role: x['role'] == MemberRole.editor.name ? MemberRole.editor : MemberRole.viewer,
                toName: x['name'] as String? ?? 'Anggota',
                toHandle: x['handle'] as String? ?? '',
                toTint: (x['tint'] as num?)?.toInt() ?? 0,
              ),
            ),
          );
        }
        next = current + 1;
        tx.update(ref, {
          'legacyMembers': [for (final x in legacy) if (!converted.contains(x['invitedUid'])) x],
          'version': next,
          'updatedAt': fs.FieldValue.serverTimestamp(),
        });
      });
      if (converted.isEmpty || !_current) return;
      final role = app.roleOf(t);
      final wasSaved = _saved[key] == _text(t, role);
      t.members = [for (final x in t.members) if (!(x.uid == null && converted.contains(x.invitedUid))) x];
      t.version = next;
      _serverMembers[t.id] = _membersText(t);
      // Isi trip tidak diubah transaksi ini: catatan pembanding hanya diperbarui kalau tadinya sudah sama.
      if (wasSaved) _saved[key] = _text(t, role)!;
      app.touch();
    } catch (e) {
      debugPrint('Undangan sementara di trip ${t.id} belum diubah: $e');
    } finally {
      _converting.remove(t.id);
    }
  }

  // ---------------------------------------------------------------- CENTANG PACKING

  /// Centang packing list akun ini: trips/{tripId}/packChecks/{uid} berisi `ids` (id barang) dan updatedAt.
  /// Terpisah dari dokumen trip, jadi mencentang tidak menaikkan version dan tidak bentrok dengan simpanan editor.
  fs.DocumentReference<_Json> _checks(String tripId) => _trips.doc(tripId).collection('packChecks').doc(uid);

  Future<void> _loadChecks(List<Trip> trips, Map<String, _Json> local) =>
      Future.wait([for (final t in trips) _loadChecksOf(t, local[t.id])]);

  /// Urutan sumber: dokumen packChecks (server atau cache Firestore), salinan offline di HP, lalu centang
  /// format lama (hanya pemilik; sudah terisi dari dokumen trip). Kalau server memastikan dokumennya belum ada,
  /// centang yang dipakai ditulis sekali; centang format lama milik pemilik dianggap sudah dipindah.
  Future<void> _loadChecksOf(Trip t, _Json? local) async {
    fs.DocumentSnapshot<_Json>? snap;
    try {
      snap = await _checks(t.id).get().timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('Centang packing ${t.id} belum bisa dimuat: $e');
    }
    final ids = snap?.data()?['ids'];
    if (ids is List) {
      t.packChecked
        ..clear()
        ..addAll(ids.whereType<String>());
      return;
    }
    final saved = local?['packChecked'];
    if (saved is List) {
      t.packChecked
        ..clear()
        ..addAll(saved.whereType<String>());
    }
    final absent = snap != null && !snap.exists && !snap.metadata.isFromCache;
    if (!absent || t.packChecked.isEmpty || !_current) return;
    try {
      await _checks(t.id).set(_checksDoc(t)).timeout(const Duration(seconds: 10));
      // Pindah selesai: 'done' lama tidak dibaca lagi dan ditulis false pada simpan trip berikutnya.
      if (t.ownerId == null || t.ownerId == uid) {
        for (final i in t.packItems) {
          i.legacyDone = false;
        }
      }
    } catch (e) {
      debugPrint('Centang packing ${t.id} belum dipindah: $e');
    }
  }

  _Json _checksDoc(Trip t) => {'ids': t.packChecked.toList()..sort(), 'updatedAt': fs.FieldValue.serverTimestamp()};

  /// Simpan centang akun ini (semua peran, termasuk viewer). Trip yang belum pernah ditulis ke server menunggu
  /// tulisan pertamanya, karena rules memeriksa keanggotaan dari dokumen trip. Offline: diantre SDK Firestore,
  /// dan centangnya tetap ada di HP serta salinan offline. Ditolak (mis. rules belum aktif): hanya dicatat.
  void savePackChecks(Trip t) {
    if (!_current || _deleted.contains(t.id)) return;
    final doc = _checksDoc(t);
    Future<void> write() => _checks(t.id).set(doc);
    final first = _existing.contains(t.id) ? null : _writing[t.id];
    (first == null ? write() : first.catchError((_) {}).then((_) => write()))
        .catchError((Object e) => debugPrint('Centang packing ${t.id} belum tersimpan: $e'));
  }

  // ---------------------------------------------------------------- SIMPAN

  /// Isi yang akan ditulis akun ini, sebagai teks pembanding. Null = akun ini tidak menulis (viewer).
  String? _text(Trip t, MemberRole role) => switch (role) {
    MemberRole.owner => jsonEncode(_sorted({..._tripContent(t), ..._membership(t)})),
    MemberRole.editor => jsonEncode(_sorted(_tripContent(t))),
    MemberRole.viewer => null,
  };

  void _save() {
    // Setelah logout atau hapus akun, jangan menulis apa pun lagi atas nama akun ini.
    if (app.uid != uid || !app.loggedIn) return;

    // Draft: tetap di users/{uid}/drafts.
    final drafts = {for (final d in app.drafts) 'drafts/${d.id}': _draftTo(d)};
    for (final e in drafts.entries) {
      final text = jsonEncode(_sorted(e.value));
      if (_saved[e.key] == text) continue;
      _saved[e.key] = text;
      final what = _draftName(e.key);
      // Terlalu besar: tidak dikirim (server pasti menolak). Dicoba lagi setelah isinya berubah.
      if (!fitsInDoc(text)) {
        _reportTooLarge(e.key, what);
        continue;
      }
      _tooLargeShown.remove(e.key);
      _run(e.key, _userCol('drafts').doc(e.key.split('/').last).set(e.value), what: what);
    }

    // Trip: hanya yang boleh ditulis akun ini. Viewer tidak pernah menulis, jadi trip bersama
    // tidak pernah tersalin ke tempat lain.
    final seen = <String>{};
    for (final t in app.trips) {
      final key = 'trips/${t.id}';
      seen.add(key);
      if (_deleted.contains(t.id)) continue; // sedang dihapus lewat deleteTrip: tidak ditulis, tidak dihapus dua kali
      final role = app.roleOf(t);
      if (role == MemberRole.owner) {
        t.ownerId ??= uid;
        _owned.add(t.id);
      }
      final text = _text(t, role);
      if (text == null || _saved[key] == text) continue;
      _saved[key] = text;
      // Terlalu besar: tidak dikirim (server pasti menolak). Dicoba lagi setelah isinya berubah.
      if (!fitsInDoc(text)) {
        _reportTooLarge(key, 'Trip "${t.title}"');
        continue;
      }
      _tooLargeShown.remove(key);
      _queue(t, role).catchError((Object e) {
        // Bentrok (termasuk permission-denied, lihat _write): muat ulang, jangan diulang terus.
        if (e is TripConflictException) return _onConflict(t);
        if (_saved[key] == text) _saved.remove(key); // coba lagi pada perubahan berikutnya
        if (isTooLarge(e)) _reportTooLarge(key, 'Trip "${t.title}"');
        debugPrint('Gagal menyimpan $key: $e');
      });
    }
    _saveOffline();
    _writeSeen();

    // Yang hilang dari memori. Trip hanya dihapus dari server kalau milik akun ini.
    for (final key in _saved.keys.where((k) => !drafts.containsKey(k) && !seen.contains(k)).toList()) {
      _saved.remove(key);
      final id = key.split('/').last;
      if (key.startsWith('drafts/')) {
        // Draft yang dipublish dihapus bersama proses publish, supaya tidak hilang kalau publish gagal.
        if (app.itineraries.any((x) => x.id == id)) continue;
        _run(key, _userCol('drafts').doc(id).delete());
      } else if (_owned.remove(id)) {
        // Centang sendiri dihapus dulu (rules memeriksa keanggotaan dari dokumen trip, jadi harus sebelum tripnya).
        // Centang anggota lain tidak bisa dihapus dari HP ini: tertinggal tanpa trip dan tidak bisa dibaca siapa pun.
        _checks(id).delete().catchError((Object e) => debugPrint('Centang packing $id tidak dihapus: $e'));
        _split.deleteAll(id);
        _run(key, _trips.doc(id).delete());
      }
    }
  }

  /// Salinan offline di HP untuk trip yang ditandai "Simpan untuk offline" (semua peran, termasuk viewer).
  /// Formatnya sama dengan dokumen trips/{id}: isi + data anggota + version, supaya trip bersama
  /// yang dipulihkan dari salinan ini tetap punya pemilik dan peran yang benar.
  void _saveOffline() {
    final prefs = _prefs;
    if (prefs == null) return;
    final copy = {
      for (final t in app.trips.where((t) => t.offline))
        t.id: {
          ..._tripContent(t),
          ..._membership(t),
          'version': t.version,
          'packChecked': t.packChecked.toList()..sort(),
          // Split budget (subkoleksi) ikut disimpan, termasuk catatan yang masih antre dikirim.
          'split': t.split.toJson(),
        },
    };
    final text = jsonEncode(_sorted(copy));
    if (text == _offlineSaved) return;
    _offlineSaved = text;
    OfflineTrips.write(prefs, uid, copy).catchError((Object e) {
      _offlineSaved = null;
      debugPrint('Gagal menyimpan salinan offline: $e');
    });
  }

  /// Tulis trip sekarang juga dan tunggu hasil server (dipakai Customize lewat AppState.saveTripPlan).
  /// Melempar [TripConflictException] kalau trip sudah diubah orang lain.
  Future<void> saveNow(Trip t) async {
    final role = app.roleOf(t);
    final text = _text(t, role);
    if (text == null) throw StateError('Akun ini hanya bisa melihat trip ini.');
    final key = 'trips/${t.id}';
    final before = _saved[key];
    _saved[key] = text;
    try {
      await _queue(t, role);
    } catch (_) {
      // Jadwal di memori dikembalikan oleh pemanggil, jadi catatan pembanding juga dikembalikan.
      if (_saved[key] == text) before == null ? _saved.remove(key) : _saved[key] = before;
      rethrow;
    }
  }

  /// Antre per trip: tulisan berikutnya menunggu tulisan sebelumnya selesai.
  Future<void> _queue(Trip t, MemberRole role) {
    final job = (_writing[t.id] ?? Future<void>.value()).catchError((_) {}).then((_) => _write(t, role));
    _writing[t.id] = job;
    job.then((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_writing[t.id], job)) _writing.remove(t.id);
    });
    return job;
  }

  /// Tulis [t]. Melempar [TripConflictException] kalau version di server berbeda, trip sudah tidak ada,
  /// atau server menolak (permission-denied, mis. peran berubah atau dikeluarkan dari trip).
  Future<void> _write(Trip t, MemberRole role) async {
    if (_deleted.contains(t.id)) return; // dihapus pemiliknya (akun ini) selagi tulisan ini antre
    final ref = _trips.doc(t.id);
    final content = _tripContent(t);
    final members = role == MemberRole.owner ? _membership(t) : null;
    // Ukuran dihitung dengan isi lengkap (origin dan fromId tetap ada di dokumen server).
    if (!fitsInDoc({...content, ...?members})) throw const DocumentTooLargeException();
    // Update trip yang sudah ada: tanpa origin dan fromId. Keduanya hanya ditulis saat create
    // (rules keepOnceSet: sekali terisi tidak boleh berubah, dibandingkan persis).
    final changes = _withoutOrigin(content);

    if (members != null && !_existing.contains(t.id)) {
      // Create pertama (trip baru di sesi ini, mis. hasil adopt): set biasa, tetap antre di SDK saat offline.
      // Id trip baru, jadi tidak menimpa trip lain.
      final next = t.version + 1;
      await ref.set({...content, ...members, 'version': next, 'updatedAt': fs.FieldValue.serverTimestamp()});
      t.version = next;
      _existing.add(t.id);
      _serverMembers[t.id] = jsonEncode(_sorted(members));
      return;
    }

    // Data anggota hanya dikirim kalau diubah lewat kelola anggota (berbeda dari yang terakhir diketahui
    // sama dengan server).
    final membersText = members == null ? null : jsonEncode(_sorted(members));
    final sendMembers = membersText != null && membersText != _serverMembers[t.id];

    if (members != null && !sendMembers && !app.isShared(t)) {
      // Trip pribadi, anggota tidak diubah: update biasa berisi isi saja (tetap antre di SDK saat offline).
      // Tanpa data anggota, jadi tidak bisa menghapus anggota yang baru bergabung di server; kalau ada,
      // tulisan transaksi berikutnya bentrok lalu memuat ulang.
      try {
        await ref.update({...changes, 'version': fs.FieldValue.increment(1), 'updatedAt': fs.FieldValue.serverTimestamp()});
        t.version += 1;
        return;
      } on fs.FirebaseException catch (e) {
        if (isPermissionDenied(e)) throw const TripConflictException();
        if (e.code != 'not-found') rethrow;
        // Dokumen tidak ada: dibuat lewat transaksi di bawah.
      }
    }

    // Trip bersama, atau anggota diubah: tolak kalau server sudah di versi lain.
    var next = t.version;
    var recreated = false;
    try {
      await _db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        if (!snap.exists && _deleted.contains(t.id)) return; // baru saja dihapus akun ini: jangan dibuat ulang
        if (!snap.exists && members != null) {
          // Pemilik, dokumen tidak ada di server (mis. trip dari salinan offline): dibuat ulang seperti trip baru
          // (sesuai rules create): version 1, anggota hanya pemilik. Anggota lama harus diundang lagi.
          // Transaksi memastikan dokumennya memang belum ada, jadi tidak ada yang tertimpa.
          next = 1;
          recreated = true;
          tx.set(ref, {...content, ..._ownerOnly(members), 'version': next, 'updatedAt': fs.FieldValue.serverTimestamp()});
          return;
        }
        final current = (snap.data()?['version'] as num?)?.toInt();
        if (current == null || current != t.version) throw const TripConflictException();
        next = current + 1;
        tx.update(ref, {...changes, if (sendMembers) ...?members, 'version': next, 'updatedAt': fs.FieldValue.serverTimestamp()});
      });
    } catch (e) {
      if (isPermissionDenied(e)) throw const TripConflictException();
      rethrow;
    }
    t.version = next;
    if (recreated) {
      // Di HP juga tinggal pemilik (dan anggota lama tanpa UID), sama dengan dokumen yang baru dibuat.
      final key = 'trips/${t.id}';
      final wasSaved = _saved[key] == _text(t, role);
      t.members = [for (final m in t.members) if (m.uid == null || m.uid == uid) m];
      _serverMembers[t.id] = _membersText(t);
      if (wasSaved) _saved[key] = _text(t, role)!;
      return;
    }
    if (membersText != null) _serverMembers[t.id] = membersText;
  }

  /// Data anggota [m] (hasil [_membership]) dengan pemilik saja; legacyMembers tetap.
  _Json _ownerOnly(_Json m) {
    final owner = m['ownerId'] as String;
    final info = (m['memberInfo'] as Map)[owner] ?? {'name': app.me.name, 'handle': app.me.handle, 'tint': app.me.tint, 'joined': null};
    return {
      ...m,
      'memberIds': [owner],
      'roles': {owner: MemberRole.owner.name},
      'memberInfo': {owner: info},
    };
  }

  /// Simpan otomatis (di luar Customize) ditolak karena bentrok: beri tahu, lalu muat versi terbaru.
  /// Termasuk ditolak permission-denied (lihat _write): muat ulang dulu, bisa jadi hanya peran yang turun.
  /// Trip dibuang hanya kalau muat ulang itu sendiri ditolak atau tripnya tidak ada ([reload]).
  ///
  /// Trip pribadi milik sendiri TIDAK dimuat ulang: tidak ada orang lain yang mengubahnya, jadi isi di HP
  /// (mis. hasil Customize) adalah yang terbaru. Isinya dipertahankan dan dikirim lagi pada simpan berikutnya.
  Future<void> _onConflict(Trip t) async {
    if (app.roleOf(t) == MemberRole.owner && !app.isShared(t)) {
      _saved.remove('trips/${t.id}');
      if (_keptShown.add(t.id)) {
        _notice('Perubahan di trip "${t.title}" belum tersimpan ke server. Isinya tetap ada di HP dan dikirim lagi otomatis.');
      }
      return;
    }
    try {
      // Trip bersama: perubahan ini memang tidak bisa dikirim tanpa menimpa anggota lain.
      await reload(t, discardLocal: true);
      app.touch();
    } catch (e) {
      debugPrint('Gagal memuat ulang trip ${t.id}: $e');
    }
    if (!app.trips.contains(t)) return; // dibuang: pesannya sudah tampil
    _notice(
      'Perubahan di trip "${t.title}" belum tersimpan karena trip baru saja diubah anggota lain atau aksesmu berubah. Trip dimuat ulang ke versi terbaru, silakan ulangi perubahanmu.',
      duration: const Duration(seconds: 8),
    );
  }

  /// Trip pribadi yang tulisannya ditolak dan sudah diberi tahu (sekali per trip).
  final Set<String> _keptShown = {};

  void _run(String key, Future<void> job, {String? what}) {
    job.catchError((Object e) {
      _saved.remove(key); // coba lagi pada perubahan berikutnya
      if (what != null && isTooLarge(e)) _reportTooLarge(key, what);
      debugPrint('Gagal menyimpan $key: $e');
    });
  }

  /// Dokumen yang sudah diberi tahu terlalu besar (sekali saja, sampai ukurannya muat lagi).
  final Set<String> _tooLargeShown = {};

  /// Beri tahu pengguna bahwa [what] tidak tersimpan karena terlalu besar. Dulu kegagalan ini diam-diam.
  void _reportTooLarge(String key, String what) {
    if (!_tooLargeShown.add(key)) return;
    showSyncMessage('$what belum tersimpan ke server. ${DocumentTooLargeException.message}', duration: const Duration(seconds: 10));
  }

  String _draftName(String key) {
    final id = key.split('/').last;
    final title = app.drafts.where((d) => d.id == id).firstOrNull?.title.trim() ?? '';
    return title.isEmpty ? 'Draft' : 'Draft "$title"';
  }

  /// True kalau isi [t] yang akan ditulis akun ini melebihi batas ukuran satu dokumen (dipakai Customize).
  bool tooLarge(Trip t) {
    final text = _text(t, app.roleOf(t));
    return text != null && !fitsInDoc(text);
  }

  // ---------------------------------------------------------------- ANGGOTA

  /// [_membership] sebagai teks pembanding (lihat [_serverMembers]).
  String _membersText(Trip t) => jsonEncode(_sorted(_membership(t)));

  /// ownerId, memberIds, roles, memberInfo, legacyMembers. Hanya ditulis owner.
  _Json _membership(Trip t) {
    final owner = t.ownerId ?? uid;
    final roles = <String, String>{owner: MemberRole.owner.name};
    final info = <String, _Json>{};
    final legacy = <_Json>[];
    _Json show(Member m) => {'name': m.name, 'handle': m.handle, 'tint': m.tint, 'joined': m.joined};
    for (final m in t.members) {
      final id = m.uid ?? (m.role == MemberRole.owner ? owner : null);
      if (id == null) {
        legacy.add({...show(m), 'role': m.role.name, if (m.invitedUid != null) 'invitedUid': m.invitedUid});
        continue;
      }
      roles[id] = id == owner ? MemberRole.owner.name : m.role.name;
      info[id] = show(m);
    }
    if (!info.containsKey(owner) && owner == uid) {
      info[owner] = {'name': app.me.name, 'handle': app.me.handle, 'tint': app.me.tint, 'joined': null};
    }
    return {
      'ownerId': owner,
      'memberIds': [owner, for (final id in roles.keys) if (id != owner) id],
      'roles': roles,
      'memberInfo': info,
      'legacyMembers': legacy,
    };
  }
}

/// Grup packing list. Barang lama tanpa id diberi [legacyPackId], yang sama di semua HP.
PackGroup _packGroupFrom(_Json g) {
  final name = g['name'] as String;
  final seen = <String, int>{};
  return PackGroup(name, [
    for (final i in _maps(g['items']))
      PackItem(
        i['name'] as String,
        i['done'] as bool? ?? false,
        i['id'] as String? ?? legacyPackId(name, i['name'] as String, seen.update(i['name'] as String, (n) => n + 1, ifAbsent: () => 0)),
      ),
  ]);
}

/// Trip dari dokumen trips/{id} (format baru).
Trip _tripFromDoc(String id, _Json m, AppState app) {
  final t = _tripFrom(id, m, app)
    ..ownerId = m['ownerId'] as String?
    ..version = (m['version'] as num?)?.toInt() ?? 0;
  // Centang format lama milik pemilik trip, bukan milik anggota lain.
  if (t.ownerId != null && t.ownerId != app.uid) t.packChecked.clear();
  final roles = Map<String, dynamic>.from(m['roles'] as Map? ?? const {});
  final info = Map<String, dynamic>.from(m['memberInfo'] as Map? ?? const {});
  t.members = [
    for (final uid in _strings(m['memberIds']))
      if (roles[uid] is String) _memberFrom(uid, roles[uid] as String, info[uid] as Map?),
    // Anggota lama tanpa UID: hanya untuk tampilan ("belum terhubung"). Dengan invitedUid: diundang, belum bergabung.
    for (final x in _maps(m['legacyMembers']))
      Member(
        name: x['name'] as String? ?? 'Anggota',
        handle: x['handle'] as String? ?? '',
        role: MemberRole.values.asNameMap()[x['role']] ?? MemberRole.viewer,
        tint: (x['tint'] as num?)?.toInt() ?? 0,
        joined: x['joined'] as String?,
        invitedUid: x['invitedUid'] as String?,
      ),
  ];
  return t;
}

Member _memberFrom(String uid, String role, Map? info) => Member(
  uid: uid,
  name: info?['name'] as String? ?? 'Anggota',
  handle: info?['handle'] as String? ?? '',
  role: MemberRole.values.asNameMap()[role] ?? MemberRole.viewer,
  tint: (info?['tint'] as num?)?.toInt() ?? 0,
  joined: info?['joined'] as String?,
);

/// Ganti isi [t] dengan [src] (muat ulang) tanpa mengganti objeknya.
void _assign(Trip t, Trip src) {
  t
    ..title = src.title
    ..city = src.city
    ..region = src.region
    ..start = src.start
    ..cover = src.cover
    ..plan = src.plan
    ..from = src.from ?? (t.from != null && t.from!.id == (src.origin?.itineraryId ?? src.fromId) ? t.from : null)
    ..fromId = src.fromId ?? t.fromId
    ..origin = src.origin
    ..desc = src.desc
    ..dayTitles = src.dayTitles
    ..members = src.members
    ..expenses = src.expenses
    ..packing = src.packing
    ..checkins = src.checkins
    ..photos = src.photos
    ..journal = src.journal
    ..story = src.story
    ..offline = src.offline
    ..offlineSize = src.offlineSize
    ..syncedAt = src.syncedAt
    ..remindDayBefore = src.remindDayBefore
    ..remindEach = src.remindEach
    ..remindOffset = src.remindOffset
    ..ownerId = src.ownerId
    ..version = src.version;
  t.settled
    ..clear()
    ..addAll(src.settled);
}

/// Urutan field dari Firestore tidak tetap, jadi disamakan dulu sebelum dibandingkan.
Object? _sorted(Object? v) => switch (v) {
  Map map => {for (final k in map.keys.map((k) => '$k').toList()..sort()) k: _sorted(map[k])},
  List list => [for (final x in list) _sorted(x)],
  _ => v,
};

/// Membuat satu dokumen dengan satu jatah foto (batas dokumen Firestore 1 MiB).
_Json _withPhotos(_Json Function(PhotoBudget photos) build) => build(PhotoBudget());

// Firestore tidak menerima array di dalam array, jadi tiap hari dibungkus map.
List<_Json> _planTo(List<List<Stop>> plan, [PhotoBudget? photos]) => [
  for (final day in plan) {'stops': day.map((s) => stopToMap(s, photos)).toList()},
];

List<List<Stop>> _planFrom(Object? v) => [
  for (final day in _maps(v)) _maps(day['stops']).map(stopFromMap).toList(),
];

List<_Json> _maps(Object? v) => [for (final x in v as List? ?? const []) Map<String, dynamic>.from(x as Map)];

List<String> _strings(Object? v) => List<String>.from(v as List? ?? const []);

_Json _draftTo(Itinerary d) => _withPhotos((photos) => {
  'title': d.title,
  'city': d.city,
  'region': d.region,
  'days': d.days,
  'cover': d.cover,
  'coverData': encodePhoto(d.cover, photos),
  // Draft hanya dibaca pemiliknya, jadi path video di HP ikut disimpan sampai videonya terunggah.
  'video': d.video,
  'music': d.music?.toMap(),
  'tags': d.tags,
  'desc': d.desc,
  'dayTitles': d.dayTitles,
  'lodging': d.lodging,
  if (d.isPaid) 'price': d.price,
  'plan': _planTo(d.plan, photos),
  // Draft dari trip hasil adopt: kredit, patokan pembanding (array dalam array dibungkus map), trip sumber.
  if (d.basedOn != null) 'basedOn': d.basedOn!.toMap(),
  if (d.baseline != null) 'baseline': [for (final day in d.baseline!) {'keys': day}],
  if (d.sourceTripId != null) 'sourceTripId': d.sourceTripId,
  if (d.sourceTripKey != null) 'sourceTripKey': d.sourceTripKey,
});

/// Kebalikan bagian 'baseline' di [_draftTo]. Rusak = null (draft tetap termuat, tapi tidak lolos cek publish).
List<List<String>>? _baselineFrom(Object? v) {
  if (v == null) return null;
  try {
    return [for (final day in _maps(v)) _strings(day['keys'])];
  } catch (_) {
    return null;
  }
}

Itinerary _draftFrom(String id, _Json m, Creator me) => Itinerary(
  id: id,
  title: m['title'] as String,
  city: m['city'] as String,
  region: m['region'] as String,
  days: (m['days'] as num).toInt(),
  cover: restorePhoto(m['cover'] as String?, m['coverData'] as String?),
  video: m['video'] as String?,
  music: PostMusic.fromMap(m['music']),
  creator: me,
  tags: _strings(m['tags']),
  desc: m['desc'] as String,
  dayTitles: _strings(m['dayTitles']),
  lodging: (m['lodging'] as num).toInt(),
  price: (m['price'] as num?)?.toInt() ?? 0,
  plan: _planFrom(m['plan']),
  isDraft: true,
  basedOn: ItineraryCredit.fromMap(m['basedOn']),
  baseline: _baselineFrom(m['baseline']),
  sourceTripId: m['sourceTripId'] as String?,
  sourceTripKey: m['sourceTripKey'] as String?,
);

/// Isi trip (semua kecuali data anggota). Ini juga satu-satunya bagian yang boleh ditulis editor.
/// Anggota disimpan terpisah lewat TripStore._membership (hanya owner).
_Json _tripContent(Trip t) => _withPhotos((photos) => {
  'title': t.title,
  'city': t.city,
  'region': t.region,
  'start': t.start?.millisecondsSinceEpoch,
  'cover': t.cover,
  'coverData': encodePhoto(t.cover, photos),
  'fromId': t.from?.id ?? t.fromId ?? t.origin?.itineraryId,
  if (t.origin != null) 'origin': _originTo(t.origin!),
  'desc': t.desc,
  'dayTitles': t.dayTitles,
  'plan': _planTo(t.plan, photos),
  'expenses': [
    for (final e in t.expenses)
      {'id': e.id, 'name': e.name, 'cat': e.cat.name, 'amount': e.amount, 'by': e.by, 'day': e.day, 'time': e.time, 'receipt': e.receipt},
  ],
  'packing': [
    for (final g in t.packing)
      {
        'name': g.name,
        'items': [
          // 'done' tetap ditulis (centang format lama) supaya HP dengan kode lama masih bisa membaca trip ini.
          for (final i in g.items) {'id': i.id, 'name': i.name, 'done': i.legacyDone},
        ],
      },
  ],
  'checkins': t.checkins,
  'photos': [
    for (final p in t.photos) {'src': p.src, 'day': p.day, 'caption': p.caption, 'time': p.time, 'public': p.publicVisible},
  ],
  'journal': {
    for (final e in t.journal.entries) '${e.key}': {'title': e.value.title, 'text': e.value.text, 'photos': e.value.photos},
  },
  'story': t.story,
  'settled': t.settled.toList(),
  'offline': t.offline,
  'offlineSize': t.offlineSize,
  'syncedAt': t.syncedAt,
  'remindDayBefore': t.remindDayBefore,
  'remindEach': t.remindEach,
  'remindOffset': t.remindOffset,
});

/// [_tripContent] tanpa asal trip (origin, fromId): isi untuk update trip yang sudah ada.
_Json _withoutOrigin(_Json content) => {...content}
  ..remove('origin')
  ..remove('fromId');

/// Snapshot itinerary asal ([TripOrigin]). Tiap hari dibungkus map karena Firestore
/// tidak mengizinkan array di dalam array (sama seperti 'plan').
_Json _originTo(TripOrigin o) => {
  'itineraryId': o.itineraryId,
  'title': o.title,
  'creatorId': o.creatorId,
  'creatorName': o.creatorName,
  'creatorHandle': o.creatorHandle,
  'creatorTint': o.creatorTint,
  'adoptedAt': o.adoptedAt.millisecondsSinceEpoch,
  'days': [
    for (final d in o.days)
      {
        'stops': [
          for (final s in d) {'key': s.key, 'start': s.start, 'end': s.end},
        ],
      },
  ],
};

/// Kebalikan [_originTo]. Tidak ada atau rusak = tanpa snapshot; trip tetap termuat.
TripOrigin? _originFrom(Object? v) {
  if (v is! Map) return null;
  try {
    return TripOrigin(
      itineraryId: v['itineraryId'] as String,
      title: v['title'] as String,
      creatorId: v['creatorId'] as String,
      creatorName: v['creatorName'] as String,
      creatorHandle: v['creatorHandle'] as String,
      creatorTint: (v['creatorTint'] as num).toInt(),
      adoptedAt: DateTime.fromMillisecondsSinceEpoch((v['adoptedAt'] as num).toInt()),
      days: [
        for (final d in _maps(v['days'])) [for (final s in _maps(d['stops'])) OriginStop(s['key'] as String, s['start'] as String, s['end'] as String)],
      ],
    );
  } catch (e) {
    debugPrint('Snapshot itinerary asal tidak bisa dibaca: $e');
    return null;
  }
}

/// Trip dari dokumen format lama (users/{uid}/trips, dengan field 'members' tanpa UID).
/// Dipakai juga oleh [_tripFromDoc] untuk isi trip (dokumen baru tidak punya 'members').
Trip _tripFrom(String id, _Json m, AppState app) {
  final start = m['start'] as num?;
  final trip = Trip(
    id: id,
    title: m['title'] as String,
    city: m['city'] as String,
    region: m['region'] as String,
    start: start == null ? null : DateTime.fromMillisecondsSinceEpoch(start.toInt()),
    cover: restorePhoto(m['cover'] as String?, m['coverData'] as String?),
    from: app.itineraries.where((x) => x.id == m['fromId']).firstOrNull,
    origin: _originFrom(m['origin']),
    fromId: m['fromId'] is String ? m['fromId'] as String : null,
    desc: m['desc'] as String,
    dayTitles: _strings(m['dayTitles']),
    plan: _planFrom(m['plan']),
    members: [
      for (final x in _maps(m['members']))
        Member(
          name: x['name'] as String,
          handle: x['handle'] as String,
          role: MemberRole.values.byName(x['role'] as String),
          tint: (x['tint'] as num).toInt(),
          joined: x['joined'] as String?,
        ),
    ],
    expenses: [
      for (final x in _maps(m['expenses']))
        Expense(
          id: x['id'] as String,
          name: x['name'] as String,
          cat: ExpenseCat.values.byName(x['cat'] as String),
          amount: (x['amount'] as num).toInt(),
          by: x['by'] as String,
          day: (x['day'] as num).toInt(),
          time: x['time'] as String,
          receipt: x['receipt'] as String?,
        ),
    ],
    packing: [
      for (final g in _maps(m['packing']))
        _packGroupFrom(g),
    ],
    checkins: Map<String, String>.from(m['checkins'] as Map? ?? const {}),
    photos: [
      for (final p in _maps(m['photos']))
        TripPhoto(
          src: p['src'] as String,
          day: (p['day'] as num).toInt(),
          caption: p['caption'] as String,
          time: p['time'] as String,
          publicVisible: p['public'] as bool,
        ),
    ],
    journal: {
      for (final e in (m['journal'] as Map? ?? const {}).entries)
        int.parse(e.key as String): JournalEntry(
          title: (e.value as Map)['title'] as String,
          text: (e.value as Map)['text'] as String,
          photos: _strings((e.value as Map)['photos']),
        ),
    },
    story: m['story'] as String,
    offline: m['offline'] as bool,
    offlineSize: (m['offlineSize'] as num).toInt(),
    syncedAt: m['syncedAt'] as String?,
    remindDayBefore: m['remindDayBefore'] as bool,
    remindEach: m['remindEach'] as bool,
    remindOffset: (m['remindOffset'] as num).toInt(),
  );
  trip.settled.addAll(_strings(m['settled']));
  return trip;
}
