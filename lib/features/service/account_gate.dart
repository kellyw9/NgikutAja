import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_auth/firebase_auth.dart' show User;

import '../../data/app_state.dart' show AccountGateKind;

/// Data akun Firebase Auth yang dipakai gerbang akun (supaya bisa dites tanpa Firebase Auth).
class AuthAccount {
  const AuthAccount({required this.uid, this.email = '', this.displayName, this.createdAt, this.hasPassword = false});

  factory AuthAccount.of(User u) => AuthAccount(
    uid: u.uid,
    email: u.email ?? '',
    displayName: u.displayName,
    createdAt: u.metadata.creationTime,
    hasPassword: u.providerData.any((p) => p.providerId == 'password'),
  );

  final String uid;
  final String email;
  final String? displayName;
  final DateTime? createdAt;

  /// Akun email + password (dibuat lewat halaman Daftar, jadi sudah menyetujui syarat).
  final bool hasPassword;
}

/// Akun Auth yang dibuat dalam [freshWindow] terakhir dan belum punya profil = akun baru yang belum
/// mendaftar (mis. masuk Google pertama kali). Lebih lama dari itu tanpa profil = setengah terhapus.
const freshWindow = Duration(minutes: 10);

/// Status akun [a] di Firestore. Null = siap dipakai (sudah terdaftar). Hanya MEMBACA, tidak menulis apa pun.
/// - profiles/{uid}.deleted atau users/{uid}.deleting: penghapusan akun sudah dimulai ([AccountGateKind.deleting]).
/// - users/{uid} punya nama (atau profil publik punya username): terdaftar (null).
/// - users/{uid} dan profil tidak ada, akun Auth baru: [AccountGateKind.unregistered]; akun email+password
///   dianggap terdaftar (formulir Daftar sudah diisi, profilnya dibuat ensureProfile).
/// - selain itu (users/{uid} tanpa nama karena tulisan lain, atau akun lama tanpa profil): [AccountGateKind.broken].
/// Gagal dibaca (offline) melempar error; pemanggil memutuskan.
Future<AccountGateKind?> accountGateOf(fs.FirebaseFirestore db, AuthAccount a, {DateTime? now}) async {
  final reads = await Future.wait([
    db.collection('users').doc(a.uid).get(),
    db.collection('profiles').doc(a.uid).get(),
  ]).timeout(const Duration(seconds: 8));
  final user = reads[0].data(), profile = reads[1].data();
  if (profile?['deleted'] == true || user?['deleting'] == true) return AccountGateKind.deleting;
  if (user?['name'] is String && (user!['name'] as String).isNotEmpty) return null;
  if (profile?['handle'] is String) return null;
  if (user == null && profile == null) {
    if (a.hasPassword) return null;
    final created = a.createdAt;
    final fresh = created == null || (now ?? DateTime.now()).difference(created) < freshWindow;
    return fresh ? AccountGateKind.unregistered : AccountGateKind.broken;
  }
  return AccountGateKind.broken;
}

/// Ke mana setelah masuk dengan Google.
enum GoogleNext {
  /// Dibatalkan pengguna atau gagal: tetap di halaman.
  stay,

  /// Akun sudah terdaftar: masuk ke beranda.
  home,

  /// Akun belum terdaftar, dari halaman Login: tampilkan "belum terdaftar" (Daftar sekarang / Batal).
  notRegistered,

  /// Akun belum terdaftar, dari halaman Daftar: langsung ke Lengkapi pendaftaran.
  signup,

  /// Akun sedang dihapus atau setengah terhapus: tawarkan lanjutkan hapus akun / pulihkan.
  gate,
}

/// Keputusan setelah masuk Google, dari status akun ([accountGateOf]). [fromRegister]: dari halaman Daftar.
GoogleNext googleNext(AccountGateKind? kind, {required bool fromRegister}) => switch (kind) {
  null => GoogleNext.home,
  AccountGateKind.unregistered => fromRegister ? GoogleNext.signup : GoogleNext.notRegistered,
  AccountGateKind.deleting || AccountGateKind.broken => GoogleNext.gate,
};
