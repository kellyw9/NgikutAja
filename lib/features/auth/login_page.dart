import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import '../service/user_service.dart';
import '../../widgets/ui.dart';
import '../service/account_gate.dart';
import '../service/auth_service.dart';
import 'account_gate_page.dart';
import '../shell/home_shell.dart';
import 'register_page.dart';
import 'reset_password_page.dart';

final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

String? validateEmail(String v) {
  if (v.trim().isEmpty) return 'Isi email dulu';
  if (!_emailRe.hasMatch(v.trim())) return 'Format email belum benar';
  return null;
}

/// 1.3 Login. [popOnSuccess]: dibuka dari sheet "Masuk dulu", kembali ke halaman sebelumnya setelah masuk.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.popOnSuccess = false});
  final bool popOnSuccess;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final pass = TextEditingController();
  bool obscure = true;
  bool loading = false;
  bool wrong = false;

  /// Firebase memastikan email ini tidak terdaftar (hanya kalau perlindungan enumerasi email mati).
  bool notRegistered = false;
  String? emailErr;
  String? passErr;

  // Login Google lewat Firebase (AuthService). Dibuat saat pertama dipakai, supaya halaman
  // tetap bisa dirender tanpa Firebase (misalnya di tes tampilan).
  late final _authService = AuthService();
  bool googleLoading = false;

  /// Masuk Google. Akun yang belum terdaftar TIDAK dibuatkan profil: "Akun Google ini belum terdaftar"
  /// (Daftar sekarang / Batal). Akun yang sedang dihapus atau setengah terhapus: AccountGatePage.
  Future<void> _handleGoogleLogin() async {
    if (googleLoading) return;
    setState(() => googleLoading = true);
    final app = AppScope.read(context);
    final o = await googleEntry(app, fromRegister: false);
    if (!mounted) return;
    setState(() => googleLoading = false);

    if (o.next == GoogleNext.stay) {
      final m = o.message;
      if (m != null) showNgSnack(context, m, kind: m == 'Login dibatalkan' ? SnackKind.neutral : SnackKind.error);
      return;
    }
    if (o.next != GoogleNext.home) {
      resetTo(context, AccountGatePage(kind: app.gate?.kind ?? AccountGateKind.unregistered, account: o.account));
      return;
    }
    FocusScope.of(context).unfocus();
    if (widget.popOnSuccess) {
      Navigator.pop(context);
      showNgSnack(context, 'Kamu sudah masuk sebagai ${app.me.name}.', kind: SnackKind.success);
    } else {
      resetTo(context, const HomeShell());
    }
  }

   Future<void> _submit() async {
    setState(() {
      emailErr = validateEmail(email.text);
      passErr = pass.text.isEmpty ? 'Isi password dulu' : null;
      wrong = false;
      notRegistered = false;
    });
    if (emailErr != null || passErr != null) return;
    setState(() => loading = true);

    var ok = false, bad = false, unknown = false;
    AccountGateKind? gate;
    try {
      final user = await _authService.loginWithEmail(email.text, pass.text);
      if (user != null && mounted) {
        // Akun yang sedang dihapus atau setengah terhapus: AccountGatePage, bukan beranda.
        gate = await syncAccount(AppScope.read(context), user);
        ok = true;
      }
    } on FirebaseAuthException catch (e) {
      // Dengan perlindungan enumerasi email (bawaan Firebase), email yang tidak terdaftar atau akun
      // yang sudah dihapus juga dijawab invalid-credential, sama seperti password salah.
      if (e.code == 'user-not-found' || e.code == 'user-disabled') {
        unknown = true;
      } else if (e.code == 'invalid-credential' || e.code == 'wrong-password') {
        bad = true;
      } else if (mounted) {
        showNgSnack(context, authErrorMessage(e.code), kind: SnackKind.error);
      }
    }
    if (!mounted) return;
    setState(() {
      loading = false;
      wrong = bad;
      notRegistered = unknown;
      passErr = null;
      emailErr = unknown ? 'Email ini belum terdaftar' : null;
    });
    if (ok && gate != null) {
      resetTo(context, AccountGatePage(kind: gate));
      return;
    }
    if (ok) {
      FocusScope.of(context).unfocus();
      if (widget.popOnSuccess) {
        Navigator.pop(context);
        showNgSnack(context, 'Kamu sudah masuk sebagai ${AppScope.read(context).me.name}.', kind: SnackKind.success);
      } else {
        resetTo(context, const HomeShell());
      }
    }
  }

  @override
  void dispose() {
    email.dispose();
    pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion(
      value: kDarkIcons,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: widget.popOnSuccess ? const NgAppBar(back: 'close') : null,
        body: SafeArea(
          top: !widget.popOnSuccess,
          child: LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(kMargin, 24, kMargin, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight - 48),
                child: IntrinsicHeight(
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Align(alignment: Alignment.centerLeft, child: Wordmark(large: false)),
                        const SizedBox(height: 24),
                        Text('Masuk ke akunmu', style: AppText.h1),
                        const SizedBox(height: 8),
                        Text('Lanjutkan trip yang sudah kamu adopsi.', style: AppText.body.muted),
                        if (wrong) ...[
                          const SizedBox(height: 24),
                          const NgBanner(
                            kind: BannerKind.error,
                            title: 'Email atau password salah, atau akun belum terdaftar',
                            text: 'Periksa lagi email dan password. Akun yang sudah dihapus perlu didaftarkan ulang lewat Daftar di bawah. Lupa password? Atur ulang lewat Lupa password.',
                          ),
                        ],
                        if (notRegistered) ...[
                          const SizedBox(height: 24),
                          const NgBanner(
                            kind: BannerKind.error,
                            title: 'Akun belum terdaftar',
                            text: 'Email ini belum punya akun NgikutAja, atau akunnya sudah dihapus. Buat akun baru lewat Daftar di bawah.',
                          ),
                        ],
                        const SizedBox(height: 24),
                        NgField(
                          label: 'Email',
                          icon: 'mail',
                          controller: email,
                          hint: 'nama@email.com',
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          error: emailErr,
                        ),
                        const SizedBox(height: 16),
                        NgField(
                          label: 'Password',
                          icon: 'lock',
                          controller: pass,
                          obscure: obscure,
                          hint: 'Minimal 8 karakter',
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.password],
                          onSubmitted: (_) => _submit(),
                          trailing: ObscureToggle(obscured: obscure, onTap: () => setState(() => obscure = !obscure)),
                          error: passErr,
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextLink(
                            'Lupa password?',
                            color: AppColors.ink,
                            onTap: () => push(context, ResetPasswordPage(email: email.text)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        NgButton('Masuk', expand: true, loading: loading, onPressed: _submit),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(child: Container(height: 1, color: AppColors.line)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Text('atau', style: AppText.small.muted),
                            ),
                            Expanded(child: Container(height: 1, color: AppColors.line)),
                          ],
                        ),
                        const SizedBox(height: 24),
                        GoogleButton(
                          label: googleLoading ? 'Sedang masuk...' : 'Masuk dengan Google',
                          onTap: _handleGoogleLogin,
                        ),
                        if (!widget.popOnSuccess) ...[
                          const SizedBox(height: 12),
                          NgButton(
                            'Lihat-lihat dulu tanpa akun',
                            kind: BtnKind.text,
                            expand: true,
                            onPressed: () {
                              final app = AppScope.read(context)..browseAsGuest();
                              startGuest(app);
                              resetTo(context, const HomeShell());
                            },
                          ),
                        ],
                        const Spacer(),
                        const SizedBox(height: 24),
                        Center(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('Belum punya akun? ', style: AppText.body.muted),
                              TextLink(
                                'Daftar',
                                color: AppColors.ink,
                                onTap: () => widget.popOnSuccess
                                    ? Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const RegisterPage(popOnSuccess: true)))
                                    : push(context, const RegisterPage()),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GoogleButton extends StatelessWidget {
  const GoogleButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        side: const BorderSide(color: AppColors.control),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        focusColor: AppColors.teal.withValues(alpha: .2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox.square(dimension: 20, child: CustomPaint(painter: _GooglePainter())),
            const SizedBox(width: 10),
            Text(label, style: AppText.button),
          ],
        ),
      ),
    ),
  );
}

class _GooglePainter extends CustomPainter {
  const _GooglePainter();

  static const _parts = [
    (
      Color(0xFFEA4335),
      'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z',
    ),
    (Color(0xFF4285F4), 'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z'),
    (
      Color(0xFFFBBC05),
      'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
    ),
    (
      Color(0xFF34A853),
      'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z',
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    for (final (color, d) in _parts) {
      final b = _P();
      writeSvgPathDataToPath(d, b);
      canvas.drawPath(b.path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _P extends PathProxy {
  final path = Path();
  @override
  void close() => path.close();
  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) => path.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
}