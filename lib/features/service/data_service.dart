import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs; // diberi prefix: ada class Transaction juga di models.dart
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart' show GlobalKey, ScaffoldMessengerState, SnackBar, Text;

import '../../data/app_state.dart';
import '../../data/models.dart';
import 'photo_codec.dart';

/// Dipasang di MaterialApp supaya pesan penyimpanan bisa tampil di halaman mana pun.
final syncMessengerKey = GlobalKey<ScaffoldMessengerState>();

typedef _Doc = fs.DocumentSnapshot<Map<String, dynamic>>;

/// Baca dan tulis data per akun: itinerary, follow, wishlist, dan pembelian.
class DataService {
  DataService(this.uid, {fs.FirebaseFirestore? db}) : _db = db ?? fs.FirebaseFirestore.instance;
  final String uid;
  final fs.FirebaseFirestore _db;

  /// Pemantau angka adopsi. Hanya satu set yang aktif, milik akun yang sedang masuk.
  static final List<StreamSubscription<Object?>> _watchers = [];

  fs.CollectionReference<Map<String, dynamic>> _sub(String user, String name) => _db.collection('users').doc(user).collection(name);

  /// Simpan setiap aksi pengguna di aplikasi ke Firestore.
  void connect(AppState app) {
    app.onPublished = (it) => _publishAndReport(it);
    app.onFollowChanged = (c, on) => _run(setFollow(app.me, c, on));
    app.onWishChanged = (id, on) => _run(setWish(id, on));
    app.onPaymentChanged = (tx) => _run(savePayment(tx));
    app.onAdopted = (it, sample) => _run(addAdoption(it.id, sample));
    app.onRefreshFeed = () => refreshFeed(app);
    app.onFetchItinerary = (id) => fetchItinerary(app, id);
  }

  /// Tidak di-await supaya layar tidak menunggu server. Kegagalan dicatat di console.
  void _run(Future<void> job) {
    job.catchError((Object e) => _notify('Gagal menyimpan ke Firestore: $e'));
  }

  void _notify(String message) {
    debugPrint(message);
    syncMessengerKey.currentState?.showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 8)));
  }

  /// Satu bagian yang gagal (rules/offline) tidak menggagalkan bagian lain.
  Future<T?> _try<T>(String label, Future<T> Function() job) async {
    try {
      return await job().timeout(const Duration(seconds: 15));
    } catch (e) {
      _notify('Gagal memuat $label: $e');
      return null;
    }
  }

  Future<void> load(AppState app) async {
    final posted = await _try('itinerary', () => _itineraries(app));
    final followers = await _try('pengikut', () => _people('followers'));
    final following = await _try('mengikuti', () => _people('following'));
    final wishlist = await _try('wishlist', () async => (await _sub(uid, 'wishlist').get()).docs.map((d) => d.id).toSet());
    final known = [...?posted, ...app.itineraries];
    final bought = await _try('riwayat pembelian', () => _payments('buyerId', app, known));
    final sold = await _try('penjualan', () => _payments('creatorId', app, known));
    app.applyRemote(uid, posted: posted, followers: followers, following: following, wishlist: wishlist, bought: bought, sold: sold);
    _watchAdoptions(app);
  }

  bool _refreshing = false;

  Future<void> refreshFeed(AppState app) async {
    if (_refreshing) return;
    _refreshing = true;
    final list = await _try('itinerary', () => _itineraries(app));
    if (list != null) app.addPublished(uid, list);
    _refreshing = false;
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
  Future<void> publish(Itinerary it) {
    final batch = _db.batch();
    // Satu jatah foto untuk seluruh dokumen (batas Firestore 1 MiB): sampul dulu, lalu foto stop.
    final photos = PhotoBudget();
    final coverData = encodePhoto(it.cover, photos);
    batch.set(_db.collection('itineraries').doc(it.id), {
      'creatorId': uid,
      'creatorName': it.creator.name,
      'creatorHandle': it.creator.handle,
      'title': it.title,
      'city': it.city,
      'region': it.region,
      'days': it.days,
      'cover': it.cover,
      'coverData': coverData,
      'price': it.price,
      'adopted': it.adopted,
      'likes': it.likes,
      'tags': it.tags,
      'desc': it.desc,
      'dayTitles': it.dayTitles,
      'lodging': it.lodging,
      'publishedAt': fs.Timestamp.fromDate(it.publishedAt),
      // Firestore tidak menerima array di dalam array, jadi tiap hari dibungkus map.
      'plan': [
        for (final day in it.plan) {'stops': day.map((s) => stopToMap(s, photos)).toList()},
      ],
    });
    // Draftnya dihapus dalam batch yang sama: kalau publish gagal, draft tetap ada.
    batch.delete(_sub(uid, 'drafts').doc(it.id));
    return batch.commit();
  }

  /// Publish memberi kabar di layar, supaya kegagalan tidak diam-diam.
  Future<void> _publishAndReport(Itinerary it) async {
    final job = publish(it);
    try {
      await job.timeout(const Duration(seconds: 10));
      _notify('Itinerary tersimpan di server.');
    } on TimeoutException {
      _notify('Itinerary belum terkirim ke server. Cek koneksi internet.');
      _run(job);
    } catch (e) {
      _notify('Publish GAGAL disimpan: $e');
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
          return _itinerary(doc, creator, await _stops(doc));
        } catch (e) {
          debugPrint('Itinerary ${doc.id} dilewati: $e');
          return null;
        }
      }),
    );
    return [for (final it in loaded) if (it != null) it];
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
    return _itinerary(doc, creator, await _stops(doc));
  }

  Future<List<Map<String, dynamic>>> _stops(_Doc doc) async {
    final plan = doc.data()!['plan'] as List?;
    if (plan != null) {
      return [
        for (var d = 0; d < plan.length; d++)
          for (final s in (plan[d] as Map)['stops'] as List) {...Map<String, dynamic>.from(s as Map), 'day': d},
      ];
    }
    // Format lama: jadwal ada di subkoleksi 'stops'.
    final snap = await doc.reference.collection('stops').get();
    return snap.docs.map((s) => s.data()).toList()..sort((a, b) => _int(a['order']).compareTo(_int(b['order'])));
  }

  Future<Creator> _creator(String id, Map<String, dynamic> m) async => Creator(
    id: id,
    name: m['creatorName'] as String? ?? 'Pengguna',
    handle: m['creatorHandle'] as String? ?? '',
    tint: tintOf(id),
    bio: '',
    followers: await _count(id, 'followers'),
    following: await _count(id, 'following'),
  );

  /// Angka yang gagal dihitung tidak boleh menggagalkan pemuatan itinerary.
  Future<int> _count(String user, String name) async {
    try {
      return (await _sub(user, name).count().get()).count ?? 0;
    } catch (e) {
      debugPrint('Gagal menghitung $name: $e');
      return 0;
    }
  }

  Itinerary _itinerary(_Doc doc, Creator creator, List<Map<String, dynamic>> stops) {
    final m = doc.data()!;
    final days = _int(m['days'], 1);
    return Itinerary(
      id: doc.id,
      title: m['title'] as String? ?? 'Tanpa judul',
      city: m['city'] as String? ?? '',
      region: m['region'] as String? ?? '',
      days: days,
      cover: restorePhoto(m['cover'] as String?, m['coverData'] as String?),
      creator: creator,
      price: _int(m['price']),
      adopted: _int(m['adopted']),
      likes: _int(m['likes']),
      tags: List<String>.from(m['tags'] as List? ?? const []),
      desc: m['desc'] as String? ?? '',
      dayTitles: List<String>.from(m['dayTitles'] as List? ?? const []),
      lodging: _int(m['lodging']),
      publishedAt: _date(m['publishedAt']),
      plan: [
        for (var d = 0; d < days; d++)
          [
            for (final s in stops.where((s) => _int(s['day']) == d)) stopFromMap(s),
          ],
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

  Future<List<Person>> _people(String name) async => [
    for (final d in (await _sub(uid, name).get()).docs)
      Person(d.data()['name'] as String? ?? 'Pengguna', d.data()['handle'] as String? ?? '', tintOf(d.id), d.id),
  ];

  Future<void> setWish(String itineraryId, bool on) {
    final ref = _sub(uid, 'wishlist').doc(itineraryId);
    return on ? ref.set({'addedAt': fs.FieldValue.serverTimestamp()}) : ref.delete();
  }

  // ---------------- pembelian ----------------
  Future<void> savePayment(Transaction tx) {
    final ref = _db.collection('purchases').doc('${uid}_${tx.date.millisecondsSinceEpoch}');
    // Pending = transaksi baru. Selain itu hanya statusnya yang berubah.
    if (tx.status != TxStatus.pending) return ref.update({'status': tx.status.name});
    return ref.set({
      'trxId': tx.id,
      'buyerId': uid,
      'creatorId': tx.item.creator.id,
      'itineraryId': tx.item.id,
      'title': tx.item.title,
      'city': tx.item.city,
      'days': tx.item.days,
      'cover': tx.item.cover,
      'method': tx.method,
      'amount': tx.amount,
      'status': tx.status.name,
      'date': fs.Timestamp.fromDate(tx.date),
    });
  }

  /// [field] = 'buyerId' (riwayat pembelian) atau 'creatorId' (penjualan untuk dashboard).
  Future<List<Transaction>> _payments(String field, AppState app, List<Itinerary> known) async {
    final snap = await _db.collection('purchases').where(field, isEqualTo: uid).get();
    final list = [
      for (final d in snap.docs)
        Transaction(
          id: d.data()['trxId'] as String? ?? d.id,
          item: known.where((x) => x.id == d.data()['itineraryId']).firstOrNull ?? _missing(d.data()),
          date: (d.data()['date'] as fs.Timestamp?)?.toDate() ?? DateTime.now(),
          method: d.data()['method'] as String? ?? '-',
          amount: _int(d.data()['amount']),
          status: TxStatus.values.asNameMap()[d.data()['status']] ?? TxStatus.pending,
        ),
    ];
    return list..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Pengganti kalau itinerary yang dibeli sudah tidak ada di daftar.
  Itinerary _missing(Map<String, dynamic> m) {
    final creatorId = m['creatorId'] as String? ?? '';
    return Itinerary(
      id: m['itineraryId'] as String? ?? '',
      title: m['title'] as String? ?? 'Itinerary',
      city: m['city'] as String? ?? '',
      region: '',
      days: _int(m['days'], 1),
      cover: m['cover'] as String?,
      price: _int(m['amount']),
      creator: Creator(id: creatorId, name: 'Creator', handle: '', tint: tintOf(creatorId), bio: '', followers: 0, following: 0),
    );
  }
}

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
);

/// Tanggal bisa berupa Timestamp (format sekarang) atau teks ISO (format lama).
DateTime? _date(Object? v) => switch (v) {
  fs.Timestamp t => t.toDate(),
  String s => DateTime.tryParse(s),
  _ => null,
};

int _int(Object? v, [int fallback = 0]) => (v as num?)?.toInt() ?? fallback;

int tintOf(String id) => id.codeUnits.fold(0, (a, c) => a + c) % 6;