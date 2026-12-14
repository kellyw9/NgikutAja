import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState;

import '../../data/services.dart' show PhotoStore;

import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/profile_directory.dart';
import '../../core/profile_rules.dart' show usernameKey, validateUsername;
import 'data_service.dart' show isPermissionDenied, serverReason, showSyncMessage, tintOf;

/// Nomor HP Indonesia ke bentuk 62xxxxxxxx: hanya angka, awalan 0 atau 8 diganti 62.
/// Kosong kalau terlalu pendek untuk jadi nomor HP.
String normalizePhone(String raw) {
  var d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('0')) d = '62${d.substring(1)}';
  if (d.startsWith('8')) d = '62$d';
  return d.length < 10 ? '' : d;
}

/// Kunci indeks nomor HP. Nomor disimpan sebagai hash supaya tidak terbaca langsung di database.
/// Catatan: nomor HP mudah ditebak satu per satu, jadi hash ini menyamarkan, bukan merahasiakan.
String phoneKey(String raw) => sha256.convert(utf8.encode('ngikutaja:${normalizePhone(raw)}')).toString();

/// Id dokumen pertemanan dan chat untuk dua akun: uid yang lebih kecil di depan.
String pairId(String a, String b) => a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';

/// Teman, permintaan pertemanan, chat, dan pencarian akun.
///
/// Koleksi:
/// - profiles/{uid}: nama dan username yang boleh dibaca akun lain (users/{uid} berisi email, jadi privat).
/// - friendRequests/{dari}_{ke}: permintaan yang belum dijawab.
/// - friendships/{a}_{b}: dua akun yang sudah berteman, plus ringkasan pesan terakhir.
/// - chats/{a}_{b}/messages: isi chat (teks, foto, pesan suara, balasan, reaksi), hanya untuk dua akun yang berteman.
///   Ringkasan pesan terakhir, kapan terakhir dilihat (`seen`), dan tanda mengetik (`typing`) ada di dokumen pertemanan.
/// - presence/{uid}: online atau kapan terakhir aktif, hanya bisa dibaca teman.
/// - phoneIndex/{hash}: nomor HP (hash) ke uid, untuk mencari teman dari kontak.
class FriendService {
  FriendService(this.uid, {fs.FirebaseFirestore? db, void Function(String message)? notify})
    : _db = db ?? fs.FirebaseFirestore.instance,
      _notify = notify ?? showSyncMessage;
  final String uid;
  final fs.FirebaseFirestore _db;

  /// Pesan di bawah layar halaman mana pun (mis. "Ana menerima permintaan pertemananmu").
  final void Function(String message) _notify;

  /// Keadaan mentah dari server: id pengirim permintaan masuk, tujuan permintaan keluar, dan teman.
  /// [AppState] menyembunyikan permintaan dari/ke teman; di sini dipakai untuk membersihkannya.
  Set<String> _inIds = {}, _outIds = {}, _friendIds = {};

  /// Permintaan yang sedang dihapus karena sudah berteman (tidak dihapus dua kali).
  final Set<String> _tidying = {};

  /// Tujuan permintaan yang pernah dikirim akun ini selama aplikasi terbuka. Kalau salah satunya
  /// muncul sebagai teman baru, berarti permintaannya diterima: pengirim diberi tahu.
  final Set<String> _asked = {};

  /// Teman yang diterima dari HP ini sendiri (tidak perlu pemberitahuan "menerima permintaanmu").
  final Set<String> _acceptedHere = {};

  /// Snapshot pertemanan pertama sudah diterima.
  bool _friendsLoaded = false;

  /// Pemantau teman dan permintaan. Hanya satu set yang aktif, milik akun yang sedang masuk.
  static final List<StreamSubscription<Object?>> _watchers = [];

  /// Pemantau status aktif per teman.
  static final Map<String, StreamSubscription<Object?>> _presence = {};

  /// Penanda online milik sendiri: dikirim saat aplikasi dibuka dan tiap menit selama terbuka.
  static AppLifecycleListener? _life;
  static Timer? _beat;

  /// Tanda mengetik terakhir dari teman (untuk mengenali pembaruan baru) dan kapan terakhir mengirim tanda sendiri.
  final Map<String, Object?> _typingSeen = {};
  final Map<String, DateTime> _typingSent = {};
  final Map<String, DateTime> _seenSent = {};

  fs.CollectionReference<Map<String, dynamic>> get _profiles => _db.collection('profiles');
  fs.CollectionReference<Map<String, dynamic>> get _requests => _db.collection('friendRequests');
  fs.CollectionReference<Map<String, dynamic>> get _friendships => _db.collection('friendships');
  fs.DocumentReference<Map<String, dynamic>> _request(String from, String to) => _requests.doc('${from}_$to');
  fs.CollectionReference<Map<String, dynamic>> _messages(String friendId) =>
      _db.collection('chats').doc(pairId(uid, friendId)).collection('messages');

  void connect(AppState app) {
    _app = app;
    app.onFriendRequest = (to) => _attempt('Permintaan pertemanan gagal dikirim', () => request(app.me, to));
    app.onFriendRequestCanceled = (to) {
      _asked.remove(to.id);
      return _attempt('Permintaan pertemanan gagal dibatalkan', () => _request(uid, to.id).delete());
    };
    app.onFriendAnswered = (r, accept) => _attempt('Permintaan pertemanan gagal dijawab', () => answer(app.me, r, accept: accept));
    app.onUnfriend = (p) => _run(() => _friendships.doc(pairId(uid, p.id)).delete());
    app.onMessageSent = (to, m) => _deliver(app, to, m);
    app.onReact = (to, m, emoji) => _run(() => react(to.id, m.id, emoji));
    app.onDeleteMessage = (to, m, last) => _run(() => deleteMessage(to.id, m, last));
    app.onTyping = (to, typing) => _run(() => setTyping(to.id, typing));
    app.onSeen = (id) => _run(() => markSeen(app, id));
    app.onActivityVisibility = (visible) => _run(() => visible ? publishPresence(online: true) : _db.collection('presence').doc(uid).delete());
    app.onWatchChat = messages;
    app.onSearchPeople = search;
    app.onFindByHandle = findByHandle;
    app.onMatchContacts = matchContacts;
    app.onPhoneChanged = (phone) => _run(() => savePhone(phone));
    app.onProfileChanged = (me) => _run(() => publishProfile(me));
    // Foto profil dan tanda "akun dihapus" untuk semua avatar (lihat Profiles).
    // Hanya selama akun ini masih masuk (tamu tidak boleh membaca profiles/, lihat firestore.rules).
    Profiles.instance.loader = (id) async => _live ? ProfileInfo.fromMap((await _profiles.doc(id).get()).data()) : null;
  }

  /// Akun yang hook-nya dipasang [connect] atau [startPresence].
  AppState? _app;

  /// Akun ini masih masuk (bukan tamu, belum keluar): hanya saat itu layanan ini menulis.
  bool get _live => _app?.writesAs(uid) ?? false;

  /// Tulisan baru dibuat kalau akun ini masih masuk: setelah keluar (atau jadi tamu) hook lama tidak mengirim apa pun.
  void _run(Future<void> Function() write) {
    if (_live) write().catchError((Object e) => debugPrint('Gagal menyimpan data teman: $e'));
  }

  /// Jalankan [job]. Null = berhasil; gagal = alasan singkat untuk pengguna (detailnya hanya di log).
  Future<String?> _attempt(String what, Future<void> Function() job) async {
    if (!_live) return 'Masuk dulu untuk memakai fitur teman.';
    try {
      await job();
      return null;
    } catch (e) {
      debugPrint('$what: $e');
      return serverReason(e);
    }
  }

  /// Permintaan yang masih ada antara akun ini dan teman (mis. keduanya saling mengirim, atau
  /// permintaan baru muncul setelah berteman) dihapus. Dua arah boleh dihapus: rules mengizinkan
  /// pengirim maupun penerima. Hanya dokumen yang memang terlihat ada yang dihapus.
  void _tidy() {
    if (!_live) return;
    final stale = [
      for (final id in _outIds.intersection(_friendIds)) '${uid}_$id',
      for (final id in _inIds.intersection(_friendIds)) '${id}_$uid',
    ];
    for (final docId in stale) {
      if (!_tidying.add(docId)) continue;
      _requests.doc(docId).delete().catchError((Object e) => debugPrint('Permintaan lama $docId gagal dihapus: $e')).whenComplete(() => _tidying.remove(docId));
    }
  }

  /// Profil publik untuk pencarian akun. Dipanggil setiap login dan setiap profil diubah.
  /// Foto hanya alamat Cloudinary (foto yang belum terunggah tidak ditulis).
  Future<void> publishProfile(Creator me) {
    final photo = me.photo;
    final url = photo != null && photo.startsWith('https://res.cloudinary.com/') ? photo : null;
    return _profiles.doc(uid).set({
      'name': me.name,
      'handle': me.handle,
      'handleLower': me.handle.toLowerCase(),
      'bio': me.bio,
      'photo': ?url,
    });
  }

  Person _person(String id, Map<String, dynamic>? m) =>
      Person(m?['name'] as String? ?? 'Pengguna', m?['handle'] as String? ?? '', tintOf(id), id);

  /// Pantau teman dan permintaan secara langsung, supaya permintaan baru langsung terlihat.
  void watch(AppState app) {
    _app = app;
    for (final w in _watchers) {
      w.cancel();
    }
    for (final p in _presence.values) {
      p.cancel();
    }
    _presence.clear();
    _friendsLoaded = false;
    _inIds = {};
    _outIds = {};
    _friendIds = {};
    _watchers
      ..clear()
      ..add(
        _requests.where('to', isEqualTo: uid).snapshots().listen((snap) {
          final list = [
            for (final d in snap.docs)
              FriendRequest(
                from: Person(d.data()['fromName'] as String? ?? 'Pengguna', d.data()['fromHandle'] as String? ?? '', tintOf(d.data()['from'] as String? ?? ''), d.data()['from'] as String? ?? ''),
                at: (d.data()['at'] as fs.Timestamp?)?.toDate() ?? DateTime.now(),
              ),
          ]..sort((a, b) => b.at.compareTo(a.at));
          _inIds = {for (final r in list) r.from.id};
          app.applyFriends(uid, incoming: list);
          _tidy();
        }, onError: (Object e) => debugPrint('Gagal memuat permintaan teman: $e')),
      )
      ..add(
        _requests.where('from', isEqualTo: uid).snapshots().listen((snap) {
          _outIds = {for (final d in snap.docs) d.data()['to'] as String? ?? ''};
          _asked.addAll(_outIds);
          app.applyFriends(uid, outgoing: _outIds);
          _tidy();
        }, onError: (Object e) => debugPrint('Gagal memuat permintaan terkirim: $e')),
      )
      ..add(
        _friendships.where('members', arrayContains: uid).snapshots().listen((snap) {
          final list = <Person>[];
          final last = <String, ChatMessage>{};
          for (final d in snap.docs) {
            final members = List<String>.from(d.data()['members'] as List? ?? const []);
            final other = members.firstWhere((m) => m != uid, orElse: () => '');
            if (other.isEmpty) continue;
            final people = d.data()['people'] as Map<String, dynamic>? ?? const {};
            list.add(_person(other, people[other] as Map<String, dynamic>?));
            // Ringkasan pesan terakhir untuk kotak masuk, tanpa membuka percakapannya.
            final text = d.data()['lastText'] as String?;
            final at = (d.data()['lastAt'] as fs.Timestamp?)?.toDate();
            if (text != null && at != null) {
              last[other] = ChatMessage(id: 'last_$other', from: d.data()['lastFrom'] as String? ?? '', text: text, at: at);
            }
            // Kapan teman terakhir membuka chat ini (untuk "Dilihat").
            final seen = ((d.data()['seen'] as Map?)?[other] as fs.Timestamp?)?.toDate();
            if (seen != null) app.seenBy[other] = seen;
            // Tanda mengetik: setiap nilai baru berarti teman masih mengetik.
            final typing = (d.data()['typing'] as Map?)?[other];
            if (typing != _typingSeen[other]) {
              final had = _typingSeen.containsKey(other);
              _typingSeen[other] = typing;
              if (typing != null) {
                app.applyTyping(other, true);
              } else if (had) {
                app.applyTyping(other, false);
              }
            }
          }
          // Teman baru yang dulu diminta akun ini: permintaannya diterima di HP teman.
          // Snapshot pertama hanya isi awal, bukan kejadian baru.
          final added = {for (final p in list) p.id}.difference(_friendIds);
          final first = !_friendsLoaded;
          _friendsLoaded = true;
          _friendIds = {for (final p in list) p.id};
          if (!first) {
            for (final p in list.where((p) => added.contains(p.id) && _asked.contains(p.id) && !_acceptedHere.contains(p.id))) {
              _notify('${p.name} menerima permintaan pertemananmu.');
            }
          }
          _asked.removeAll(added);
          _acceptedHere.removeAll(added);
          app.applyFriends(uid, friends: list..sort((a, b) => a.name.compareTo(b.name)));
          app.applyLastChats(uid, last);
          _watchPresence(app, {for (final p in list) p.id});
          _tidy();
        }, onError: (Object e) => debugPrint('Gagal memuat teman: $e')),
      );
    _db.collection('users').doc(uid).get().then((d) => app.applyPhone(uid, d.data()?['phone'] as String?), onError: (Object e) => debugPrint('Gagal memuat nomor HP: $e'));
  }

  Future<void> request(Creator me, Person to) => _request(uid, to.id).set({
    'from': uid,
    'to': to.id,
    'fromName': me.name,
    'fromHandle': me.handle,
    'at': fs.FieldValue.serverTimestamp(),
  });

  /// Terima: buat dokumen pertemanan dan hapus permintaannya dalam satu batch. Tolak: hapus permintaan saja.
  /// Permintaan dari akun ini ke orang yang sama (saling mengirim) dihapus terpisah setelahnya oleh [_tidy],
  /// supaya penerimaan tidak ikut gagal kalau dokumen itu sudah dihapus di HP lain.
  Future<void> answer(Creator me, FriendRequest r, {required bool accept}) async {
    final req = _request(r.from.id, uid);
    if (!accept) return req.delete();
    _acceptedHere.add(r.from.id);
    final members = [uid, r.from.id]..sort();
    await (_db.batch()
          ..set(_friendships.doc(pairId(uid, r.from.id)), {
            'members': members,
            'people': {
              uid: {'name': me.name, 'handle': me.handle},
              r.from.id: {'name': r.from.name, 'handle': r.from.handle},
            },
            'since': fs.FieldValue.serverTimestamp(),
          })
          ..delete(req))
        .commit()
        .catchError((Object e) {
          _acceptedHere.remove(r.from.id);
          throw e;
        });
  }

  Stream<List<ChatMessage>> messages(String friendId) =>
      // Dengan metadata: pesan yang belum diterima server ditandai "Mengirim...".
      _messages(friendId).orderBy('at').limitToLast(200).snapshots(includeMetadataChanges: true).map(
        (snap) => [
          for (final d in snap.docs)
            ChatMessage(
              id: d.id,
              from: d.data()['from'] as String? ?? '',
              text: d.data()['text'] as String? ?? '',
              // Pesan yang baru dikirim belum punya jam server: pakai jam HP sementara.
              at: (d.data()['at'] as fs.Timestamp?)?.toDate() ?? DateTime.now(),
              photo: d.data()['photo'] as String?,
              audio: d.data()['audio'] as String?,
              duration: (d.data()['duration'] as num?)?.toInt(),
              reply: ChatReply.fromMap(d.data()['replyTo']),
              itinerary: SharedItinerary.fromMap(d.data()['itinerary']),
              reactions: {
                for (final e in ((d.data()['reactions'] as Map?) ?? const {}).entries)
                  if (e.value is String) '${e.key}': e.value as String,
              },
              state: d.metadata.hasPendingWrites ? SendState.sending : SendState.sent,
            ),
        ],
      );

  /// Unggah foto atau suara kalau ada, simpan pesan, lalu minta backend mengabari teman.
  void _deliver(AppState app, Person to, ChatMessage m) {
    if (!_live) return app.markSendState(to.id, m.id, SendState.failed);
    sendMessage(to.id, m, upload: app.onUploadMedia).then((_) {
      app.markSendState(to.id, m.id, SendState.sent);
      app.onPushEvent?.call({'kind': 'chat', 'friendId': to.id, 'messageId': m.id});
    }).catchError((Object e) {
      debugPrint('Pesan tidak terkirim: $e');
      app.markSendState(to.id, m.id, SendState.failed);
    });
  }

  Future<void> sendMessage(String friendId, ChatMessage m, {Future<String?> Function(Uint8List bytes, String kind)? upload}) async {
    var photo = m.photo, audio = m.audio;
    // Foto dan suara diunggah dulu; Firestore hanya menyimpan alamatnya.
    if (photo != null && !photo.startsWith('https://')) {
      final bytes = PhotoStore.get(photo);
      photo = bytes == null || upload == null ? null : await upload(bytes, 'image');
      if (photo == null) throw StateError('Foto belum bisa diunggah.');
    }
    if (audio != null && !audio.startsWith('https://')) {
      audio = upload == null || kIsWeb ? null : await upload(await File(audio).readAsBytes(), 'audio');
      if (audio == null) throw StateError('Pesan suara belum bisa diunggah.');
    }
    await (_db.batch()
          ..set(_messages(friendId).doc(m.id), {
            'from': uid,
            'text': m.text,
            'at': fs.FieldValue.serverTimestamp(),
            'photo': ?photo,
            'audio': ?audio,
            'duration': ?m.duration,
            'replyTo': ?m.reply?.toMap(),
            'itinerary': ?m.itinerary?.toMap(),
          })
          ..update(_friendships.doc(pairId(uid, friendId)), {'lastText': m.summary, 'lastFrom': uid, 'lastAt': fs.FieldValue.serverTimestamp()}))
        .commit();
  }

  /// Reaksi milik akun ini di satu pesan (null = dihapus).
  Future<void> react(String friendId, String messageId, String? emoji) =>
      _messages(friendId).doc(messageId).update({'reactions.$uid': emoji ?? fs.FieldValue.delete()});

  /// Hapus pesan sendiri. Ringkasan di kotak masuk diganti pesan sebelumnya.
  Future<void> deleteMessage(String friendId, ChatMessage m, ChatMessage? newLast) => (_db.batch()
        ..delete(_messages(friendId).doc(m.id))
        ..update(
          _friendships.doc(pairId(uid, friendId)),
          newLast == null
              ? {'lastText': fs.FieldValue.delete(), 'lastFrom': fs.FieldValue.delete(), 'lastAt': fs.FieldValue.delete()}
              : {'lastText': newLast.summary, 'lastFrom': newLast.from, 'lastAt': fs.Timestamp.fromDate(newLast.at)},
        ))
      .commit();

  /// Tanda mengetik: diperbarui paling sering tiap 3 detik selama mengetik, dihapus saat berhenti.
  Future<void> setTyping(String friendId, bool typing) async {
    final now = DateTime.now();
    final last = _typingSent[friendId];
    if (typing && last != null && now.difference(last) < const Duration(seconds: 3)) return;
    if (!typing && last == null) return;
    typing ? _typingSent[friendId] = now : _typingSent.remove(friendId);
    await _friendships.doc(pairId(uid, friendId)).update({'typing.$uid': typing ? fs.FieldValue.serverTimestamp() : fs.FieldValue.delete()});
  }

  /// Tandai chat sudah dilihat, hanya kalau ada pesan teman yang belum ditandai.
  Future<void> markSeen(AppState app, String friendId) async {
    final latest = app.chatWith(friendId).lastWhere((m) => m.from == friendId, orElse: () => app.lastChats[friendId] ?? ChatMessage(id: '', from: '', text: '', at: DateTime(2000)));
    if (latest.from != friendId) return;
    final sent = _seenSent[friendId];
    if (sent != null && !latest.at.isAfter(sent)) return;
    _seenSent[friendId] = latest.at;
    await _friendships.doc(pairId(uid, friendId)).update({'seen.$uid': fs.FieldValue.serverTimestamp()});
  }

  /// Status aktif sendiri. Tidak dikirim kalau "Tampilkan status aktif" dimatikan.
  Future<void> publishPresence({required bool online}) =>
      _db.collection('presence').doc(uid).set({'online': online, 'at': fs.FieldValue.serverTimestamp()});

  /// Kirim tanda online saat aplikasi dibuka dan tiap menit, tanda offline saat ditinggalkan.
  void startPresence(AppState app) {
    _life?.dispose();
    _beat?.cancel();
    _app = app;
    // Setelah keluar akun (atau ganti akun, atau jadi tamu) penanda berhenti, supaya tidak menulis atas nama akun lama.
    bool active() => app.writesAs(uid) && app.settings['activity'] != false;

    void online() {
      if (!active()) return;
      _run(() => publishPresence(online: true));
      _beat?.cancel();
      _beat = Timer.periodic(const Duration(minutes: 1), (t) {
        if (!app.writesAs(uid)) return t.cancel();
        if (active()) _run(() => publishPresence(online: true));
      });
    }

    void offline() {
      _beat?.cancel();
      if (active()) _run(() => publishPresence(online: false));
    }

    _life = AppLifecycleListener(
      onStateChange: (s) {
        if (s == AppLifecycleState.resumed) online();
        if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden || s == AppLifecycleState.detached) offline();
      },
    );
    online();
  }

  /// Pantau status aktif teman (dibaca langsung dari dokumen presence masing-masing).
  void _watchPresence(AppState app, Set<String> ids) {
    for (final id in _presence.keys.where((k) => !ids.contains(k)).toList()) {
      _presence.remove(id)?.cancel();
    }
    for (final id in ids.where((k) => !_presence.containsKey(k))) {
      _presence[id] = _db.collection('presence').doc(id).snapshots().listen(
        (d) => app.applyPresence(
          id,
          d.exists ? Presence(online: d.data()?['online'] == true, at: (d.data()?['at'] as fs.Timestamp?)?.toDate()) : null,
        ),
        onError: (Object e) => debugPrint('Status aktif $id tidak bisa dibaca: $e'),
      );
    }
  }

  /// Cari akun dari awal username (dengan atau tanpa @). Akun sendiri tidak ikut.
  Future<List<Person>> search(String q) async {
    final t = q.trim().toLowerCase().replaceFirst('@', '');
    if (t.length < 2) return const [];
    final from = '@$t';
    final snap = await _profiles.where('handleLower', isGreaterThanOrEqualTo: from).where('handleLower', isLessThan: '$from').limit(15).get();
    return [
      for (final d in snap.docs)
        if (d.id != uid) _person(d.id, d.data()),
    ];
  }

  /// Akun dengan username persis [handle] (dengan atau tanpa @, huruf besar/kecil diabaikan). Null = tidak ada.
  /// Akun sendiri ikut dikembalikan, supaya pemanggil bisa memberi pesan "Ini akunmu sendiri".
  /// Username unik: handles/{username} lalu profiles/{uid}. Kalau handles/ ditolak server (rules belum
  /// dipasang) atau username itu belum diklaim, kembali ke query handleLower.
  Future<Person?> findByHandle(String handle) async {
    final t = handle.trim().toLowerCase().replaceFirst('@', '');
    if (t.isEmpty) return null;
    if (validateUsername(usernameKey(t)) == null) {
      try {
        final id = (await _db.collection('handles').doc(t).get()).data()?['uid'];
        if (id is String) {
          final p = await _profiles.doc(id).get();
          if (p.exists) return _person(p.id, p.data());
        }
      } catch (e) {
        if (!isPermissionDenied(e)) rethrow;
      }
    }
    final snap = await _profiles.where('handleLower', isEqualTo: '@$t').limit(1).get();
    if (snap.docs.isEmpty) return null;
    final d = snap.docs.first;
    return _person(d.id, d.data());
  }

  /// Nomor dari kontak HP yang terdaftar di NgikutAja. Nomor tidak dikirim, hanya hash-nya yang dicari.
  Future<List<Person>> matchContacts(List<String> phones) async {
    final keys = {for (final p in phones) if (normalizePhone(p).isNotEmpty) phoneKey(p)}.take(500).toList();
    final found = <String>{};
    for (var i = 0; i < keys.length; i += 30) {
      final docs = await Future.wait([for (final k in keys.skip(i).take(30)) _db.collection('phoneIndex').doc(k).get()]);
      for (final d in docs) {
        final id = d.data()?['uid'] as String?;
        if (id != null && id != uid) found.add(id);
      }
    }
    final profiles = await Future.wait([for (final id in found) _profiles.doc(id).get()]);
    return [for (final p in profiles) if (p.exists) _person(p.id, p.data())];
  }

  /// Simpan nomor di profil privat dan perbarui indeks hash-nya. Null = hapus nomor.
  Future<void> savePhone(String? phone) async {
    final user = _db.collection('users').doc(uid);
    final old = (await user.get()).data()?['phone'] as String?;
    final batch = _db.batch();
    if (old != null && normalizePhone(old).isNotEmpty) batch.delete(_db.collection('phoneIndex').doc(phoneKey(old)));
    if (phone != null && normalizePhone(phone).isNotEmpty) batch.set(_db.collection('phoneIndex').doc(phoneKey(phone)), {'uid': uid});
    batch.set(user, {'phone': phone}, fs.SetOptions(merge: true));
    await batch.commit();
  }
}
