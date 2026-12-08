import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../../data/app_state.dart';
import '../../data/models.dart';
import 'data_service.dart' show tintOf;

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
/// - chats/{a}_{b}/messages: isi chat, hanya untuk dua akun yang berteman.
/// - phoneIndex/{hash}: nomor HP (hash) ke uid, untuk mencari teman dari kontak.
class FriendService {
  FriendService(this.uid, {fs.FirebaseFirestore? db}) : _db = db ?? fs.FirebaseFirestore.instance;
  final String uid;
  final fs.FirebaseFirestore _db;

  /// Pemantau teman dan permintaan. Hanya satu set yang aktif, milik akun yang sedang masuk.
  static final List<StreamSubscription<Object?>> _watchers = [];

  fs.CollectionReference<Map<String, dynamic>> get _profiles => _db.collection('profiles');
  fs.CollectionReference<Map<String, dynamic>> get _requests => _db.collection('friendRequests');
  fs.CollectionReference<Map<String, dynamic>> get _friendships => _db.collection('friendships');
  fs.DocumentReference<Map<String, dynamic>> _request(String from, String to) => _requests.doc('${from}_$to');
  fs.CollectionReference<Map<String, dynamic>> _messages(String friendId) =>
      _db.collection('chats').doc(pairId(uid, friendId)).collection('messages');

  void connect(AppState app) {
    app.onFriendRequest = (to) => _run(request(app.me, to));
    app.onFriendRequestCanceled = (to) => _run(_request(uid, to.id).delete());
    app.onFriendAnswered = (r, accept) => _run(answer(app.me, r, accept: accept));
    app.onUnfriend = (p) => _run(_friendships.doc(pairId(uid, p.id)).delete());
    // Pesan tersimpan dulu, baru backend diminta mengabari teman (backend memeriksa pesannya ada).
    app.onMessageSent = (to, m) => _run(sendMessage(to.id, m).then((_) => app.onPushEvent?.call({'kind': 'chat', 'friendId': to.id, 'messageId': m.id})));
    app.onWatchChat = messages;
    app.onSearchPeople = search;
    app.onMatchContacts = matchContacts;
    app.onPhoneChanged = (phone) => _run(savePhone(phone));
    app.onProfileChanged = (me) => _run(publishProfile(me));
  }

  void _run(Future<void> job) => job.catchError((Object e) => debugPrint('Gagal menyimpan data teman: $e'));

  /// Profil publik untuk pencarian akun. Dipanggil setiap login dan setiap profil diubah.
  Future<void> publishProfile(Creator me) => _profiles.doc(uid).set({
    'name': me.name,
    'handle': me.handle,
    'handleLower': me.handle.toLowerCase(),
    'bio': me.bio,
  });

  Person _person(String id, Map<String, dynamic>? m) =>
      Person(m?['name'] as String? ?? 'Pengguna', m?['handle'] as String? ?? '', tintOf(id), id);

  /// Pantau teman dan permintaan secara langsung, supaya permintaan baru langsung terlihat.
  void watch(AppState app) {
    for (final w in _watchers) {
      w.cancel();
    }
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
          app.applyFriends(uid, incoming: list);
        }, onError: (Object e) => debugPrint('Gagal memuat permintaan teman: $e')),
      )
      ..add(
        _requests.where('from', isEqualTo: uid).snapshots().listen((snap) {
          app.applyFriends(uid, outgoing: {for (final d in snap.docs) d.data()['to'] as String? ?? ''});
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
          }
          app.applyFriends(uid, friends: list..sort((a, b) => a.name.compareTo(b.name)));
          app.applyLastChats(uid, last);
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
  Future<void> answer(Creator me, FriendRequest r, {required bool accept}) {
    final req = _request(r.from.id, uid);
    if (!accept) return req.delete();
    final members = [uid, r.from.id]..sort();
    return (_db.batch()
          ..set(_friendships.doc(pairId(uid, r.from.id)), {
            'members': members,
            'people': {
              uid: {'name': me.name, 'handle': me.handle},
              r.from.id: {'name': r.from.name, 'handle': r.from.handle},
            },
            'since': fs.FieldValue.serverTimestamp(),
          })
          ..delete(req))
        .commit();
  }

  Stream<List<ChatMessage>> messages(String friendId) => _messages(friendId).orderBy('at').limitToLast(200).snapshots().map(
    (snap) => [
      for (final d in snap.docs)
        ChatMessage(
          id: d.id,
          from: d.data()['from'] as String? ?? '',
          text: d.data()['text'] as String? ?? '',
          // Pesan yang baru dikirim belum punya jam server: pakai jam HP sementara.
          at: (d.data()['at'] as fs.Timestamp?)?.toDate() ?? DateTime.now(),
        ),
    ],
  );

  Future<void> sendMessage(String friendId, ChatMessage m) => (_db.batch()
        ..set(_messages(friendId).doc(m.id), {'from': uid, 'text': m.text, 'at': fs.FieldValue.serverTimestamp()})
        ..update(_friendships.doc(pairId(uid, friendId)), {'lastText': m.text, 'lastFrom': uid, 'lastAt': fs.FieldValue.serverTimestamp()}))
      .commit();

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
