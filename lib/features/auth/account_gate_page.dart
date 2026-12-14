import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:flutter/material.dart';

import '../../core/profile_rules.dart';
import '../../data/user_profile.dart';
import '../../widgets/ui.dart';
import '../profile/delete_account.dart';
import '../service/account_gate.dart';
import '../service/auth_service.dart';
import '../service/data_service.dart' show serverReason;
import '../service/user_service.dart';
import '../shell/home_shell.dart';
import 'interest_page.dart';
import 'login_page.dart';
import 'terms_page.dart';

/// Aksi akun Firebase di gerbang akun (diganti di tes).
class GateActions {
  const GateActions({this.discardNewAccount, this.signOut, this.register, this.enter});

  /// Batal mendaftar: hapus akun Auth yang barusan terbuat otomatis, lalu keluar.
  final Future<void> Function()? discardNewAccount;

  /// Keluar dari akun (Firebase dan Google).
  final Future<void> Function()? signOut;

  /// Buat profil (users, profiles, handles) dengan username pilihan.
  final Future<UserProfile> Function(AuthAccount a, {required String name, required String username, Set<String>? interests})? register;

  /// Setelah profil dibuat: isi AppState dan sambungkan data.
  final void Function(AppState app, String uid, UserProfile p)? enter;

  /// Pengganti untuk tes (halaman Login/Daftar membuat AccountGatePage sendiri).
  @visibleForTesting
  static GateActions? override;

  Future<void> doDiscard() => (override?.discardNewAccount ?? discardNewAccount ?? () => AuthService().discardNewAccount())();
  Future<void> doSignOut() => (override?.signOut ?? signOut ?? () => AuthService().logout())();

  Future<UserProfile> doRegister(AuthAccount a, {required String name, required String username, Set<String>? interests}) =>
      (override?.register ?? register)?.call(a, name: name, username: username, interests: interests) ??
      UserService().register(a.uid, name: name, email: a.email, username: username, interests: interests);

  void doEnter(AppState app, String uid, UserProfile p) => (override?.enter ?? enter ?? enterRegistered)(app, uid, p);
}

AuthAccount? _currentAccount() {
  try {
    final u = FirebaseAuth.instance.currentUser;
    return u == null ? null : AuthAccount.of(u);
  } catch (_) {
    return null;
  }
}

/// Akun Firebase yang belum boleh masuk ke beranda (lihat [AppState.gate]):
/// - belum terdaftar (masuk Google pertama kali): "Daftar sekarang" atau "Batal" (akun Auth barusan dihapus).
/// - sedang dihapus: "Lanjutkan hapus akun" atau "Keluar".
/// - setengah terhapus: "Pulihkan akun", "Hapus akun", atau "Keluar".
/// Tidak ada profil atau username yang dibuat sebelum pengguna memilih daftar/pulihkan.
class AccountGatePage extends StatefulWidget {
  const AccountGatePage({super.key, required this.kind, this.account, this.actions = const GateActions()});
  final AccountGateKind kind;
  final AuthAccount? account;
  final GateActions actions;

  @override
  State<AccountGatePage> createState() => _AccountGatePageState();
}

class _AccountGatePageState extends State<AccountGatePage> {
  bool busy = false;

  AuthAccount? get account => widget.account ?? _currentAccount();

  Future<void> _out({required bool discard}) async {
    if (busy) return;
    setState(() => busy = true);
    await (discard ? widget.actions.doDiscard() : widget.actions.doSignOut()).catchError((Object e) => debugPrint('Keluar gagal: $e'));
    if (!mounted) return;
    final app = AppScope.read(context);
    app.clearGate();
    app.logout();
    resetTo(context, const LoginPage());
  }

  void _signup({required bool restore}) {
    final a = account;
    if (a == null) return;
    push(context, GoogleSignupPage(account: a, restore: restore, actions: widget.actions));
  }

  @override
  Widget build(BuildContext context) {
    final (title, body) = switch (widget.kind) {
      AccountGateKind.unregistered => (
        'Akun Google ini belum terdaftar di NgikutAja.',
        '${account?.email ?? ''} belum punya akun NgikutAja. Daftar sekarang memakai akun Google ini, atau batalkan.',
      ),
      AccountGateKind.deleting => (
        'Penghapusan akun belum selesai',
        'Akun ini sedang dihapus, tapi prosesnya terputus. Lanjutkan untuk menyelesaikan penghapusan akun.',
      ),
      AccountGateKind.broken => (
        'Data akun ini tidak lengkap',
        'Profil dan username akun ini sudah terhapus sebagian. Pulihkan akun dengan username baru, atau selesaikan penghapusan akun.',
      ),
    };
    final actions = switch (widget.kind) {
      AccountGateKind.unregistered => [
        NgButton('Daftar sekarang', expand: true, onPressed: busy ? null : () => _signup(restore: false)),
        NgButton('Batal', kind: BtnKind.text, expand: true, loading: busy, onPressed: busy ? null : () => _out(discard: true)),
      ],
      AccountGateKind.deleting => [
        NgButton('Lanjutkan hapus akun', kind: BtnKind.danger, expand: true, onPressed: busy ? null : () => deleteAccountFlow(context, resumed: true)),
        NgButton('Keluar', kind: BtnKind.text, expand: true, loading: busy, onPressed: busy ? null : () => _out(discard: false)),
      ],
      AccountGateKind.broken => [
        NgButton('Pulihkan akun', expand: true, onPressed: busy ? null : () => _signup(restore: true)),
        NgButton('Hapus akun', kind: BtnKind.dangerText, expand: true, onPressed: busy ? null : () => deleteAccountFlow(context, resumed: true)),
        NgButton('Keluar', kind: BtnKind.text, expand: true, loading: busy, onPressed: busy ? null : () => _out(discard: false)),
      ],
    };
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 24, kMargin, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                Text(title, style: AppText.h1),
                const SizedBox(height: 8),
                Text(body, style: AppText.body.muted),
                const Spacer(),
                Gap(8, children: actions),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lengkapi pendaftaran dengan akun Google (atau pulihkan akun setengah terhapus): nama, username, dan
/// persetujuan Syarat & Ketentuan. Profil baru dibuat saat tombol Daftar ditekan.
class GoogleSignupPage extends StatefulWidget {
  const GoogleSignupPage({super.key, required this.account, this.restore = false, this.actions = const GateActions()});
  final AuthAccount account;
  final bool restore;
  final GateActions actions;

  @override
  State<GoogleSignupPage> createState() => _GoogleSignupPageState();
}

class _GoogleSignupPageState extends State<GoogleSignupPage> {
  late final name = TextEditingController(text: sanitizeGoogleName(widget.account.displayName, email: widget.account.email));
  late final user = TextEditingController(text: usernameCandidates(widget.account.email, widget.account.uid).first);
  late final checker = UsernameChecker(() {
    if (mounted) setState(() {});
  }, fallback: false);
  bool agreed = false, tried = false, saving = false;
  String? saveErr;

  String get key => usernameKey(user.text);

  @override
  void initState() {
    super.initState();
    checker.schedule(widget.account.uid, key);
  }

  @override
  void dispose() {
    checker.dispose();
    name.dispose();
    user.dispose();
    super.dispose();
  }

  String? get nameErr => tried || name.text.isNotEmpty ? validateName(name.text) : null;

  String? get userErr {
    final e = validateUsername(key);
    if (e != null) return tried || user.text.isNotEmpty ? e : null;
    if (checker.statusOf(key) == UsernameStatus.taken) return 'Username sudah dipakai';
    return saveErr;
  }

  Future<void> _submit() async {
    setState(() {
      tried = true;
      saveErr = null;
    });
    if (validateName(name.text) != null || validateUsername(key) != null || !agreed || checker.statusOf(key) == UsernameStatus.taken) return;
    final app = AppScope.read(context);
    setState(() => saving = true);
    try {
      final p = await widget.actions.doRegister(widget.account, name: name.text, username: key, interests: app.interests);
      if (!mounted) return;
      widget.actions.doEnter(app, widget.account.uid, p);
      resetTo(context, widget.restore ? const HomeShell() : const InterestPage());
      showNgSnack(context, widget.restore ? 'Akun dipulihkan.' : 'Akun dibuat. Selamat datang, ${p.name}.', kind: SnackKind.success);
    } on UsernameTakenException {
      if (!mounted) return;
      checker.markTaken(key);
      setState(() => saving = false);
    } catch (e) {
      debugPrint('Pendaftaran Google gagal: $e');
      if (!mounted) return;
      setState(() {
        saving = false;
        saveErr = 'Belum tersimpan. ${serverReason(e)}';
      });
    }
  }

  Future<void> _cancel() async {
    await (widget.restore ? widget.actions.doSignOut() : widget.actions.doDiscard()).catchError((Object e) => debugPrint('Keluar gagal: $e'));
    if (!mounted) return;
    final app = AppScope.read(context);
    app.clearGate();
    app.logout();
    resetTo(context, const LoginPage());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: widget.restore ? 'Pulihkan akun' : 'Lengkapi pendaftaran'),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              Text('Akun Google ${widget.account.email}', style: AppText.body.muted),
              NgField(label: 'Nama', icon: 'person', controller: name, onChanged: (_) => setState(() {}), error: nameErr),
              NgField(
                label: 'Username',
                icon: 'alternate_email',
                controller: user,
                inputFormatters: [UsernameInputFormatter()],
                onChanged: (_) {
                  saveErr = null;
                  checker.schedule(widget.account.uid, key);
                  setState(() {});
                },
                helper: checker.isChecking(key)
                    ? 'Memeriksa username...'
                    : (checker.statusOf(key) == UsernameStatus.available ? 'Username tersedia' : 'Huruf kecil, angka, titik, atau garis bawah. 3–20 karakter.'),
                error: userErr,
              ),
              Semantics(
                container: true,
                checked: agreed,
                child: Tap(
                  onTap: () => setState(() => agreed = !agreed),
                  label: 'Saya menyetujui Syarat & Ketentuan NgikutAja',
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: agreed ? AppColors.ink : AppColors.white,
                          border: Border.all(color: agreed ? AppColors.ink : AppColors.control, width: 1.5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: agreed ? const AppIcon('check', size: 16, color: AppColors.white) : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Saya menyetujui Syarat & Ketentuan NgikutAja', style: AppText.body)),
                    ],
                  ),
                ),
              ),
              NgButton('Baca Syarat & Ketentuan', kind: BtnKind.text, onPressed: () => push(context, const TermsPage())),
              if (tried && !agreed) Text('Setujui Syarat & Ketentuan untuk melanjutkan', style: AppText.small.c(AppColors.negative)),
              NgButton(widget.restore ? 'Pulihkan akun' : 'Daftar', expand: true, loading: saving, onPressed: saving ? null : _submit),
              NgButton('Batal', kind: BtnKind.text, expand: true, onPressed: saving ? null : _cancel),
            ],
          ),
        ],
      ),
    );
  }
}
