import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../widgets/ui.dart';
import '../features/service/user_service.dart';
import '../features/shell/home_shell.dart';
import '../features/auth/login_page.dart';
import '../features/auth/onboarding_page.dart';

class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    // Halaman perkenalan (1 dan 2) tampil paling depan, sekali saja.
    if (!AppScope.read(context).onboarded) return const OnboardingPage();
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final user = snapshot.data;
        if (user != null) return _SignedIn(user: user);
        return const LoginPage();
      },
    );
  }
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
  Widget build(BuildContext context) => const HomeShell();
}