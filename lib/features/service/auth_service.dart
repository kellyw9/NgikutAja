import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:google_sign_in/google_sign_in.dart';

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

  // Instance Google Sign-In untuk autentikasi akun Google
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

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
      return user == null ? const GoogleLoginResult.failed('no-user') : GoogleLoginResult.success(user);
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
    return cred.user;
  }

  Future<User?> loginWithEmail(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
    return cred.user;
  }

  Future<void> sendPasswordReset(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }
  
  Future<void> deleteAccount() async {
    await _auth.currentUser?.delete();
    await _googleSignOut();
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

String authErrorMessage(String code) => switch (code) {
  'email-already-in-use' => 'Email ini sudah terdaftar. Masuk saja.',
  'weak-password' => 'Password terlalu lemah. Pakai minimal 8 karakter.',
  'password-does-not-meet-requirements' => 'Password belum memenuhi syarat. Pakai minimal 8 karakter.',
  'invalid-email' => 'Format email belum benar.',
  'network-request-failed' => 'Tidak ada koneksi internet.',
  'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi nanti.',
  'requires-recent-login' => 'Demi keamanan, keluar lalu masuk lagi sebelum menghapus akun.',
  _ => 'Terjadi kesalahan ($code).',
};