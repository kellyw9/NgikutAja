import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs; // diberi prefix: ada class Transaction juga di models.dart
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart'
    show BorderRadius, EdgeInsets, GlobalKey, RoundedRectangleBorder, ScaffoldMessengerState, SnackBar, SnackBarAction, SnackBarBehavior, Text, VoidCallback;

import '../../core/colors.dart';

import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/profile_directory.dart';
import 'doc_size.dart';
import 'payment_api.dart';
import 'photo_codec.dart';

/// Dipasang di MaterialApp supaya pesan penyimpanan bisa tampil di halaman mana pun.
final syncMessengerKey = GlobalKey<ScaffoldMessengerState>();

typedef _Doc = fs.DocumentSnapshot<Map<String, dynamic>>;

/// Alasan gagal untuk pengguna. Detail teknis (kode error, stack) hanya masuk log.
String serverReason(Object e) {
  if (isTooLarge(e)) return DocumentTooLargeException.message;
  if (e is TimeoutException) return 'Koneksi ke server terlalu lama.';
  if (e is fs.FirebaseException) {
    switch (e.code) {
      case 'unavailable':
      case 'deadline-exceeded':
        return 'Server tidak bisa dihubungi. Cek koneksi internet.';
      case 'permission-denied':
      case 'unauthenticated':
        return 'Server menolak akses ke data ini.';
    }
  }
  return 'Terjadi kesalahan di server.';
}

/// Satu pesan di bawah layar. Pesan baru menggantikan yang lama, tidak mengantre.
/// Firestore menolak karena izin (biasanya akun belum atau sudah tidak login).
bool isPermissionDenied(Object e) => e is fs.FirebaseException && e.code == 'permission-denied';

void showSyncMessage(String message, {Object? error, VoidCallback? retry, Duration duration = const Duration(seconds: 6)}) {
  debugPrint(error == null ? message : '$message ($error)');
  final m = syncMessengerKey.currentState;
  if (m == null) return;
  m.removeCurrentSnackBar();
  m.showSnackBar(
    // Mengambang seperti showNgSnack: berada di atas navigasi bawah dan bilah navigasi HP,
    // tidak membentang penuh menutupi konten (mis. pesan gagal memuat saat masuk sebagai tamu).
    SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      margin: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.card)),
      content: Text(message),
      duration: duration,
      action: retry == null ? null : SnackBarAction(label: 'Coba lagi', textColor: AppColors.yellow, onPressed: retry),
    ),
  );
}

/// Baca dan tulis data per akun: itinerary, follow, wishlist, dan pembelian.
class DataService {
  DataService(
    this.uid, {
    fs.FirebaseFirestore? db,
    Future<String?> Function()? idToken,
    Future<String> Function({required String orderId, required String idToken})? snap,
  }) : _db = db ?? fs.FirebaseFirestore.instance,
       _idToken = idToken ?? (() async => FirebaseAuth.instance.currentUser?.getIdToken()),
       _snap = snap ?? createSnap;
  final String uid;
  final fs.FirebaseFirestore _db;

  /// Token login untuk backend pembayaran, dan pemanggil `/api/snap`. Bisa diganti di tes.
  final Future<String?> Function() _idToken;
  final Future<String> Function({required String orderId, required String idToken}) _snap;

  /// Pemantau angka adopsi. Hanya satu set yang aktif, milik akun yang sedang masuk.
  static final List<StreamSubscription<Object?>> _watchers = [];

  fs.CollectionReference<Map<String, dynamic>> _sub(String user, String name) => _db.collection('users').doc(user).collection(name);

  /// Simpan setiap aksi pengguna di aplikasi ke Firestore.
  void connect(AppState app) {
    _app = app;
    app.onPublished = (it) => _publishAndReport(app, it);
    app.onVideoUploaded = (it) => _run(() => _db.collection('itineraries').doc(it.id).update({'video': it.video, 'cover': it.cover}));
    app.onFollowChanged = (c, on) => _run(() =>
      setFollow(app.me, c, on).then((_) {
        if (on) app.onPushEvent?.call({'kind': 'follow', 'targetUid': c.id});
      }),
    );
    app.onWishChanged = (id, on) => _run(() => setWish(id, on));
    app.onPaymentChanged = (tx) => _run(() => savePayment(tx));
    app.onAdopted = (it, sample) => _run(() => addAdoption(it.id, sample));
    app.onRefreshFeed = () => refreshFeed(app);
    app.onFetchItinerary = (id) => fetchItinerary(app, id);
    app.onLoadPeople = (id, {required followers}) => peopleOf(id, followers: followers);
    app.onLoadProfile = profileOf;
    app.onUpdateItinerary = (it) => _saveEdit(app, it);
    // Backend Midtrans sudah diatur: pembayaran lewat Midtrans, bukan simulasi.
    if (paymentApi.isNotEmpty) {
      app.onStartGateway = startGateway;
      app.onWatchPayment = watchPayment;
    }
  }

  /// Akun yang hook-nya dipasang [connect].
  AppState? _app;

  /// Tidak di-await supaya layar tidak menunggu server. Kegagalan ditampilkan.
  /// Tulisan baru dibuat kalau akun ini masih masuk: setelah keluar (atau jadi tamu) hook lama tidak mengirim apa pun.
  void _run(Future<void> Function() write) {
    final app = _app;
    if (app == null || !app.writesAs(uid)) return;
    write().catchError((Object e) => showSyncMessage('Perubahan belum tersimpan ke server. ${serverReason(e)}', error: e));
  }

  void _notify(String message) => showSyncMessage(message);

  /// Satu bagian yang gagal (rules/offline) tidak menggagalkan bagian lain.
  /// Bagian yang gagal dicatat di [failed]; pesannya ditampilkan sekali oleh pemanggil.
  Future<T?> _try<T>(String label, Future<T> Function() job, List<(String, Object)> failed) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await job().timeout(const Duration(seconds: 15));
      } catch (e) {
        // Tepat setelah login, izin Firestore kadang belum mengikuti akun baru: coba lagi sebentar.
        if (attempt < 3 && isPermissionDenied(e)) {
          await Future<void>.delayed(Duration(seconds: attempt));
          continue;
        }
        failed.add((label, e));
        return null;
      }
    }
  }

  /// Satu pesan untuk semua bagian yang gagal, dengan tombol "Coba lagi".
  void _reportFailed(List<(String, Object)> failed, VoidCallback retry) {
    if (failed.isEmpty) return;
    final names = failed.map((f) => f.$1).join(', ');
    final what = failed.length == 1 ? '${names[0].toUpperCase()}${names.substring(1)} belum bisa dimuat.' : 'Sebagian data ($names) belum bisa dimuat.';
    showSyncMessage('$what ${serverReason(failed.first.$2)}', error: failed.map((f) => f.$2).join('; '), retry: retry, duration: const Duration(seconds: 10));
  }

  Future<void> load(AppState app) async {
    final failed = <(String, Object)>[];
    // Dimuat sebelum itinerary: jadwal lengkap itinerary berbayar yang sudah dibeli ikut dimuat.
    final unlocked = await _unlockedIds();
    if (unlocked != null) _unlocked = unlocked;
    final posted = await _try('itinerary', () => _itineraries(app), failed);
    final followers = await _try('pengikut', () => _people('followers'), failed);
    final following = await _try('mengikuti', () => _people('following'), failed);
    final wishlist = await _try('wishlist', () async => (await _sub(uid, 'wishlist').get()).docs.map((d) => d.id).toSet(), failed);
    final bought = await _try('riwayat pesanan', _orders, failed);
    // Sudah logout atau ganti akun selama memuat: hasilnya bukan milik akun yang sedang dipakai.
    if (app.uid != uid || !app.loggedIn) return;
    app.applyRemote(uid, posted: posted, followers: followers, following: following, wishlist: wishlist, bought: bought, unlocked: unlocked);
    _watchAdoptions(app);
    _reportFailed(failed, () => load(app));
  }

  bool _refreshing = false;

  Future<void> refreshFeed(AppState app) async {
    if (_refreshing) return;
    _refreshing = true;
    final failed = <(String, Object)>[];
    final list = await _try('itinerary', () => _itineraries(app), failed);
    if (list != null) app.addPublished(uid, list);
    _refreshing = false;
    _reportFailed(failed, () => refreshFeed(app));
  }

  // ---------------- adopsi ----------------
  Future<void> addAdoption(String itineraryId, bool sample) {
    final data = {'adopted': fs.FieldValue.increment(1)};
    // Itinerary contoh tidak punya dokumen di 'itineraries', jadi dihitung terpisah.
    return sample
        ? _db.collection('sampleStats').doc(itineraryId).set(data, fs.SetOptions(merge: true))
        : _db.collection('itineraries').doc(itineraryId).update(data);
  }

  /// Angka adopsi ikut berubah langsung, termasuk saat diadopsi dari perangkat lain.
  void _watchAdoptions(AppState app) {
    for (final w in _watchers) {
      w.cancel();
    }
    _watchers.clear();
    void watch(String collection, void Function(Map<String, int>) apply) {
      _watchers.add(
        _db
            .collection(collection)
            .snapshots()
            .listen(
              (s) => apply({
                for (final d in s.docs)
                  if (d.data()['adopted'] is num) d.id: _int(d.data()['adopted']),
              }),
              onError: (Object e) => debugPrint('Gagal memantau $collection: $e'),
            ),
      );
    }

    watch('itineraries', (counts) {
      app.syncAdopted(counts);
      // Ada itinerary yang baru dipublish akun lain: muat isinya.
      final known = app.itineraries.map((x) => x.id).toSet();
      if (counts.keys.any((id) => !known.contains(id))) refreshFeed(app);
    });
    watch('sampleStats', app.syncSampleAdopted);
  }

  // ---------------- itinerary ----------------
  /// Jadwal disimpan di dalam dokumen itinerary: satu kali tulis, jadi tidak ada yang tersimpan setengah.
  /// Terlalu besar untuk satu dokumen ([itineraryFits]): tidak dikirim, gagal dengan [DocumentTooLargeException].
  Future<void> publish(Itinerary it) {
    final doc = itineraryDoc(it, creatorId: uid, creator: it.creator);
    final full = it.isPaid ? paidPlanDoc(it) : null;
    if (!fitsInDoc(doc) || (full != null && !fitsInDoc(full))) return Future.error(const DocumentTooLargeException());
    final batch = _db.batch();
    final ref = _db.collection('itineraries').doc(it.id);
    batch.set(ref, doc);
    // Berbayar: jadwal lengkap di paid/full (hanya creator dan pembeli yang bisa membaca).
    if (full != null) batch.set(ref.collection('paid').doc('full'), full);
    // Draftnya dihapus dalam batch yang sama: kalau publish gagal, draft tetap ada.
    batch.delete(_sub(uid, 'drafts').doc(it.id));
    return batch.commit();
  }

  /// Simpan hasil "Ubah itinerary": update() hanya field isi, nama pembuat dari akun sekarang, dan updatedAt.
  /// creatorId, publishedAt, dan angka gabungan tidak dikirim, supaya countersValid di rules tetap lolos
  /// dan posisi di feed tidak berubah. Video yang belum terunggah (`vid:`) tidak dikirim: video lama tetap,
  /// alamat yang baru menyusul lewat onVideoUploaded setelah unggahan selesai.
  /// Isi diambil dari [itineraryDoc] (sama dengan publish). Terlalu besar: tidak dikirim, gagal dengan
  /// [DocumentTooLargeException] (layar tetap di editor).
  /// [wasPaid]: versi sebelumnya berbayar, jadi paid/full dihapus kalau sekarang gratis.
  Future<void> updateItinerary(Itinerary it, Creator me, {bool wasPaid = false}) {
    final doc = itineraryDoc(it, creatorId: uid, creator: me);
    final full = it.isPaid ? paidPlanDoc(it) : null;
    if (!fitsInDoc(doc) || (full != null && !fitsInDoc(full))) return Future.error(const DocumentTooLargeException());
    // Video yang belum terunggah (`vid:`) tidak dikirim: video lama tetap sampai unggahan selesai.
    final localVideo = it.video?.startsWith('vid:') ?? false;
    final ref = _db.collection('itineraries').doc(it.id);
    final batch = _db.batch();
    batch.update(ref, {
      for (final k in _editableKeys)
        if (doc.containsKey(k) && !(k == 'video' && localVideo))
          k: doc[k]
        else if (_paidKeys.contains(k))
          k: fs.FieldValue.delete(),
      'updatedAt': fs.FieldValue.serverTimestamp(),
    });
    if (full != null) {
      batch.set(ref.collection('paid').doc('full'), full);
    } else if (wasPaid) {
      batch.delete(ref.collection('paid').doc('full'));
    }
    return batch.commit();
  }

  /// Field cuplikan itinerary berbayar; dihapus kalau itinerary dijadikan gratis.
  static const _paidKeys = ['lockedStops', 'estimate', 'places'];

  /// Field yang dikirim "Ubah itinerary" (lihat [updateItinerary]).
  static const _editableKeys = [
    'creatorName', 'creatorHandle', 'title', 'city', 'region', 'days', 'cover', 'coverData',
    'video', 'music', 'tags', 'desc', 'dayTitles', 'lodging', 'plan', 'price', ..._paidKeys,
  ];

  /// Ubah itinerary: foto dan video baru diunggah dulu (sama seperti publish), lalu disimpan.
  /// Melempar kalau gagal, supaya layar tetap di editor dan perubahan tidak hilang.
  Future<void> _saveEdit(AppState app, Itinerary copy) async {
    if (!app.writesAs(uid)) throw StateError('Masuk dulu untuk menyimpan perubahan itinerary.');
    final prepare = app.onPreparePhotos;
    if (prepare != null) {
      final localVideo = copy.video?.startsWith('vid:') ?? false;
      if (localVideo) _notify('Mengunggah video. Biarkan aplikasi tetap terbuka.');
      await prepare(copy)
          .timeout(Duration(minutes: localVideo ? 5 : 1), onTimeout: () {})
          .catchError((Object e) => debugPrint('Foto belum terunggah: $e'));
    }
    final wasPaid = app.itineraries.where((x) => x.id == copy.id).firstOrNull?.isPaid ?? false;
    await updateItinerary(copy, app.me, wasPaid: wasPaid).timeout(const Duration(seconds: 15));
  }

  /// Publish memberi kabar di layar, supaya kegagalan tidak diam-diam.
  Future<void> _publishAndReport(AppState app, Itinerary it) async {
    if (!app.writesAs(uid)) return;
    // Foto diunggah dulu (Cloudinary), supaya dokumen publik menyimpan alamat foto, bukan isinya.
    // Paling lama satu menit; foto yang belum selesai disimpan dengan cara lama.
    final prepare = app.onPreparePhotos;
    if (prepare != null) {
      // Video butuh waktu lebih lama dari foto.
      final localVideo = it.video?.startsWith('vid:') ?? false;
      if (localVideo) _notify('Mengunggah video. Biarkan aplikasi tetap terbuka.');
      await prepare(it)
          .timeout(Duration(minutes: localVideo ? 5 : 1), onTimeout: () {})
          .catchError((Object e) => debugPrint('Foto belum terunggah: $e'));
      if (it.video?.startsWith('vid:') ?? false) {
        _notify('Itinerary dipublish lebih dulu. Videonya menyusul setelah unggahan selesai, selama aplikasi tetap terbuka.');
      }
    }
    final job = publish(it);
    try {
      await job.timeout(const Duration(seconds: 10));
      _notify('Itinerary tersimpan di server.');
    } on TimeoutException {
      _notify('Itinerary belum terkirim ke server. Cek koneksi internet.');
      _run(() => job);
    } catch (e) {
      showSyncMessage('Itinerary belum terkirim ke server. ${serverReason(e)}', error: e);
    }
  }

  Future<List<Itinerary>> _itineraries(AppState app) async {
    final snap = await _db.collection('itineraries').orderBy('publishedAt', descending: true).limit(100).get();
    final creators = <String, Future<Creator>>{};
    final loaded = await Future.wait(
      snap.docs.where((d) => d.data()['creatorId'] is String).map((doc) async {
        // Satu dokumen yang rusak/berformat lama dilewati, tidak boleh menggagalkan semuanya.
        try {
          final m = doc.data();
          final id = m['creatorId'] as String;
          final creator = id == uid ? app.me : await creators.putIfAbsent(id, () => _creator(id, m));
          final (stops, full) = await _stops(doc, app);
          return _itinerary(doc, creator, stops, full: full);
        } catch (e) {
          debugPrint('Itinerary ${doc.id} dilewati: $e');
          return null;
        }
      }),
    );
    return [
      for (final it in loaded)
        if (it != null) it,
    ];
  }

  /// Satu itinerary terbaru dari server, untuk halaman detail. Null kalau dokumennya sudah dihapus.
  Future<Itinerary?> fetchItinerary(AppState app, String id) async {
    final doc = await _db.collection('itineraries').doc(id).get();
    if (!doc.exists) {
      // Offline dan belum ada di cache: belum tentu dihapus.
      if (doc.metadata.isFromCache) throw StateError('Itinerary $id belum bisa dicek (offline).');
      return null;
    }
    final m = doc.data()!;
    final creatorId = m['creatorId'] as String? ?? '';
    final known = app.itineraries.where((x) => x.creator.id == creatorId).firstOrNull?.creator;
    final creator = creatorId == uid ? app.me : known ?? await _creator(creatorId, m);
    final (stops, full) = await _stops(doc, app);
    return _itinerary(doc, creator, stops, full: full);
  }

  /// Daftar itinerary yang dibeli. Gagal (misalnya rules lama belum mengizinkan) tidak ditampilkan:
  /// akibatnya hanya hari yang terkunci tetap terkunci, bagian lain aplikasi tidak terganggu.
  Future<Set<String>?> _unlockedIds() async {
    try {
      final snap = await _sub(uid, 'unlocked').get().timeout(const Duration(seconds: 15));
      return snap.docs.map((d) => d.id).toSet();
    } catch (e) {
      debugPrint('Itinerary yang dibeli belum bisa dimuat: $e');
      return null;
    }
  }

  /// Itinerary berbayar yang sudah dibeli akun ini (dimuat [load], ditambah setelah pembayaran berhasil).
  Set<String> _unlocked = {};

  /// Stop per hari, dan apakah itu jadwal lengkap. Itinerary berbayar: dokumen utama hanya memuat
  /// Hari 1; creator dan pembeli membaca jadwal lengkap dari paid/full.
  Future<(List<Map<String, dynamic>>, bool)> _stops(_Doc doc, AppState app) async {
    final m = doc.data()!;
    var plan = m['plan'] as List?;
    var full = true;
    if (paidPrice(m) > 0) {
      full = false;
      final mine = uid.isNotEmpty && m['creatorId'] == uid;
      if (mine || (uid.isNotEmpty && (_unlocked.contains(doc.id) || app.unlocked.contains(doc.id)))) {
        try {
          final paid = await doc.reference.collection('paid').doc('full').get();
          final p = paid.data()?['plan'];
          if (p is List) {
            plan = p;
            full = true;
          }
        } catch (e) {
          debugPrint('Jadwal lengkap ${doc.id} belum bisa dimuat: $e');
        }
      }
    }
    if (plan != null) {
      return (
        [
          for (var d = 0; d < plan.length; d++)
            for (final s in (plan[d] as Map)['stops'] as List) {...Map<String, dynamic>.from(s as Map), 'day': d},
        ],
        full,
      );
    }
    // Format lama: jadwal ada di subkoleksi 'stops'.
    final snap = await doc.reference.collection('stops').get();
    return (snap.docs.map((s) => s.data()).toList()..sort((a, b) => _int(a['order']).compareTo(_int(b['order']))), full);
  }

  /// Creator dari salinan di dokumen itinerary. Dokumen yang sudah dibersihkan saat akun creator dihapus
  /// (creatorDeleted, tanpa creatorHandle) langsung menandai akun itu dihapus di [Profiles], juga untuk tamu
  /// yang tidak memuat profiles/{uid}.
  Future<Creator> _creator(String id, Map<String, dynamic> m) async {
    final deleted = m['creatorDeleted'] == true;
    if (deleted && !Profiles.instance.isDeleted(id)) Profiles.instance.put(id, const ProfileInfo(deleted: true));
    return _creatorOf(id, m, deleted: deleted);
  }

  Future<Creator> _creatorOf(String id, Map<String, dynamic> m, {required bool deleted}) async => Creator(
    id: id,
    name: m['creatorName'] as String? ?? 'Pengguna',
    handle: deleted ? '' : m['creatorHandle'] as String? ?? '',
    tint: tintOf(id),
    bio: '',
    followers: await _count(id, 'followers'),
    following: await _count(id, 'following'),
  );

  /// Angka yang gagal dihitung tidak boleh menggagalkan pemuatan itinerary.
  /// -1 berarti belum diketahui: tampilan menyembunyikannya, bukan menulis 0.
  Future<int> _count(String user, String name) async {
    // Tamu: aturan Firestore hanya mengizinkan akun yang masuk membaca daftar follow.
    if (uid.isEmpty) return -1;
    try {
      return (await _sub(user, name).count().get()).count ?? 0;
    } catch (e) {
      debugPrint('Gagal menghitung $name: $e');
      return -1;
    }
  }

  /// [full]: false = itinerary berbayar yang belum dibeli, [stops] hanya cuplikan Hari 1.
  Itinerary _itinerary(_Doc doc, Creator creator, List<Map<String, dynamic>> stops, {bool full = true}) {
    final m = doc.data()!;
    final days = _int(m['days'], 1);
    final price = paidPrice(m);
    return Itinerary(
      id: doc.id,
      title: m['title'] as String? ?? 'Tanpa judul',
      city: m['city'] as String? ?? '',
      region: m['region'] as String? ?? '',
      days: days,
      cover: restorePhoto(m['cover'] as String?, m['coverData'] as String?),
      video: _remoteVideo(m['video']),
      music: PostMusic.fromMap(m['music']),
      creator: creator,
      adopted: _int(m['adopted']),
      likes: _int(m['likes']),
      tags: List<String>.from(m['tags'] as List? ?? const []),
      desc: m['desc'] as String? ?? '',
      dayTitles: List<String>.from(m['dayTitles'] as List? ?? const []),
      lodging: _int(m['lodging']),
      publishedAt: _date(m['publishedAt']),
      updatedAt: _date(m['updatedAt']),
      basedOn: ItineraryCredit.fromMap(m['basedOn']),
      price: price,
      lockedStops: full ? null : [for (final n in (m['lockedStops'] as List? ?? const [])) _int(n)],
      // Cuplikan: estimasi dan jumlah tempat dihitung creator dari jadwal lengkap.
      estimateSeed: price > 0 ? (m['estimate'] as num?)?.toInt() : null,
      placesSeed: price > 0 ? (m['places'] as num?)?.toInt() : null,
      plan: [
        for (var d = 0; d < days; d++) [for (final s in stops.where((s) => _int(s['day']) == d)) stopFromMap(s)],
      ],
    );
  }

  // ---------------- follow dan wishlist ----------------
  Future<void> setFollow(Creator me, Creator target, bool on) {
    final mine = _sub(uid, 'following').doc(target.id);
    final theirs = _sub(target.id, 'followers').doc(uid);
    final batch = _db.batch();
    if (on) {
      batch.set(mine, {'name': target.name, 'handle': target.handle, 'createdAt': fs.FieldValue.serverTimestamp()});
      batch.set(theirs, {'name': me.name, 'handle': me.handle, 'createdAt': fs.FieldValue.serverTimestamp()});
    } else {
      batch.delete(mine);
      batch.delete(theirs);
    }
    return batch.commit();
  }

  /// Pengikut ('followers') atau yang diikuti ('following') akun [of] (bawaan: akun ini).
  /// Dengan [limit]: terbaru dulu (createdAt), paling banyak [limit] dokumen.
  Future<List<Person>> _people(String name, {String? of, int? limit}) async {
    fs.Query<Map<String, dynamic>> q = _sub(of ?? uid, name);
    if (limit != null) q = q.orderBy('createdAt', descending: true).limit(limit);
    return [
      for (final d in (await q.get()).docs)
        Person(d.data()['name'] as String? ?? 'Pengguna', d.data()['handle'] as String? ?? '', tintOf(d.id), d.id),
    ];
  }

  /// Pengikut atau yang diikuti akun lain, terbaru dulu, paling banyak [max].
  /// `more` = masih ada yang lebih lama dari yang ditampilkan (dibaca [max] + 1 dokumen).
  Future<({List<Person> people, bool more})> peopleOf(String user, {required bool followers, int max = 100}) async {
    final list = await _people(followers ? 'followers' : 'following', of: user, limit: max + 1);
    return (people: list.take(max).toList(), more: list.length > max);
  }

  /// Bio dari profiles/{uid} dan angka pengikut/mengikuti, untuk profil yang dibuka dari pencarian.
  /// Angka yang gagal dihitung bernilai -1 (lihat [_count]).
  Future<({String bio, int followers, int following})> profileOf(String user) async {
    final profile = _db.collection('profiles').doc(user).get();
    final followers = _count(user, 'followers'), following = _count(user, 'following');
    final data = (await profile).data();
    Profiles.instance.put(user, ProfileInfo.fromMap(data));
    final bio = data?['bio'];
    return (bio: bio is String ? bio : '', followers: await followers, following: await following);
  }

  Future<void> setWish(String itineraryId, bool on) {
    final ref = _sub(uid, 'wishlist').doc(itineraryId);
    return on ? ref.set({'addedAt': fs.FieldValue.serverTimestamp()}) : ref.delete();
  }

  // ---------------- pesanan tiket tempat wisata ----------------
  /// Id dokumen `purchases`, sekaligus order_id di Midtrans.
  String purchaseId(Transaction tx) => '${uid}_${tx.date.millisecondsSinceEpoch}';

  Future<void> savePayment(Transaction tx) {
    // Pesanan Midtrans dibuat oleh startGateway, dan statusnya hanya diubah server.
    if (tx.viaMidtrans) return Future.value();
    final ref = _db.collection('purchases').doc(purchaseId(tx));
    // Pending = pesanan baru. Selain itu hanya statusnya yang berubah.
    if (tx.status != TxStatus.pending) return ref.update({'status': tx.status.name});
    return ref.set(orderToMap(tx, uid));
  }

  /// Midtrans: simpan pesanan (pending) lalu minta halaman pembayaran ke backend.
  /// Backend membaca pesanan ini dari Firestore, jadi harus sudah tersimpan sebelum dipanggil.
  Future<String> startGateway(Transaction tx) async {
    final id = purchaseId(tx);
    final ref = _db.collection('purchases').doc(id);
    // Ditulis sekali, tanpa membaca dulu (rules lama menolak membaca dokumen yang belum ada).
    // Saat "Coba lagi" dokumennya mungkin sudah ada: menulis ulang dianggap mengubah, dan rules
    // menolak karena status pesanan Midtrans hanya diubah server. Itu tanda sudah tersimpan.
    if (!tx.savedRemote) {
      final retry = tx.saveTried;
      tx.saveTried = true;
      try {
        await ref.set(orderToMap(tx, uid)).timeout(const Duration(seconds: 15));
      } on fs.FirebaseException catch (e) {
        if (!(retry && e.code == 'permission-denied')) rethrow;
      }
      tx.savedRemote = true;
    }
    final token = await _idToken();
    if (token == null) throw PaymentApiException('Masuk ulang dulu, lalu coba bayar lagi.', 401);
    final url = await _snap(orderId: id, idToken: token);
    tx.payUrl = url;
    return url;
  }

  /// Midtrans: status pesanan yang diubah backend saat notifikasi Midtrans masuk.
  Stream<(TxStatus, String, String?)> watchPayment(Transaction tx) =>
      _db.collection('purchases').doc(purchaseId(tx)).snapshots().where((d) => d.exists).map((d) {
        final m = d.data()!;
        return (TxStatus.values.asNameMap()[m['status']] ?? TxStatus.pending, m['method'] as String? ?? tx.method, m['payUrl'] as String?);
      });

  Future<List<Transaction>> _orders() async {
    final snap = await _db.collection('purchases').where('buyerId', isEqualTo: uid).get();
    final list = [
      for (final d in snap.docs)
        if (d.data()['placeId'] is String || (d.data()['kind'] == 'itinerary' && d.data()['itineraryId'] is String)) orderFromMap(d.id, d.data()),
    ];
    return list..sort((a, b) => b.date.compareTo(a.date));
  }
}

Map<String, dynamic> orderToMap(Transaction tx, String buyerId) => {
  'trxId': tx.id,
  'buyerId': buyerId,
  if (tx.isItinerary) ...{'kind': 'itinerary', 'itineraryId': tx.itineraryId} else 'placeId': tx.placeId,
  'placeName': tx.placeName,
  'city': tx.city,
  'photo': tx.photo,
  'items': [
    for (final l in tx.lines) {'offerId': l.offer.id, 'name': l.offer.name, 'price': l.offer.price, 'unit': l.offer.unit, 'qty': l.qty},
  ],
  'amount': tx.amount,
  if (tx.visitDate != null) 'visitDate': fs.Timestamp.fromDate(tx.visitDate!),
  if (tx.tripId != null) 'tripId': tx.tripId,
  'method': tx.method,
  'status': tx.status.name,
  'gateway': tx.gateway,
  'date': fs.Timestamp.fromDate(tx.date),
};

/// Pesanan dari Firestore. Data tiket diambil dari salinan di dokumen, bukan katalog saat ini.
/// Dokumen pembelian itinerary format lama (tanpa placeId dan tanpa kind 'itinerary') dilewati oleh
/// pemanggil. Field `kind` lain dari versi uji coba (tiket/sewa/souvenir) diabaikan.
Transaction orderFromMap(String id, Map<String, dynamic> m) => Transaction(
  id: m['trxId'] as String? ?? id,
  placeId: m['placeId'] as String? ?? '',
  itineraryId: m['kind'] == 'itinerary' ? m['itineraryId'] as String? : null,
  placeName: m['placeName'] as String? ?? 'Tempat wisata',
  city: m['city'] as String? ?? '',
  photo: m['photo'] as String?,
  lines: [
    for (final raw in (m['items'] as List? ?? const []))
      if (raw is Map)
        OrderLine(Offer(raw['offerId'] as String? ?? '', raw['name'] as String? ?? '', _int(raw['price']), raw['unit'] as String? ?? ''), _int(raw['qty'], 1)),
  ],
  visitDate: (m['visitDate'] as fs.Timestamp?)?.toDate(),
  tripId: m['tripId'] as String?,
  date: (m['date'] as fs.Timestamp?)?.toDate() ?? DateTime.now(),
  method: m['method'] as String? ?? '-',
  status: TxStatus.values.asNameMap()[m['status']] ?? TxStatus.pending,
  gateway: m['gateway'] as String? ?? 'simulasi',
  payUrl: m['payUrl'] as String?,
)..savedRemote = true;

/// [photos]: jatah foto dokumen yang sedang ditulis (lihat photo_codec.dart).
Map<String, dynamic> stopToMap(Stop s, [PhotoBudget? photos]) => {
  'start': s.start,
  'end': s.end,
  'name': s.name,
  'cat': s.cat.name,
  'cost': s.cost,
  'photo': s.photo,
  'photoData': encodePhoto(s.photo, photos),
  'note': s.note,
  'desc': s.desc,
  'address': s.address,
  if (s.hasPoint) 'lat': s.lat,
  if (s.hasPoint) 'lng': s.lng,
  if (s.placeId != null) 'placeId': s.placeId,
};

Stop stopFromMap(Map<String, dynamic> s) => Stop(
  start: s['start'] as String? ?? '08.00',
  end: s['end'] as String? ?? '09.00',
  name: s['name'] as String? ?? '',
  cat: Category.values.asNameMap()[s['cat']] ?? Category.lainnya,
  cost: _int(s['cost']),
  photo: restorePhoto(s['photo'] as String?, s['photoData'] as String?),
  note: s['note'] as String?,
  desc: s['desc'] as String?,
  address: s['address'] as String?,
  lat: (s['lat'] as num?)?.toDouble(),
  lng: (s['lng'] as num?)?.toDouble(),
  placeId: s['placeId'] as String?,
);

/// Tanggal bisa berupa Timestamp (format sekarang) atau teks ISO (format lama).
DateTime? _date(Object? v) => switch (v) {
  fs.Timestamp t => t.toDate(),
  String s => DateTime.tryParse(s),
  _ => null,
};

int _int(Object? v, [int fallback = 0]) => (v as num?)?.toInt() ?? fallback;

int tintOf(String id) => id.codeUnits.fold(0, (a, c) => a + c) % 6;

/// Alamat video yang bisa diputar siapa saja (https), selain itu null.
String? _remoteVideo(Object? v) => v is String && v.startsWith('https://') ? v : null;

/// Isi dokumen itineraries/{id} persis seperti yang ditulis publish. Dipakai juga updateItinerary
/// (sebagian field) dan cek ukuran di halaman Publish ([itineraryFits]), supaya ukuran dihitung dari
/// data yang sama. Satu jatah foto untuk seluruh dokumen (batas Firestore 1 MiB): sampul dulu, lalu foto stop.
Map<String, dynamic> itineraryDoc(Itinerary it, {required String creatorId, required Creator creator}) {
  final photos = PhotoBudget();
  final coverData = encodePhoto(it.cover, photos);
  return {
    'creatorId': creatorId,
    'creatorName': creator.name,
    'creatorHandle': creator.handle,
    'title': it.title,
    'city': it.city,
    'region': it.region,
    'days': it.days,
    'cover': it.cover,
    'coverData': coverData,
    // Hanya video yang sudah di Cloudinary; berkas di HP tidak bisa diputar akun lain.
    'video': _remoteVideo(it.video),
    'music': it.music?.toMap(),
    'adopted': it.adopted,
    'likes': it.likes,
    'tags': it.tags,
    'desc': it.desc,
    'dayTitles': it.dayTitles,
    'lodging': it.lodging,
    'publishedAt': fs.Timestamp.fromDate(it.publishedAt),
    // Kredit itinerary asal (diterbitkan dari trip hasil adopt). Patokan pembanding tidak ikut terbit.
    if (it.basedOn != null) 'basedOn': it.basedOn!.toMap(),
    'price': it.price,
    // Berbayar: hanya Hari 1 yang terbuka di dokumen publik; jadwal lengkap di [paidPlanDoc].
    if (it.isPaid) ...{
      'lockedStops': [for (var d = 0; d < it.plan.length; d++) d == 0 ? 0 : it.plan[d].length],
      'estimate': ?it.estimate,
      'places': it.places,
    },
    // Firestore tidak menerima array di dalam array, jadi tiap hari dibungkus map.
    'plan': [
      for (var d = 0; d < it.plan.length; d++) {'stops': it.isPaid && d > 0 ? const <Object>[] : it.plan[d].map((s) => stopToMap(s, photos)).toList()},
    ],
  };
}

/// Harga itinerary dari dokumennya. Dokumen dari fitur berbayar versi lama (sudah dihapus) masih punya
/// `price` tapi jadwalnya terbuka semua dan tanpa `lockedStops`: dianggap gratis, seperti selama ini.
int paidPrice(Map<String, dynamic> m) => m['lockedStops'] is List ? _int(m['price']) : 0;

/// Jadwal lengkap itinerary berbayar: itineraries/{id}/paid/full. Jatah fotonya sendiri.
Map<String, dynamic> paidPlanDoc(Itinerary it) {
  final photos = PhotoBudget();
  return {
    'plan': [
      for (final day in it.plan) {'stops': day.map((s) => stopToMap(s, photos)).toList()},
    ],
  };
}

/// True kalau dokumen [itineraryDoc] untuk [it] muat dalam batas ukuran satu dokumen Firestore.
bool itineraryFits(Itinerary it, {required String creatorId, required Creator creator}) =>
    fitsInDoc(itineraryDoc(it, creatorId: creatorId, creator: creator));
