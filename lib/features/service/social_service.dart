import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter/foundation.dart' show VoidCallback, debugPrint;

import '../../core/format.dart';
import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/services.dart' show PhotoStore;
import 'data_service.dart' show serverReason, showSyncMessage, tintOf;

/// Fitur sosial yang tersimpan di Firestore: like, jumlah dilihat, komentar, serta rating dan ulasan.
///
/// Struktur data:
/// - users/{uid}/likes/{itineraryId}         itinerary yang disukai akun ini
/// - comments/{commentId}                     komentar (field itineraryId)
/// - reviews/{itineraryId}_{uid}              satu ulasan per akun per itinerary
/// - itineraries/{id}  (itinerary pengguna)   angka gabungan: likes, views, ratingSum, ratingCount
/// - sampleStats/{id}  (itinerary contoh)     angka tambahan di atas angka bawaan
class SocialService {
  SocialService(this.uid, {fs.FirebaseFirestore? db}) : _db = db ?? fs.FirebaseFirestore.instance;
  final String uid;
  final fs.FirebaseFirestore _db;

  /// Pemantau angka gabungan. Hanya satu set aktif, milik akun yang sedang masuk.
  static final List<StreamSubscription<Object?>> _statWatchers = [];

  /// Pemantau komentar dan ulasan per itinerary yang pernah dibuka (dibatasi [_maxOpen]).
  static final Map<String, List<StreamSubscription<Object?>>> _openWatchers = {};
  static const _maxOpen = 5;

  /// Hentikan semua pemantau (dipakai saat ganti akun dan di tes).
  static void stopAll() {
    for (final w in [..._statWatchers, ..._openWatchers.values.expand((x) => x)]) {
      w.cancel();
    }
    _statWatchers.clear();
    _openWatchers.clear();
    _activity?.cancel();
    _activity = null;
    _stories?.cancel();
    _stories = null;
    for (final c in _close.values) {
      c.cancel();
    }
    _close.clear();
    final w = _friendWatch;
    if (w != null) w.$1.removeListener(w.$2);
    _friendWatch = null;
  }

  static StreamSubscription<Object?>? _stories;

  /// Cerita Teman Dekat per pemilik (teman dan diri sendiri), dan pemantau daftar teman.
  static final Map<String, StreamSubscription<Object?>> _close = {};
  static (AppState, VoidCallback)? _friendWatch;
  static List<Story> _public = [];
  static final Map<String, List<Story>> _closeBy = {};
  final Set<String> _viewed = {};

  static String _col(Story s) => s.closeFriends ? 'closeStories' : 'stories';

  /// Cerita biasa: satu kueri waktu (tanpa indeks gabungan), pemiliknya disaring di HP.
  /// Teman Dekat: satu kueri per teman (rules hanya mengizinkan teman membacanya).
  void watchStories(AppState app) {
    _stories?.cancel();
    for (final c in _close.values) {
      c.cancel();
    }
    _close.clear();
    _closeBy.clear();
    _public = [];
    final prev = _friendWatch;
    if (prev != null) prev.$1.removeListener(prev.$2);
    _friendWatch = null;
    if (uid.isEmpty) return;
    _app = app;
    app.onPostStory = (s, key) => app.writesAs(uid) ? postStory(app, s, key) : Future.error(StateError('Masuk dulu untuk membagikan cerita.'));
    app.onDeleteStory = (s) => _run(() => _db.collection(_col(s)).doc(s.id).delete());
    app.onWatchStory = (s) => watchResponses(app, s);
    app.onStoryVote = (s, {poll, slider}) => _run(() =>
      _db.collection(_col(s)).doc(s.id).collection('votes').doc(uid).set({'poll': poll, 'slider': slider, 'at': fs.FieldValue.serverTimestamp()}),
    );
    app.onStoryAnswer = (s, text) => _run(() =>
      _db.collection(_col(s)).doc(s.id).collection('answers').doc(uid).set({'name': app.me.name, 'text': text, 'at': fs.FieldValue.serverTimestamp()}),
    );
    app.onStoryViewed = (s) {
      if (!_viewed.add(s.id)) return;
      _run(() => _db.collection(_col(s)).doc(s.id).collection('views').doc(uid).set({'name': app.me.name, 'at': fs.FieldValue.serverTimestamp()}));
    };
    void publish() => app.applyStories([..._public, ..._closeBy.values.expand((x) => x)]);
    _stories = _db
        .collection('stories')
        .where('expiresAt', isGreaterThan: fs.Timestamp.now())
        .limit(300)
        .snapshots()
        .listen((snap) {
          _public = storiesFrom(snap.docs);
          publish();
        }, onError: (Object e) => debugPrint('Gagal memuat cerita: $e'));

    void syncClose() {
      final ids = {uid, for (final p in app.friends) p.id};
      for (final id in _close.keys.where((k) => !ids.contains(k)).toList()) {
        _close.remove(id)?.cancel();
        _closeBy.remove(id);
      }
      for (final id in ids.where((k) => !_close.containsKey(k))) {
        _close[id] = _db.collection('closeStories').where('uid', isEqualTo: id).limit(30).snapshots().listen((snap) {
          _closeBy[id] = storiesFrom(snap.docs);
          publish();
        }, onError: (Object e) => debugPrint('Gagal memuat cerita Teman Dekat $id: $e'));
      }
    }

    syncClose();
    app.addListener(syncClose);
    _friendWatch = (app, syncClose);
    _run(cleanUpStories);
  }

  /// Hapus cerita milik sendiri yang sudah lewat 24 jam (tidak ada server yang menghapusnya otomatis).
  Future<void> cleanUpStories() async {
    final now = DateTime.now();
    for (final col in ['stories', 'closeStories']) {
      final mine = await _db.collection(col).where('uid', isEqualTo: uid).get();
      for (final d in mine.docs) {
        final exp = _time(d.data()['expiresAt']);
        if (exp != null && exp.isBefore(now)) await d.reference.delete();
      }
    }
  }

  /// Tanggapan satu cerita yang sedang dibuka. Pemiliknya juga melihat penonton dan jawaban.
  void Function() watchResponses(AppState app, Story s) {
    final doc = _db.collection(_col(s)).doc(s.id);
    final subs = <StreamSubscription<Object?>>[
      doc.collection('votes').snapshots().listen(
        (snap) => app.applyStoryVotes(s.id, [
          for (final d in snap.docs)
            StoryVote(uid: d.id, poll: (d.data()['poll'] as num?)?.toInt(), slider: (d.data()['slider'] as num?)?.toDouble()),
        ]),
        onError: (Object e) => debugPrint('Gagal memuat tanggapan cerita: $e'),
      ),
      if (s.uid == uid) ...[
        doc.collection('views').snapshots().listen(
          (snap) => app.applyStoryViewers(s.id, [
            for (final d in snap.docs) (d.data()['name'] as String? ?? 'Pengguna', _time(d.data()['at']) ?? DateTime.now()),
          ]),
          onError: (Object e) => debugPrint('Gagal memuat penonton cerita: $e'),
        ),
        doc.collection('answers').snapshots().listen(
          (snap) => app.applyStoryAnswers(s.id, [
            for (final d in snap.docs) (d.data()['name'] as String? ?? 'Pengguna', d.data()['text'] as String? ?? ''),
          ]),
          onError: (Object e) => debugPrint('Gagal memuat jawaban cerita: $e'),
        ),
      ],
    ];
    return () {
      for (final x in subs) {
        x.cancel();
      }
    };
  }

  /// Unggah foto (kalau ada) ke Cloudinary, lalu simpan cerita yang berlaku 24 jam.
  Future<void> postStory(AppState app, Story s, String? key) async {
    var url = '';
    if (key != null) {
      final bytes = PhotoStore.get(key);
      final upload = app.onUploadMedia;
      url = (bytes == null || upload == null ? null : await upload(bytes, 'image')) ?? '';
      if (url.isEmpty) throw StateError('Foto cerita belum bisa diunggah.');
    }
    await _db.collection(_col(s)).doc(s.id).set({
      'uid': uid,
      'name': s.name,
      'handle': s.handle,
      'photo': url,
      'background': ?s.background,
      'text': s.text,
      'items': [for (final it in s.items) it.toMap()],
      'audience': s.audience,
      'at': fs.FieldValue.serverTimestamp(),
      'expiresAt': fs.Timestamp.fromDate(DateTime.now().add(Story.storyLife)),
    });
  }

  /// Pemantau halaman Notifikasi milik akun yang sedang masuk.
  static StreamSubscription<Object?>? _activity;

  /// Aktivitas terbaru (dibuat backend) di users/{uid}/notifications.
  void watchActivity(AppState app) {
    _activity?.cancel();
    if (uid.isEmpty) return;
    _app = app;
    final col = _db.collection('users').doc(uid).collection('notifications');
    app.onActivityRead = (ids) {
      final b = _db.batch();
      for (final id in ids) {
        b.update(col.doc(id), {'read': true});
      }
      _run(() => b.commit());
    };
    _activity = col.orderBy('at', descending: true).limit(60).snapshots().listen(
      (s) => app.applyActivity(uid, activityFrom(s.docs)),
      onError: (Object e) => debugPrint('Gagal memuat notifikasi: $e'),
    );
  }

  fs.DocumentReference<Map<String, dynamic>> _stats(String itineraryId, bool remote) =>
      _db.collection(remote ? 'itineraries' : 'sampleStats').doc(itineraryId);

  /// Sambungkan aksi di aplikasi ke Firestore.
  void connect(AppState app) {
    stopAll();
    _app = app;
    // Push dikirim setelah tersimpan: backend memeriksa like atau komentarnya ada di Firestore.
    app.onLikeChanged = (it, on) => _run(() =>
      setLike(it.id, on, remote: app.isRemote(it)).then((_) {
        if (on && app.isRemote(it)) app.onPushEvent?.call({'kind': 'like', 'itineraryId': it.id});
      }),
    );
    app.onCommentAdded = (it, c) => _run(() =>
      addComment(it.id, c).then((_) {
        if (app.isRemote(it)) app.onPushEvent?.call({'kind': 'comment', 'commentId': c.id});
      }),
    );
    app.onCommentDeleted = (it, c) => _run(() => deleteComment(c));
    // Komentar contoh bawaan (tanpa id) hanya disukai di HP ini.
    app.onCommentLiked = (it, c, on) {
      if (c.id != null) _run(() => setCommentLike(c.id!, on));
    };
    app.onCommentEdited = (it, c) => _run(() => editComment(c));
    app.onReviewSaved = (it, r, old) => _run(() => saveReview(it.id, r, old, remote: app.isRemote(it)));
    app.onReviewDeleted = (it, old) => _run(() => deleteReview(it.id, old, remote: app.isRemote(it)));
    app.onItineraryOpened = (it, countView) => open(app, it, countView: countView);
  }

  /// Muat like milik akun ini lalu pantau angka gabungan semua itinerary.
  Future<void> load(AppState app) async {
    try {
      final snap = await _db.collection('users').doc(uid).collection('likes').get().timeout(const Duration(seconds: 15));
      app.applyLiked(uid, snap.docs.map((d) => d.id).toSet());
    } catch (e) {
      showSyncMessage('Itinerary yang kamu sukai belum bisa dimuat. ${serverReason(e)}', error: e, retry: () => load(app));
    }
    watchStats(app);
  }

  /// Akun yang hook-nya dipasang layanan ini (connect, watchStories, watchActivity).
  AppState? _app;

  /// Tidak di-await supaya layar tidak menunggu server. Kegagalan ditampilkan.
  /// Tulisan baru dibuat kalau akun ini masih masuk: setelah keluar (atau jadi tamu) hook lama tidak mengirim apa pun.
  void _run(Future<void> Function() write) {
    final app = _app;
    if (app == null || !app.writesAs(uid)) return;
    write().catchError((Object e) => showSyncMessage('Perubahan belum tersimpan ke server. ${serverReason(e)}', error: e));
  }

  // ---------------- like ----------------
  Future<void> setLike(String itineraryId, bool on, {required bool remote}) {
    final batch = _db.batch();
    final mine = _db.collection('users').doc(uid).collection('likes').doc(itineraryId);
    if (on) {
      batch.set(mine, {'createdAt': fs.FieldValue.serverTimestamp()});
    } else {
      batch.delete(mine);
    }
    batch.set(_stats(itineraryId, remote), {'likes': fs.FieldValue.increment(on ? 1 : -1)}, fs.SetOptions(merge: true));
    return batch.commit();
  }

  // ---------------- dilihat, komentar, dan ulasan per itinerary ----------------
  /// Hitung satu kali dilihat (kalau perlu), lalu pantau komentar dan ulasan itinerary ini.
  void open(AppState app, Itinerary it, {required bool countView}) {
    if (countView) {
      _run(() => _stats(it.id, app.isRemote(it)).set({'views': fs.FieldValue.increment(1)}, fs.SetOptions(merge: true)));
    }
    if (_openWatchers.containsKey(it.id)) return;
    if (_openWatchers.length >= _maxOpen) {
      final oldest = _openWatchers.keys.first;
      for (final w in _openWatchers.remove(oldest)!) {
        w.cancel();
      }
    }
    // Hanya filter itineraryId (tanpa orderBy) supaya tidak butuh indeks gabungan; diurutkan di HP.
    _openWatchers[it.id] = [
      _db
          .collection('comments')
          .where('itineraryId', isEqualTo: it.id)
          .snapshots()
          .listen((s) => app.applyComments(it.id, commentsFrom(s.docs)), onError: (Object e) => debugPrint('Gagal memuat komentar: $e')),
      _db
          .collection('reviews')
          .where('itineraryId', isEqualTo: it.id)
          .snapshots()
          .listen((s) => app.applyReviews(it.id, reviewsFrom(s.docs)), onError: (Object e) => debugPrint('Gagal memuat ulasan: $e')),
    ];
  }

  Future<void> addComment(String itineraryId, Comment c) => _db.collection('comments').doc(c.id).set({
    'itineraryId': itineraryId,
    'uid': uid,
    'name': c.name,
    'text': c.text,
    'replyTo': c.replyTo,
    'creator': c.creator,
    'createdAt': fs.FieldValue.serverTimestamp(),
  });

  Future<void> deleteComment(Comment c) => _db.collection('comments').doc(c.id).delete();

  /// Suka komentar: setiap akun hanya kuncinya sendiri di peta likedBy.
  Future<void> setCommentLike(String commentId, bool on) =>
      _db.collection('comments').doc(commentId).update({'likedBy.$uid': on ? true : fs.FieldValue.delete()});

  Future<void> editComment(Comment c) =>
      _db.collection('comments').doc(c.id).update({'text': c.text, 'editedAt': fs.FieldValue.serverTimestamp()});

  /// Transaksi: bintang lama dan angka gabungan dibaca dari server, bukan dari memori HP,
  /// supaya ratingSum/ratingCount tetap benar walau ulasan lama belum sempat dimuat.
  Future<void> saveReview(String itineraryId, Review r, Review? old, {required bool remote}) => _db.runTransaction((tx) async {
    final ref = _db.collection('reviews').doc('${itineraryId}_$uid');
    final statsRef = _stats(itineraryId, remote);
    final prev = await tx.get(ref);
    final stats = (await tx.get(statsRef)).data();
    final prevStars = prev.exists ? _int(prev.data()?['stars']) : null;
    tx.set(ref, {
      'itineraryId': itineraryId,
      'uid': uid,
      'name': r.name,
      'stars': r.stars,
      'text': r.text,
      'date': r.date,
      'verified': r.verified,
      'tripId': r.tripId,
      'createdAt': fs.FieldValue.serverTimestamp(),
    });
    tx.set(statsRef, {
      'ratingSum': _int(stats?['ratingSum']) + r.stars - (prevStars ?? 0),
      'ratingCount': _int(stats?['ratingCount']) + (prevStars == null ? 1 : 0),
    }, fs.SetOptions(merge: true));
  });

  Future<void> deleteReview(String itineraryId, Review old, {required bool remote}) => _db.runTransaction((tx) async {
    final ref = _db.collection('reviews').doc('${itineraryId}_$uid');
    final statsRef = _stats(itineraryId, remote);
    final prev = await tx.get(ref);
    final stats = (await tx.get(statsRef)).data();
    if (!prev.exists) return;
    tx.delete(ref);
    tx.set(statsRef, {
      'ratingSum': _int(stats?['ratingSum']) - _int(prev.data()?['stars']),
      'ratingCount': (_int(stats?['ratingCount']) - 1).clamp(0, 1 << 30),
    }, fs.SetOptions(merge: true));
  });

  // ---------------- angka gabungan ----------------
  /// Like, dilihat, dan rating ikut berubah langsung, termasuk dari akun lain.
  void watchStats(AppState app) {
    for (final w in _statWatchers) {
      w.cancel();
    }
    _statWatchers.clear();
    for (final remote in [true, false]) {
      _statWatchers.add(
        _db
            .collection(remote ? 'itineraries' : 'sampleStats')
            .snapshots()
            .listen(
              (s) => app.syncSocialStats({for (final d in s.docs) d.id: statsFrom(d.data())}, remote: remote),
              onError: (Object e) => debugPrint('Gagal memantau angka sosial: $e'),
            ),
      );
    }
  }
}

DateTime? _time(Object? v) => v is fs.Timestamp ? v.toDate() : null;

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

SocialStats statsFrom(Map<String, dynamic> m) =>
    SocialStats(likes: _int(m['likes']), views: _int(m['views']), ratingSum: _int(m['ratingSum']), ratingCount: _int(m['ratingCount']));

List<Story> storiesFrom(Iterable<fs.QueryDocumentSnapshot<Map<String, dynamic>>> docs) => [
  for (final d in docs)
    if (d.data()['photo'] is String)
      Story(
        id: d.id,
        uid: d.data()['uid'] as String? ?? '',
        name: d.data()['name'] as String? ?? 'Pengguna',
        handle: d.data()['handle'] as String? ?? '',
        tint: tintOf(d.data()['uid'] as String? ?? ''),
        photo: d.data()['photo'] as String,
        background: (d.data()['background'] as num?)?.toInt(),
        text: d.data()['text'] as String? ?? '',
        audience: d.data()['audience'] as String? ?? 'all',
        items: [for (final m in (d.data()['items'] as List?) ?? const []) ?StoryItem.fromMap(m)],
        at: _time(d.data()['at']) ?? DateTime.now(),
        expiresAt: _time(d.data()['expiresAt']),
      ),
];

List<Activity> activityFrom(Iterable<fs.QueryDocumentSnapshot<Map<String, dynamic>>> docs) => [
  for (final d in docs)
    Activity(
      id: d.id,
      kind: d.data()['kind'] as String? ?? '',
      // Jam server bisa belum terisi sesaat setelah ditulis.
      at: _time(d.data()['at']) ?? DateTime.now(),
      actorId: d.data()['actorId'] as String? ?? '',
      actorName: d.data()['actorName'] as String? ?? 'Seseorang',
      itineraryId: d.data()['itineraryId'] as String?,
      itineraryTitle: d.data()['itineraryTitle'] as String?,
      text: d.data()['text'] as String?,
      orderId: d.data()['orderId'] as String?,
      status: d.data()['status'] as String?,
      read: d.data()['read'] == true,
    ),
];

List<Comment> commentsFrom(Iterable<fs.QueryDocumentSnapshot<Map<String, dynamic>>> docs, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final list = [
    for (final d in docs)
      () {
        final m = d.data();
        // createdAt bisa masih kosong sesaat setelah ditulis (jam server belum terisi).
        final created = _time(m['createdAt']) ?? at;
        final author = m['uid'] as String? ?? '';
        return Comment(
          id: d.id,
          uid: author,
          name: m['name'] as String? ?? 'Pengguna',
          tint: tintOf(author),
          time: timeAgo(created, at),
          text: m['text'] as String? ?? '',
          creator: m['creator'] == true,
          replyTo: m['replyTo'] as String?,
          createdAt: created,
          likedBy: {for (final e in ((m['likedBy'] as Map?) ?? const {}).entries) if (e.value == true) '${e.key}'},
          edited: m['editedAt'] != null,
        );
      }(),
  ];
  return list..sort((a, b) => a.createdAt!.compareTo(b.createdAt!));
}

List<Review> reviewsFrom(Iterable<fs.QueryDocumentSnapshot<Map<String, dynamic>>> docs) => [
  for (final d in docs)
    Review(
      uid: d.data()['uid'] as String?,
      name: d.data()['name'] as String? ?? 'Pengguna',
      tint: tintOf(d.data()['uid'] as String? ?? ''),
      stars: _int(d.data()['stars']).clamp(1, 5),
      date: d.data()['date'] as String? ?? '',
      text: d.data()['text'] as String? ?? '',
      verified: d.data()['verified'] == true,
      createdAt: _time(d.data()['createdAt']),
    ),
];
