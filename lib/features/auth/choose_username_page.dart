import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:flutter/material.dart';

import '../../core/profile_rules.dart';
import '../../widgets/ui.dart';
import '../service/auth_service.dart';
import '../service/data_service.dart' show serverReason;
import '../service/user_service.dart';
import '../shell/home_shell.dart';
import 'login_page.dart';

/// Pilih username (wajib). Tampil setelah login kalau [AppState.needsHandle]: username akun ini sudah
/// diklaim akun lain, tidak sah menurut aturan baru, atau termasuk cadangan. Tidak bisa dilewati;
/// jalan keluar selain menyimpan hanya "Keluar akun".
///
/// Selama rules handles/ belum dipasang, needsHandle tidak pernah true, jadi halaman ini tidak muncul.
class ChooseUsernamePage extends StatefulWidget {
  const ChooseUsernamePage({super.key});

  @override
  State<ChooseUsernamePage> createState() => _ChooseUsernamePageState();
}

class _ChooseUsernamePageState extends State<ChooseUsernamePage> {
  late final TextEditingController input;
  late final UsernameChecker checker = UsernameChecker(() {
    if (mounted) setState(() {});
  }, fallback: false);
  bool tried = false;
  bool saving = false;
  String? saveErr;

  String get key => usernameKey(input.text);

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    String email = '';
    try {
      email = FirebaseAuth.instance.currentUser?.email ?? '';
    } catch (_) {}
    // Usulan pertama yang bukan username lama (yang lama justru tidak bisa dipakai).
    final old = usernameKey(app.me.handle);
    final ideas = usernameCandidates(email, app.uid ?? '');
    input = TextEditingController(text: ideas.where((c) => c != old).firstOrNull ?? '');
    checker.schedule(app.uid, key);
  }

  @override
  void dispose() {
    checker.dispose();
    input.dispose();
    super.dispose();
  }

  String? get error {
    final e = validateUsername(key);
    if (e != null) return tried || input.text.isNotEmpty ? e : null;
    if (checker.statusOf(key) == UsernameStatus.taken) return 'Username sudah dipakai';
    return saveErr;
  }

  String? get helper {
    if (validateUsername(key) != null) return null;
    if (checker.isChecking(key)) return 'Memeriksa username...';
    if (checker.statusOf(key) == UsernameStatus.available) return 'Username tersedia';
    return null;
  }

  Future<void> _save() async {
    setState(() {
      tried = true;
      saveErr = null;
    });
    final k = key;
    final app = AppScope.read(context);
    final uid = app.uid;
    if (uid == null || validateUsername(k) != null || checker.statusOf(k) == UsernameStatus.taken) return;
    setState(() => saving = true);
    try {
      final handle = await UserService().changeHandle(uid, from: app.me.handle, to: k);
      if (!mounted) return;
      // Isi HP baru berubah setelah server menerima. updateProfile ikut memperbarui profil publik.
      app.updateProfile(name: app.me.name, username: normalizeUsername(handle), bio: app.me.bio);
      app.setNeedsHandle(uid, false);
    } on UsernameTakenException {
      if (!mounted) return;
      checker.markTaken(k);
      setState(() => saving = false);
    } catch (e) {
      debugPrint('Username belum tersimpan: $e');
      if (!mounted) return;
      setState(() {
        saving = false;
        saveErr = 'Username belum tersimpan. ${serverReason(e)}';
      });
    }
  }

  /// Sama dengan "Keluar dari akun" di Pengaturan, tanpa dialog konfirmasi.
  Future<void> _logout() async {
    final app = AppScope.read(context);
    await app.onSigningOut?.call();
    if (!mounted) return;
    await AuthService().logout();
    if (!mounted) return;
    app.logout();
    shellTab.value = tabExplore;
    resetTo(context, const LoginPage());
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ok = validateUsername(key) == null && checker.statusOf(key) != UsernameStatus.taken;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(kMargin, 24, kMargin, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight - 48),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Pilih username baru', style: AppText.h1),
                      const SizedBox(height: 8),
                      Text(
                        'Username ${app.me.handle} sudah dipakai akun lain atau tidak bisa dipakai lagi. '
                        'Pilih username baru untuk melanjutkan.',
                        style: AppText.body.muted,
                      ),
                      const SizedBox(height: 24),
                      NgField(
                        label: 'Username',
                        icon: 'alternate_email',
                        controller: input,
                        inputFormatters: [UsernameInputFormatter()],
                        onChanged: (_) {
                          saveErr = null;
                          checker.schedule(app.uid, key);
                          setState(() {});
                        },
                        onSubmitted: (_) => _save(),
                        trailing: helper == 'Username tersedia'
                            ? const AppIcon('check_circle', size: 20, color: AppColors.positive, filled: true)
                            : null,
                        helper: helper ?? 'Huruf kecil, angka, titik, atau garis bawah. 3–20 karakter.',
                        error: error,
                      ),
                      const Spacer(),
                      const SizedBox(height: 24),
                      NgButton('Simpan username', expand: true, loading: saving, onPressed: ok && !saving ? _save : null),
                      const SizedBox(height: 8),
                      NgButton('Keluar akun', kind: BtnKind.text, expand: true, onPressed: saving ? null : _logout),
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
