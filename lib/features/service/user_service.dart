import 'package:cloud_firestore/cloud_firestore.dart' show DocumentReference, FieldValue, FirebaseFirestore;
import 'package:firebase_auth/firebase_auth.dart' show User;

import '../../data/app_state.dart';
import '../../data/user_profile.dart';
import 'data_service.dart';
import 'social_service.dart';
import 'trip_store.dart';

class UserService {
  final _db = FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _doc(String uid) => _db.collection('users').doc(uid);

  /// READ saja. Null kalau dokumennya belum ada.
  Future<UserProfile?> getProfile(String uid) async {
    final snap = await _doc(uid).get().timeout(const Duration(seconds: 8));
    return snap.exists ? UserProfile.fromFirestore(snap) : null;
  }

  /// CREATE kalau belum ada, lalu kembalikan profilnya (READ).
  Future<UserProfile> ensureProfile(User user, {String? name}) async {
    final existing = await getProfile(user.uid);
    if (existing != null) return existing;

    final email = user.email ?? '';
    final given = (name ?? user.displayName ?? '').trim();
    final profile = UserProfile(
      uid: user.uid,
      name: given.isEmpty ? email.split('@').first : given,
      email: email,
      handle: _defaultHandle(email, user.uid),
      bio: '',
    );
    await _doc(user.uid).set({
      'name': profile.name,
      'email': profile.email,
      'handle': profile.handle,
      'bio': profile.bio,
      'createdAt': FieldValue.serverTimestamp(), // jam dari server, bukan jam HP
    });
    return profile;
  }

  /// UPDATE: hanya field yang dikirim yang berubah (update() tidak menyentuh field lain).
  Future<void> updateProfile(String uid, {String? name, String? handle, String? bio}) async {
    final data = <String, dynamic>{};
    if (name != null) data['name'] = name.trim();
    if (handle != null) data['handle'] = handle;
    if (bio != null) data['bio'] = bio.trim();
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
    final p = await UserService().ensureProfile(user, name: name);
    app.signInExternal(uid: user.uid, name: p.name, handle: p.handle, bio: p.bio);
  } catch (_) {
    // Firestore gagal (offline/rules): tetap masuk memakai data akun Firebase.
    app.signInExternal(uid: user.uid, name: name ?? user.displayName);
  }
  _syncData(app, user.uid);
}

/// Sambungkan penyimpanan, lalu muat data akun di latar belakang.
void _syncData(AppState app, String uid) {
  final data = DataService(uid)..connect(app);
  final social = SocialService(uid)..connect(app);
  // Trip dimuat setelah itinerary, supaya trip bisa dihubungkan ke itinerary asalnya.
  // Angka sosial juga menunggu itinerary, supaya itinerary pengguna dan contoh bisa dibedakan.
  data.load(app).then((_) {
    TripStore.start(app, uid);
    social.load(app);
  });
}

/// Dipanggil saat aplikasi dibuka dengan sesi lama: hanya membaca, tidak menulis.
Future<void> loadAccount(AppState app, User user) async {
  UserProfile? p;
  try {
    p = await UserService().getProfile(user.uid);
  } catch (_) {}
  app.signInExternal(uid: user.uid, name: p?.name ?? user.displayName, handle: p?.handle, bio: p?.bio);
  _syncData(app, user.uid);
}
