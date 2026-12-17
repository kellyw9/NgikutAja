import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:google_sign_in/google_sign_in.dart';
import 'firebase_messaging_service.dart';
import 'account_deletion.dart';

/// Hasil login Google. Berhasil: [user] terisi. Ditutup pengguna: [canceled]. Gagal: [code] berisi
/// kode singkat penyebabnya (mis. providerConfigurationError, invalid-credential) untuk snack dan laporan.
class GoogleLoginResult {
  const GoogleLoginResult.success(User this.user) : canceled = false, code = null;
  const GoogleLoginResult.canceled() : user = null, canceled = true, code = null;
  const GoogleLoginResult.failed(String this.code) : user = null, canceled = false;

  final User? user;
  final bool canceled;
  final String? code;
}

class AuthService {
  // Instance Firebase Authentication untuk proses login/logout
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  final FirebaseMessagingService _messagingService =
    FirebaseMessagingService();
  
  Future<void> _registerFCMToken() async {
  try {
    await _messagingService.saveFCMToken();
  } catch (e) {
    debugPrint('Gagal menyimpan FCM Token: $e');
  }
}
  // Instance Google Sign-In untuk autentikasi akun Google

  /// GoogleSignIn.initialize() hanya boleh sekali per aplikasi: Future-nya disimpan dan dipakai ulang
  /// oleh setiap tombol. Kalau gagal, dikosongkan lagi supaya percobaan berikutnya bisa mengulang.
  static Future<void>? _googleReady;

  Future<void> _initGoogle() => _googleReady ??= _googleSignIn.initialize().catchError((Object e) {
    _googleReady = null;
    throw e;
  });

  /// Login dengan akun Google. Tidak melempar error: hasilnya membedakan berhasil, dibatalkan, dan gagal.
  Future<GoogleLoginResult> loginWithGoogle() async {
    try {
      await _initGoogle();

      // Membuka proses login/pemilihan akun Google
      final googleAccount = await _googleSignIn.authenticate();

      // Token Google untuk membuat credential Firebase
      final idToken = googleAccount.authentication.idToken;
      if (idToken == null) {
        debugPrint('Login Google: idToken kosong');
        return const GoogleLoginResult.failed('no-id-token');
      }

      final userCredential = await _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
      final user = userCredential.user;

      if (user == null) {
        return const GoogleLoginResult.failed('no-user');
      }
      await _registerFCMToken();
      return GoogleLoginResult.success(user);

    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return const GoogleLoginResult.canceled();
      debugPrint('Login Google gagal: ${e.code.name} ${e.description ?? ''}');
      return GoogleLoginResult.failed(e.code.name);
    } on FirebaseAuthException catch (e) {
      debugPrint('Login Google ke Firebase gagal: ${e.code} ${e.message ?? ''}');
      return GoogleLoginResult.failed(e.code);
    } catch (e) {
      debugPrint('Login Google gagal: $e');
      return GoogleLoginResult.failed(e.runtimeType.toString());
    }
  }

  Future<User?> registerWithEmail(String name, String email, String password) async {
    final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
    await cred.user?.updateDisplayName(name.trim());

    if (cred.user != null) {
      await _registerFCMToken();
    }

    return cred.user;
    }

  Future<User?> loginWithEmail(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    if (cred.user != null) {
      await _registerFCMToken();
    }

    return cred.user;
  }

  Future<void> sendPasswordReset(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }
  
  /// Batal mendaftar: akun Auth yang barusan terbuat otomatis (masuk Google pertama kali) dihapus, lalu keluar.
  /// Gagal dihapus tetap keluar (akun tanpa profil itu dikenali lagi sebagai belum terdaftar).
  Future<void> discardNewAccount() async {
    try {
      await _auth.currentUser?.delete();
    } catch (e) {
      debugPrint('Akun baru tidak terhapus: $e');
    }
    await logout();
  }

  // Fungsi untuk logout dari Google dan Firebase
  Future<void> logout() async {
    await _googleSignOut(disconnect: true);
    await _auth.signOut();
  }

  /// Keluar dari akun Google (memakai initialize yang sama). Gagal di sini hanya dicatat di log,
  /// supaya keluar dari Firebase tetap berjalan (mis. akun email yang tidak pernah login Google).
  Future<void> _googleSignOut({bool disconnect = false}) async {
    try {
      await _initGoogle();
      await (disconnect ? _googleSignIn.disconnect() : _googleSignIn.signOut());
    } catch (e) {
      debugPrint('Keluar dari Google gagal: $e');
    }
  }
}

/// [DeletionAuth] untuk akun Firebase yang sedang masuk: login ulang di tempat (password atau Google).
class FirebaseDeletionAuth implements DeletionAuth {
  FirebaseDeletionAuth({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;
  final FirebaseAuth _auth;

  User get _user {
    final u = _auth.currentUser;
    if (u == null) throw const DeletionFailure('Kamu belum masuk.');
    return u;
  }

  @override
  String? get uid => _auth.currentUser?.uid;

  @override
  String get email => _auth.currentUser?.email ?? '';

  @override
  ReauthMethod? get method {
    final ids = _auth.currentUser?.providerData.map((p) => p.providerId).toSet() ?? const {};
    if (ids.contains('password')) return ReauthMethod.password;
    if (ids.contains('google.com')) return ReauthMethod.google;
    return null;
  }

  @override
  Future<void> reauthenticate({String? password}) async {
    final user = _user;
    try {
      switch (method) {
        case ReauthMethod.password:
          if (password == null || password.isEmpty) throw const DeletionFailure('Isi password dulu.');
          await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email ?? '', password: password));
        case ReauthMethod.google:
          final service = AuthService();
          await service._initGoogle();
          final account = await service._googleSignIn.authenticate();
          final idToken = account.authentication.idToken;
          if (idToken == null) throw const DeletionFailure('Login Google gagal. Coba lagi.');
          await user.reauthenticateWithCredential(GoogleAuthProvider.credential(idToken: idToken));
        case null:
          return;
      }
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw const DeletionFailure('Login ulang dibatalkan. Akun tidak dihapus.', canceled: true);
      throw DeletionFailure('Login Google gagal (${e.code.name}). Akun tidak dihapus.');
    } on FirebaseAuthException catch (e) {
      throw DeletionFailure(reauthErrorMessage(e.code));
    }
  }

  @override
  Future<void> deleteUser() async {
    try {
      await _user.delete();
    } on FirebaseAuthException catch (e) {
      throw DeletionFailure(
        e.code == 'requires-recent-login'
            ? 'Data akun sudah dihapus, tapi akunnya belum. Masuk lagi lalu pilih "Lanjutkan hapus akun".'
            : authErrorMessage(e.code),
      );
    }
  }

  @override
  Future<void> signOut() => AuthService().logout();
}

/// Pesan untuk login ulang sebelum menghapus akun.
String reauthErrorMessage(String code) => switch (code) {
  'wrong-password' || 'invalid-credential' || 'invalid-login-credentials' => 'Password salah. Akun tidak dihapus.',
  'user-mismatch' => 'Pilih akun Google yang sama dengan akun ini.',
  'network-request-failed' => 'Tidak ada koneksi internet. Akun tidak dihapus.',
  'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi nanti.',
  _ => 'Login ulang gagal ($code). Akun tidak dihapus.',
};

String authErrorMessage(String code) => switch (code) {
  'email-already-in-use' => 'Email ini sudah terdaftar. Masuk saja.',
  'weak-password' => 'Password terlalu lemah. Pakai minimal 8 karakter.',
  'password-does-not-meet-requirements' => 'Password belum memenuhi syarat. Pakai minimal 8 karakter.',
  'invalid-email' => 'Format email belum benar.',
  'network-request-failed' => 'Tidak ada koneksi internet.',
  'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi nanti.',
  'requires-recent-login' => 'Demi keamanan, masuk ulang dulu lalu coba lagi.',
  _ => 'Terjadi kesalahan ($code).',
};