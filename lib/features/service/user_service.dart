import 'package:cloud_firestore/cloud_firestore.dart' show DocumentReference, FieldValue, FirebaseFirestore;
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:flutter/foundation.dart' show debugPrint;

import '../../core/profile_rules.dart';
import '../../data/app_state.dart';
import '../../data/user_profile.dart';
import 'data_service.dart';
import 'friend_service.dart';
import 'photo_upload.dart';
import 'push_service.dart';
import 'social_service.dart';
import 'trip_store.dart';

class UserService {
  UserService({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _doc(String uid) => _db.collection('users').doc(uid);

  /// READ saja. Null kalau dokumennya belum ada.
  Future<UserProfile?> getProfile(String uid) async {
    final snap = await _doc(uid).get().timeout(const Duration(seconds: 8));
    return snap.exists ? UserProfile.fromFirestore(snap) : null;
  }

  /// CREATE kalau belum ada, lalu kembalikan profilnya (READ).
  Future<UserProfile> ensureProfile(User user, {String? name, Set<String>? interests}) async {
    final existing = await getProfile(user.uid);
    if (existing != null) return existing;

    final email = user.email ?? '';
    // Nama dari form Daftar sudah dicek validateName; nama dari akun Google dirapikan dulu
    // (emoji dibuang, maksimal 40 karakter, cadangan dari email atau "Pengguna").
    final given = name != null ? normalizeName(name) : sanitizeGoogleName(user.displayName, email: email);
    final profile = UserProfile(
      uid: user.uid,
      name: given.isEmpty ? sanitizeGoogleName(null, email: email) : given,
      email: email,
      handle: _defaultHandle(email, user.uid),
      bio: '',
      interests: interests,
    );
    await _doc(user.uid).set({
      'name': profile.name,
      'email': profile.email,
      'handle': profile.handle,
      'bio': profile.bio,
      if (interests != null) 'interests': interests.toList(),
      'createdAt': FieldValue.serverTimestamp(), // jam dari server, bukan jam HP
    });
    return profile;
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

  /// DELETE dokumen profil.
  Future<void> deleteProfile(String uid) => _doc(uid).delete();
  String _defaultHandle(String email, String uid) {
    final base = email.split('@').first.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    return '@${base.isEmpty ? 'user${uid.substring(0, 5)}' : base}';
  }
}

/// Dipanggil setelah Daftar / Login: buat profil kalau belum ada, lalu isi AppState.
Future<void> syncAccount(AppState app, User user, {String? name}) async {
  try {
    final service = UserService();
    final p = await service.ensureProfile(user, name: name, interests: app.interests);
    app.signInExternal(uid: user.uid, name: p.name, handle: p.handle, bio: p.bio, interests: p.interests);
    // Akun lama yang belum punya minat di server: kirim minat yang ada di HP ini.
    if (p.interests == null) {
      service.updateProfile(user.uid, interests: app.interests).catchError((Object e) => debugPrint('Gagal menyimpan minat: $e'));
    }
  } catch (_) {
    // Firestore gagal (offline/rules): tetap masuk memakai data akun Firebase.
    app.signInExternal(uid: user.uid, name: name ?? _googleName(user));
  }
  _syncData(app, user.uid);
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
    if (app.uid != uid) return;
    UserService().updateProfile(uid, interests: picked).catchError((Object e) => debugPrint('Gagal menyimpan minat: $e'));
  };
  final data = DataService(uid)..connect(app);
  final social = SocialService(uid)..connect(app);
  social.watchActivity(app);
  social.watchStories(app);
  final friends = FriendService(uid)..connect(app);
  PushService(uid).connect(app);
  PhotoUploader().connect(app);
  friends.publishProfile(app.me).catchError((Object e) => debugPrint('Gagal menyimpan profil publik: $e'));
  friends.watch(app);
  friends.startPresence(app);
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
  UserProfile? p;
  try {
    // Sinyal jelek: jangan tertahan di layar pembuka; profil lengkap menyusul dari sinkronisasi.
    p = await UserService().getProfile(user.uid).timeout(const Duration(seconds: 6));
  } catch (_) {}
  app.signInExternal(uid: user.uid, name: p?.name ?? _googleName(user), handle: p?.handle, bio: p?.bio, interests: p?.interests);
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
