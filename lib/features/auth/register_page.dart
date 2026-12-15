import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import '../../core/profile_rules.dart';
import '../service/account_gate.dart';
import '../service/auth_service.dart';
import '../shell/home_shell.dart';
import 'account_gate_page.dart';
import '../service/user_service.dart';
import '../../widgets/ui.dart';
import 'login_page.dart';
import 'interest_page.dart';
import 'password_rules.dart';
import 'terms_page.dart';

/// 1.4 Register.
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, this.popOnSuccess = false});
  final bool popOnSuccess;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final name = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();
  final confirm = TextEditingController();
  bool ob1 = true, ob2 = true, loading = false, tried = false, agreed = false;
  late final TapGestureRecognizer _termsTap = TapGestureRecognizer()..onTap = () => push(context, const TermsPage());

  static const _linkBlue = Color(0xFF1558B0);

  (double, String, Color) get strength => passwordStrength(pass.text);

  /// Semua email yang formatnya benar diterima (Gmail, email kampus, dan lainnya).
  String? get emailFormatErr => validateEmail(email.text.trim());

  String? get emailErr {
    final e = emailFormatErr;
    // Format baru ditegur setelah pengguna pindah ke kolom password, bukan saat masih mengetik.
    if (e != null) return email.text.isNotEmpty && (tried || pass.text.isNotEmpty) ? e : null;
    if (AppScope.read(context).emailRegistered(email.text.trim())) return 'Email ini sudah terdaftar. Masuk saja.';
    return null;
  }

  /// Error nama (aturan di core/profile_rules.dart): emoji atau nama tanpa huruf langsung ditegur,
  /// nama kosong setelah tombol "Buat akun" ditekan.
  String? get nameErr => tried || name.text.isNotEmpty ? validateName(name.text) : null;

  /// Error password baru tampil setelah tombol "Buat akun" ditekan (aturan di password_rules.dart).
  String? get passErr => tried ? validateNewPassword(pass.text) : null;

  /// "Password belum sama" langsung saat mengetik; "Ketik ulang password" setelah tombol ditekan.
  String? get confirmErr {
    if (confirm.text.isEmpty && !tried) return null;
    return validateConfirmPassword(pass.text, confirm.text);
  }

  bool get valid =>
      validateName(name.text) == null &&
      emailFormatErr == null &&
      emailErr == null &&
      validateNewPassword(pass.text) == null &&
      validateConfirmPassword(pass.text, confirm.text) == null &&
      agreed;

    Future<void> _submit() async {
    setState(() => tried = true);
    if (!valid) return;
    setState(() => loading = true);
    try {
      final user = await AuthService().registerWithEmail(normalizeName(name.text), email.text.trim(), pass.text);
      if (user != null && mounted) {
        // Profilnya dibuat di sini; AuthWrapper tidak perlu memeriksa gerbang akun ini.
        registering.add(user.uid);
        try {
          await syncAccount(AppScope.read(context), user, name: normalizeName(name.text));
        } finally {
          registering.remove(user.uid);
        }
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      showNgSnack(context, authErrorMessage(e.code), kind: SnackKind.error);
      return;
    }
    if (!mounted) return;
    if (widget.popOnSuccess) {
      Navigator.pop(context);
      showNgSnack(context, 'Akun dibuat. Selamat datang, ${normalizeName(name.text)}.', kind: SnackKind.success);
    } else {
      resetTo(context, const InterestPage());
    }
  }
  
  bool googleLoading = false;

  /// Daftar dengan Google. Akun belum terdaftar: Lengkapi pendaftaran (username + Syarat & Ketentuan).
  /// Sudah terdaftar: langsung masuk, dengan pesan. Sedang dihapus / setengah terhapus: AccountGatePage.
  Future<void> _google() async {
    if (googleLoading) return;
    setState(() => googleLoading = true);
    final app = AppScope.read(context);
    final o = await googleEntry(app, fromRegister: true);
    if (!mounted) return;
    setState(() => googleLoading = false);
    final a = o.account;
    switch (o.next) {
      case GoogleNext.stay:
        final m = o.message;
        if (m != null) showNgSnack(context, m, kind: m == 'Login dibatalkan' ? SnackKind.neutral : SnackKind.error);
      case GoogleNext.home:
        // Pesan dulu (ScaffoldMessenger aplikasi), baru pindah halaman: context halaman ini hilang setelahnya.
        showNgSnack(context, 'Akun Google ini sudah terdaftar. Kamu langsung masuk.', kind: SnackKind.success);
        if (widget.popOnSuccess) {
          Navigator.pop(context);
        } else {
          resetTo(context, const HomeShell());
        }
      case GoogleNext.signup when a != null:
        resetTo(context, GoogleSignupPage(account: a));
      case GoogleNext.signup || GoogleNext.notRegistered || GoogleNext.gate:
        resetTo(context, AccountGatePage(kind: app.gate?.kind ?? AccountGateKind.unregistered, account: a));
    }
  }

  @override
  void dispose() {
    for (final c in [name, email, pass, confirm]) {
      c.dispose();
    }
    _termsTap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (sv, st, sc) = strength;
    void refresh(_) => setState(() {});
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight - 24),
              child: IntrinsicHeight(
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Buat akun baru', style: AppText.h1),
                      const SizedBox(height: 8),
                      Text('Satu akun untuk membuat, mengadopsi, dan menjalankan trip.', style: AppText.body.muted),
                      const SizedBox(height: 20),
                      NgField(
                        label: 'Nama',
                        icon: 'person',
                        controller: name,
                        hint: 'Nama lengkap',
                        onChanged: refresh,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.name],
                        error: nameErr,
                      ),
                      const SizedBox(height: 14),
                      NgField(
                        label: 'Email',
                        icon: 'mail',
                        controller: email,
                        hint: 'nama@email.com',
                        onChanged: refresh,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        error: emailErr,
                      ),
                      const SizedBox(height: 14),
                      NgField(
                        label: 'Password',
                        icon: 'lock',
                        controller: pass,
                        obscure: ob1,
                        onChanged: refresh,
                        hint: 'Minimal $kMinPassword karakter',
                        error: passErr,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.newPassword],
                        trailing: ObscureToggle(obscured: ob1, onTap: () => setState(() => ob1 = !ob1)),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Progress(sv, width: 120, fill: sc),
                          const SizedBox(width: 8),
                          Expanded(child: Text(st, style: AppText.small.muted)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      NgField(
                        label: 'Konfirmasi password',
                        icon: 'lock',
                        controller: confirm,
                        obscure: ob2,
                        onChanged: refresh,
                        hint: 'Ketik ulang password',
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submit(),
                        trailing: ObscureToggle(obscured: ob2, onTap: () => setState(() => ob2 = !ob2)),
                        error: confirmErr,
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        container: true,
                        checked: agreed,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              onTap: () => setState(() => agreed = !agreed),
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: agreed ? AppColors.ink : AppColors.white,
                                    border: Border.all(color: agreed ? AppColors.ink : AppColors.control, width: 1.5),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: agreed ? const AppIcon('check', size: 16, color: AppColors.white) : null,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text.rich(
                                  TextSpan(
                                    style: AppText.body,
                                    children: [
                                      const TextSpan(text: 'Saya telah menyetujui '),
                                      TextSpan(
                                        text: 'Syarat & Ketentuan',
                                        recognizer: _termsTap,
                                        style: AppText.bodyStrong.copyWith(color: _linkBlue, decoration: TextDecoration.underline, decorationColor: _linkBlue),
                                      ),
                                      const TextSpan(text: ' dari aplikasi NgikutAja'),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (tried && !agreed) Text('Setujui Syarat & Ketentuan untuk melanjutkan', style: AppText.small.c(AppColors.negative)),
                      const Spacer(),
                      const SizedBox(height: 20),
                      // Selalu bisa ditekan: menekan saat isian belum lengkap menampilkan error di setiap kolom.
                      NgButton('Buat akun', expand: true, loading: loading, onPressed: loading ? null : _submit),
                      const SizedBox(height: 12),
                      GoogleButton(label: googleLoading ? 'Sedang mendaftar...' : 'Daftar dengan Google', onTap: _google),
                      const SizedBox(height: 12),
                      Center(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('Sudah punya akun? ', style: AppText.body.muted),
                            TextLink(
                              'Masuk',
                              color: AppColors.ink,
                              onTap: () =>
                                  Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => LoginPage(popOnSuccess: widget.popOnSuccess))),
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
    );
  }
}