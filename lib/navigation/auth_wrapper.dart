import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../widgets/ui.dart';
import '../features/service/account_gate.dart';
import '../features/service/user_service.dart';
import '../features/auth/account_gate_page.dart';
import '../features/shell/home_shell.dart';
import '../features/auth/choose_username_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/onboarding_page.dart';
import '../features/auth/splash_page.dart';

/// Splash pembuka cukup sekali per proses. AuthWrapper dibuat ulang setelah onboarding,
/// dan saat itu splash tidak diulang.
bool _introShown = false;

/// Untuk tes: tampilkan splash lagi seperti aplikasi baru dibuka.
@visibleForTesting
void resetIntroForTest() => _introShown = false;

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  // Satu stream untuk seluruh umur widget: build ulang (mis. saat jadi tamu) tidak berlangganan ulang.
  late final _auth = FirebaseAuth.instance.authStateChanges();
  bool _intro = !_introShown;

  void _introDone() {
    _introShown = true;
    if (mounted) setState(() => _intro = false);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // Halaman perkenalan (1 dan 2) tampil paling depan, sekali saja. Belum perlu cek login Firebase.
    if (!app.onboarded) {
      return _intro
          ? FadeSwitch(
              id: 'splash',
              child: SplashPage(onDone: _introDone),
            )
          : const FadeSwitch(id: 'onboarding', child: OnboardingPage());
    }
    return StreamBuilder<User?>(
      stream: _auth,
      builder: (context, snapshot) {
        final waiting = snapshot.connectionState == ConnectionState.waiting;
        if (_intro || (waiting && !_introShown)) {
          return FadeSwitch(
            id: 'splash',
            child: SplashPage(onDone: _introDone, waiting: waiting),
          );
        }
        // Splash sudah lewat dan Firebase belum menjawab (biasanya sekejap): layar kosong, tanpa spinner yang berkedip.
        if (waiting) return const FadeSwitch(id: 'wait', child: Scaffold());
        final user = snapshot.data;
        if (user != null) {
          return FadeSwitch(id: 'user:${user.uid}', child: _SignedIn(user: user));
        }
        return app.guest ? const FadeSwitch(id: 'guest', child: _Guest()) : const FadeSwitch(id: 'login', child: LoginPage());
      },
    );
  }
}

/// Tamu langsung ke Explore. Fitur akun membuka sheet "Masuk dulu" (requireLogin).
class _Guest extends StatefulWidget {
  const _Guest();

  @override
  State<_Guest> createState() => _GuestState();
}

class _GuestState extends State<_Guest> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) startGuest(AppScope.read(context));
    });
  }

  @override
  Widget build(BuildContext context) => const HomeShell();
}

class _SignedIn extends StatefulWidget {
  const _SignedIn({required this.user});
  final User user;

  @override
  State<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<_SignedIn> {
  @override
  void initState() {
    super.initState();
    // Sekali per sesi: baca profil dari Firestore lalu isi AppState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) loadAccount(AppScope.read(context), widget.user);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // Beranda baru tampil setelah data akun ini terpasang. Sebelum itu AppState masih berisi
    // data contoh (akun demo), yang tidak boleh sempat terlihat.
    // Belum terdaftar, sedang dihapus, atau setengah terhapus: pilih dulu (daftar, lanjutkan hapus, pulihkan, keluar).
    final gate = app.gate;
    if (gate != null && gate.uid == widget.user.uid) {
      return FadeSwitch(id: 'gate', child: AccountGatePage(kind: gate.kind, account: AuthAccount.of(widget.user)));
    }
    final ready = app.loggedIn && app.uid == widget.user.uid;
    // Username akun ini harus diganti (sudah diklaim akun lain, tidak sah, atau cadangan): wajib dipilih dulu.
    if (ready && app.needsHandle) return const FadeSwitch(id: 'handle', child: ChooseUsernamePage());
    return ready
        ? const FadeSwitch(id: 'home', child: HomeShell())
        : FadeSwitch(id: 'loading', child: SplashPage(onDone: () {}, waiting: true, still: true));
  }
}
