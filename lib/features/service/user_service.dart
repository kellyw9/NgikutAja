import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show CollectionReference, DocumentReference, FieldValue, FirebaseFirestore, SetOptions;
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/foundation.dart' show VoidCallback, debugPrint;

import '../../core/profile_rules.dart';
import '../../data/app_state.dart';
import '../../data/models.dart' show Creator;
import '../../data/user_profile.dart';
import 'account_gate.dart';
import 'auth_service.dart';
import 'data_service.dart';
import 'friend_service.dart';
import 'invite_service.dart';
import 'photo_upload.dart';
import 'push_service.dart';
import 'social_service.dart';
import 'trip_store.dart';

/// Hasil cek ketersediaan username. unknown = belum bisa dicek (offline atau gagal).
enum UsernameStatus { available, taken, unknown }

/// Cek ketersediaan username dengan jeda 400 ms setelah berhenti mengetik (Pilih username, Edit profil).
/// Hasil hanya berlaku untuk username yang dicek ([statusOf]); [onUpdate] dipanggil saat hasil datang.
class UsernameChecker {
  UsernameChecker(this.onUpdate, {this.fallback = true});
  final VoidCallback onUpdate;

  /// Boleh kembali ke query profiles kalau handles/ ditolak server (lihat [UserService.checkUsername]).
  final bool fallback;

  Timer? _timer;
  String? _checking;
  String? _checked;
  UsernameStatus? _status;
  bool _disposed = false;

  /// Jadwalkan cek untuk [key]. Tidak dicek kalau [uid] null (belum login), username belum lolos
  /// [validateUsername], atau sudah pernah dicek.
  void schedule(String? uid, String key) {
    _timer?.cancel();
    if (uid == null || validateUsername(key) != null || _checked == key) {
      _checking = null;
      return;
    }
    _checking = key;
    _timer = Timer(const Duration(milliseconds: 400), () async {
      UsernameStatus s;
      try {
        s = await UserService().checkUsername(uid, key, fallback: fallback);
      } catch (e) {
        debugPrint('Ketersediaan username belum bisa dicek: $e');
        s = UsernameStatus.unknown;
      }
      if (_disposed || _checking != key) return; // sudah diketik ulang
      _checking = null;
      _checked = key;
      _status = s;
      onUpdate();
    });
  }

  bool isChecking(String key) => _checking == key;

  UsernameStatus? statusOf(String key) => _checked == key ? _status : null;

  /// Hasil simpan: username ternyata sudah diklaim akun lain.
  void markTaken(String key) {
    _checked = key;
    _status = UsernameStatus.taken;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}

/// Username yang diminta sudah diklaim akun lain (handles/{username} milik uid lain).
class UsernameTakenException implements Exception {
  const UsernameTakenException();

  @override
  String toString() => 'Username sudah dipakai';
}

/// Akun di users/{uid} (privat), profil publik di profiles/{uid}, dan klaim username unik di
/// handles/{username} = {uid} (username tanpa @, huruf kecil).
///
/// Selama rules untuk handles/ belum dipasang di server, setiap baca/tulis ke sana ditolak
/// (permission-denied). Semua alur di sini lalu kembali ke cara lama tanpa klaim, dan klaimnya
/// dicoba lagi saat login berikutnya ([claimOnLogin]).
class UserService {
  UserService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _doc(String uid) => _db.collection('users').doc(uid);
  DocumentReference<Map<String, dynamic>> _profile(String uid) => _db.collection('profiles').doc(uid);
  CollectionReference<Map<String, dynamic>> get _handles => _db.collection('handles');

  /// READ saja. Null kalau dokumennya belum ada.
  Future<UserProfile?> getProfile(String uid) async {
    final snap = await _doc(uid).get().timeout(const Duration(seconds: 8));
    return snap.exists ? UserProfile.fromFirestore(snap) : null;
  }

  /// CREATE kalau belum ada, lalu kembalikan profilnya (READ).
  Future<UserProfile> ensureProfile(User user, {String? name, Set<String>? interests}) async {
    final existing = await getProfile(user.uid);
    if (existing != null && existing.handle.isNotEmpty) return existing;

    final email = user.email ?? '';
    // Nama dari form Daftar sudah dicek validateName; nama dari akun Google dirapikan dulu
    // (emoji dibuang, maksimal 40 karakter, cadangan dari email atau "Pengguna").
    final given = name != null ? normalizeName(name) : sanitizeGoogleName(user.displayName, email: email);
    final candidates = usernameCandidates(email, user.uid);
    final data = <String, dynamic>{
      'name': given.isEmpty ? sanitizeGoogleName(null, email: email) : given,
      'email': email,
      'bio': '',
      if (interests != null) 'interests': interests.toList(),
      'createdAt': FieldValue.serverTimestamp(), // jam dari server, bukan jam HP
    };
    String handle;
    try {
      handle = await _createWithClaim(user.uid, data, candidates);
    } catch (e) {
      // handles/ belum boleh diakses (rules belum dipasang), offline, atau gagal lainnya: cara lama
      // tanpa klaim, supaya pendaftaran tidak rusak. Klaimnya dicoba lagi saat login berikutnya.
      debugPrint('Klaim username dilewati: $e');
      handle = '@${candidates.first}';
      await _doc(user.uid).set({...data, 'handle': handle});
    }
    return UserProfile(uid: user.uid, name: data['name'] as String, email: email, handle: handle, bio: '', interests: interests);
  }

  /// Daftar dengan username pilihan (Lengkapi pendaftaran setelah masuk Google, atau pulihkan akun yang
  /// setengah terhapus): users/{uid}, profiles/{uid}, dan handles/{username} dalam satu transaksi.
  /// users/{uid} lama (tanpa nama, sisa tulisan lain) ditimpa. Username sudah dipakai akun lain:
  /// [UsernameTakenException]. [username] harus sudah lolos [validateUsername].
  Future<UserProfile> register(String uid, {required String name, required String email, required String username, Set<String>? interests}) {
    final key = usernameKey(username);
    if (validateUsername(key) != null) throw ArgumentError.value(username, 'username', 'username tidak sah');
    final handle = '@$key';
    final clean = normalizeName(name);
    return _db.runTransaction((tx) async {
      final h = await tx.get(_handles.doc(key));
      if (h.exists && h.data()?['uid'] != uid) throw const UsernameTakenException();
      tx.set(_doc(uid), {
        'name': clean,
        'email': email,
        'bio': '',
        'handle': handle,
        if (interests != null) 'interests': interests.toList(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.set(_profile(uid), {'name': clean, 'handle': handle, 'handleLower': handle.toLowerCase(), 'bio': ''});
      if (!h.exists) tx.set(_handles.doc(key), {'uid': uid});
      return UserProfile(uid: uid, name: clean, email: email, handle: handle, bio: '', interests: interests);
    });
  }

  /// Akun baru dalam satu transaksi: users/{uid}, profiles/{uid}, dan handles/{username} untuk usulan
  /// pertama yang belum dipakai. Kalau semua usulan sudah dipakai, akun dibuat dengan usulan terakhir
  /// tanpa klaim; [claimOnLogin] lalu menandai akun ini harus memilih username.
  Future<String> _createWithClaim(String uid, Map<String, dynamic> data, List<String> candidates) {
    return _db.runTransaction((tx) async {
      // Transaksi: semua baca sebelum tulis.
      String? free;
      var claimed = false;
      for (final c in candidates) {
        final h = await tx.get(_handles.doc(c));
        if (!h.exists || h.data()?['uid'] == uid) {
          free = c;
          claimed = h.exists;
          break;
        }
      }
      final handle = '@${free ?? candidates.last}';
      tx.set(_doc(uid), {...data, 'handle': handle});
      tx.set(_profile(uid), {'name': data['name'], 'handle': handle, 'handleLower': handle.toLowerCase(), 'bio': data['bio']});
      // Klaim yang sudah milik akun ini tidak ditulis ulang (rules handles/ hanya mengizinkan create dan delete).
      if (free != null && !claimed) tx.set(_handles.doc(free), {'uid': uid});
      return handle;
    });
  }

  /// Saat login: terbitkan profil publik dari users/{uid} di server, lalu klaim username akun lama.
  /// - handles/{username} belum ada, username sah dan bukan cadangan: buat klaimnya (users tidak ditulis ulang).
  /// - sudah milik uid lain, tidak sah, atau cadangan: [AppState.needsHandle] = true.
  /// Gagal (handles/ belum boleh diakses karena rules belum dipasang, atau offline): dilewati diam-diam.
  ///
  /// Profil publik diambil dari server, bukan dari isi HP, supaya nama dan username sementara di HP
  /// (misalnya saat profil belum termuat) tidak menimpa profil publik.
  Future<void> claimOnLogin(AppState app, String uid, FriendService friends) async {
    Map<String, dynamic>? d;
    try {
      d = (await _doc(uid).get()).data();
    } catch (e) {
      debugPrint('Profil belum bisa dibaca: $e');
      return;
    }
    final handle = d?['handle'];
    if (d == null || handle is! String) return;
    final photo = d['photo'];
    friends
        .publishProfile(
          Creator(
            id: uid,
            name: d['name'] as String? ?? app.me.name,
            handle: handle,
            tint: 0,
            bio: d['bio'] as String? ?? '',
            followers: 0,
            following: 0,
            photo: photo is String && photo.startsWith('https://') ? photo : null,
          ),
        )
        .catchError((Object e) => debugPrint('Gagal menyimpan profil publik: $e'));

    try {
      final key = normalizeUsername(handle);
      if (validateUsername(key) != null) {
        // Belum tahu apakah handles/ sudah aktif: baca satu dokumen dulu (ditolak = belum aktif, dilewati).
        await _handles.doc('_').get();
        app.setNeedsHandle(uid, true);
        return;
      }
      final ref = _handles.doc(key);
      final snap = await ref.get();
      if (snap.exists) {
        app.setNeedsHandle(uid, snap.data()?['uid'] != uid);
        return;
      }
      final taken = await _db.runTransaction((tx) async {
        final h = await tx.get(ref);
        if (h.exists) return h.data()?['uid'] != uid;
        tx.set(ref, {'uid': uid});
        return false;
      });
      app.setNeedsHandle(uid, taken);
    } catch (e) {
      debugPrint('Klaim username dilewati: $e');
    }
  }

  /// Ketersediaan username [to] untuk akun [uid]: handles/{username} (milik sendiri dihitung tersedia).
  /// Kalau handles/ ditolak server (rules belum dipasang) dan [fallback], kembali ke query profiles
  /// where handleLower == '@username' selain milik sendiri. Gagal lainnya (offline): unknown.
  Future<UsernameStatus> checkUsername(String uid, String to, {bool fallback = true}) async {
    final key = usernameKey(to);
    if (validateUsername(key) != null) return UsernameStatus.unknown;
    try {
      final h = await _handles.doc(key).get();
      if (!h.exists) return UsernameStatus.available;
      return h.data()?['uid'] == uid ? UsernameStatus.available : UsernameStatus.taken;
    } catch (e) {
      if (!fallback || !isPermissionDenied(e)) {
        debugPrint('Ketersediaan username belum bisa dicek: $e');
        return UsernameStatus.unknown;
      }
    }
    try {
      final snap = await _db.collection('profiles').where('handleLower', isEqualTo: '@$key').limit(2).get();
      return snap.docs.any((d) => d.id != uid) ? UsernameStatus.taken : UsernameStatus.available;
    } catch (e) {
      debugPrint('Ketersediaan username belum bisa dicek: $e');
      return UsernameStatus.unknown;
    }
  }

  /// Ganti username dalam satu transaksi: handles/{baru} harus belum ada atau milik sendiri, klaim baru
  /// dibuat, handles/{lama} dihapus kalau milik sendiri, lalu users dan profiles diperbarui.
  /// [to] harus sudah lolos [validateUsername]. Melempar [UsernameTakenException] kalau sudah dipakai
  /// akun lain; error Firestore (misalnya permission-denied sebelum rules dipasang) dilempar apa adanya.
  /// Hasil: username baru dengan @.
  Future<String> changeHandle(String uid, {required String from, required String to}) {
    final next = usernameKey(to);
    final prev = usernameKey(from);
    if (validateUsername(next) != null) throw ArgumentError.value(to, 'to', 'username tidak sah');
    return _db.runTransaction((tx) async {
      final n = await tx.get(_handles.doc(next));
      // Klaim lama hanya ada untuk username yang sah.
      final o = prev == next || validateUsername(prev) != null ? null : await tx.get(_handles.doc(prev));
      if (n.exists && n.data()?['uid'] != uid) throw const UsernameTakenException();
      final handle = '@$next';
      if (!n.exists) tx.set(_handles.doc(next), {'uid': uid});
      if (o != null && o.exists && o.data()?['uid'] == uid) tx.delete(o.reference);
      tx.update(_doc(uid), {'handle': handle});
      tx.set(_profile(uid), {'handle': handle, 'handleLower': handle.toLowerCase()}, SetOptions(merge: true));
      return handle;
    });
  }

  /// UPDATE: hanya field yang dikirim yang berubah (update() tidak menyentuh field lain).
  Future<void> updateProfile(String uid, {String? name, String? handle, String? bio, Set<String>? interests}) async {
    final data = <String, dynamic>{};
    if (name != null) data['name'] = name.trim();
    if (handle != null) data['handle'] = handle;
    if (bio != null) data['bio'] = bio.trim();
    if (interests != null) data['interests'] = interests.toList();
    if (data.isEmpty) return;
    await _doc(uid).update(data);
  }

  /// Foto profil di users/{uid} (null = dihapus). Profil publik diperbarui lewat FriendService.publishProfile.
  Future<void> savePhoto(String uid, String? url) =>
      _doc(uid).set({'photo': url ?? FieldValue.delete()}, SetOptions(merge: true));

  /// Status akun saat login (lihat [accountGateOf]). Null = sudah terdaftar dan boleh masuk.
  Future<AccountGateKind?> gateOf(AuthAccount a) => accountGateOf(_db, a);
}

/// Akun yang sedang mendaftar lewat formulir Daftar (email): profilnya dibuat [syncAccount], jadi
/// AuthWrapper tidak memeriksa gerbang akun untuk uid ini.
final Set<String> registering = {};

/// Pemeriksa gerbang akun (diganti di tes). Gagal dibaca (offline): dianggap terdaftar, supaya sesi lama
/// tetap bisa dibuka tanpa sinyal; tulisan apa pun baru terjadi setelah profil dimuat.
@visibleForTesting
Future<AccountGateKind?> Function(AuthAccount a) gateCheck = (a) => UserService().gateOf(a);

Future<AccountGateKind?> _gate(AuthAccount a) async {
  try {
    return await gateCheck(a);
  } catch (e) {
    debugPrint('Status akun belum bisa dicek: $e');
    return null;
  }
}

/// Dipanggil setelah Daftar / Login: buat profil kalau belum ada, lalu isi AppState.
/// Tanpa [name] (Login): akun yang belum terdaftar, sedang dihapus, atau setengah terhapus TIDAK dibuatkan
/// profil; [AppState.gate] diisi dan hasilnya jenis gerbangnya (null = masuk seperti biasa).
Future<AccountGateKind?> syncAccount(AppState app, User user, {String? name}) async {
  if (name == null) {
    final kind = await _gate(AuthAccount.of(user));
    if (kind != null) {
      app.setGate(user.uid, kind);
      return kind;
    }
  }
  try {
    final service = UserService();
    final p = await service.ensureProfile(user, name: name, interests: app.interests);
    app.signInExternal(uid: user.uid, name: p.name, handle: p.handle, bio: p.bio, interests: p.interests, photo: p.photo);
    // Akun lama yang belum punya minat di server: kirim minat yang ada di HP ini.
    if (p.interests == null) {
      service.updateProfile(user.uid, interests: app.interests).catchError((Object e) => debugPrint('Gagal menyimpan minat: $e'));
    }
  } catch (_) {
    // Firestore gagal (offline/rules): tetap masuk memakai data akun Firebase.
    app.signInExternal(uid: user.uid, name: name ?? _googleName(user));
  }
  _syncData(app, user.uid);
  return null;
}

/// Hasil masuk Google: ke mana selanjutnya, akun Auth-nya, dan pesan (dibatalkan/gagal).
typedef GoogleOutcome = ({GoogleNext next, AuthAccount? account, String? message});

/// Masuk Google dari halaman Login ([fromRegister] false) atau Daftar. Profil hanya dimuat/dibuat untuk akun
/// yang sudah terdaftar; akun baru, sedang dihapus, atau setengah terhapus mengisi [AppState.gate] tanpa
/// menulis apa pun. Diganti di tes.
Future<GoogleOutcome> Function(AppState app, {required bool fromRegister}) googleEntry = _googleEntry;

Future<GoogleOutcome> _googleEntry(AppState app, {required bool fromRegister}) async {
  final r = await AuthService().loginWithGoogle();
  final user = r.user;
  if (user == null) {
    return (next: GoogleNext.stay, account: null, message: r.canceled ? 'Login dibatalkan' : 'Login Google gagal (${r.code}). Coba lagi.');
  }
  final a = AuthAccount.of(user);
  final kind = await _gate(a);
  final next = googleNext(kind, fromRegister: fromRegister);
  if (kind == null) {
    await syncAccount(app, user);
  } else {
    app.setGate(user.uid, kind);
  }
  return (next: next, account: a, message: null);
}

/// Profil yang sudah dibuat [UserService.register] (Lengkapi pendaftaran): isi AppState lalu sambungkan data.
void enterRegistered(AppState app, String uid, UserProfile p) {
  app.signInExternal(uid: uid, name: p.name, handle: p.handle, bio: p.bio, interests: p.interests, photo: p.photo);
  _syncData(app, uid);
}

/// Akun yang datanya sudah disambungkan. Login dari halaman Login memanggil syncAccount,
/// dan AuthWrapper ikut memanggil loadAccount begitu Firebase melaporkan akun masuk.
String? _syncedUid;

/// Sambungkan penyimpanan, lalu muat data akun di latar belakang.
void _syncData(AppState app, String uid) {
  if (_syncedUid == uid && app.loggedIn) return;
  // Hanya untuk akun Firebase yang sedang aktif; selain itu semua bacaan ditolak rules (permission-denied).
  if (!_isCurrentFirebaseUser(uid)) return;
  _syncedUid = uid;
  void onChange() {
    if (app.loggedIn && app.uid == uid) return;
    if (_syncedUid == uid) _syncedUid = null;
    app.removeListener(onChange);
  }

  app.addListener(onChange);
  app.onInterestsChanged = (picked) {
    if (!app.writesAs(uid)) return;
    UserService().updateProfile(uid, interests: picked).catchError((Object e) => debugPrint('Gagal menyimpan minat: $e'));
  };
  app.onProfilePhotoChanged = (url) async {
    if (app.writesAs(uid)) await UserService().savePhoto(uid, url);
  };
  final data = DataService(uid)..connect(app);
  final social = SocialService(uid)..connect(app);
  social.watchActivity(app);
  social.watchStories(app);
  final friends = FriendService(uid)..connect(app);
  PushService(uid).connect(app);
  PhotoUploader().connect(app);
  // Profil publik dan klaim username dari data users/{uid} di server (lihat claimOnLogin).
  UserService().claimOnLogin(app, uid, friends);
  friends.watch(app);
  friends.startPresence(app);
  // Undangan trip bersama (invites/). Rules belum terpasang = dianggap kosong, kirim memakai cara sementara.
  InviteService(uid)
    ..connect(app)
    ..watchIncoming(app)
    ..watchOwned(app);
  // Trip dimuat setelah itinerary, supaya trip bisa dihubungkan ke itinerary asalnya.
  // Angka sosial juga menunggu itinerary, supaya itinerary pengguna dan contoh bisa dibedakan.
  data.load(app).then((_) {
    TripStore.start(app, uid);
    social.load(app);
  });
}

/// Tamu: muat itinerary yang diterbitkan pengguna dan angka sosialnya (koleksi yang boleh dibaca tanpa login).
void startGuest(AppState app) {
  if (app.loggedIn) return;
  _syncedUid = null;
  DataService('').refreshFeed(app);
  SocialService('').watchStats(app);
}

/// Dipanggil saat aplikasi dibuka dengan sesi lama: hanya membaca, tidak menulis.
Future<void> loadAccount(AppState app, User user) async {
  // Formulir Daftar sedang membuat profil akun ini (syncAccount): tidak perlu dicek.
  if (registering.contains(user.uid)) return;
  // Belum terdaftar (masuk Google pertama kali), sedang dihapus, atau setengah terhapus: jangan muat dan
  // jangan tulis apa pun; AuthWrapper menampilkan AccountGatePage.
  final kind = await _gate(AuthAccount.of(user));
  if (kind != null) {
    app.setGate(user.uid, kind);
    return;
  }
  UserProfile? p;
  try {
    // Sinyal jelek: jangan tertahan di layar pembuka; profil lengkap menyusul dari sinkronisasi.
    p = await UserService().getProfile(user.uid).timeout(const Duration(seconds: 6));
  } catch (_) {}
  app.signInExternal(uid: user.uid, name: p?.name ?? _googleName(user), handle: p?.handle, bio: p?.bio, interests: p?.interests, photo: p?.photo);
  _syncData(app, user.uid);
}

/// displayName akun Firebase yang sudah dirapikan, atau null kalau tidak ada (nama di HP tidak ditimpa).
String? _googleName(User user) => user.displayName == null ? null : sanitizeGoogleName(user.displayName, email: user.email ?? '');

bool _isCurrentFirebaseUser(String uid) {
  try {
    return FirebaseAuth.instance.currentUser?.uid == uid;
  } catch (_) {
    return true; // Firebase belum disiapkan (tes): tidak ada yang bisa dicek.
  }
}
