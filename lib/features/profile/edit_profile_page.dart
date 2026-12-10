import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import '../../core/profile_rules.dart';
import '../service/data_service.dart' show serverReason;
import '../service/user_service.dart';
import '../../widgets/ui.dart';

/// 9.2 Edit Profil (+ dialog perubahan belum disimpan).
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final me = AppScope.read(context).me;
  late final name = TextEditingController(text: me.name);
  late final user = TextEditingController(text: me.handle.replaceFirst('@', ''));
  late final bio = TextEditingController(text: me.bio);
  late final phone = TextEditingController(text: AppScope.read(context).phone ?? '');
  late String? photo = me.photo;

  bool get phoneChanged => phone.text.trim() != (AppScope.read(context).phone ?? '');

  bool get dirty =>
      normalizeName(name.text) != me.name ||
      '@${normalizeUsername(user.text)}' != me.handle ||
      bio.text.trim() != me.bio ||
      photo != me.photo ||
      phoneChanged;

  /// Aturan di core/profile_rules.dart. Nama yang tidak diganti tidak dinilai ulang (akun lama).
  String? get nameErr => validateName(name.text, current: me.name);

  String? get phoneErr {
    final t = phone.text.trim();
    if (t.isEmpty) return null;
    final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length < 9 || digits.length > 15 ? 'Nomor HP tidak valid' : null;
  }

  String? get userErr {
    // Format dan username cadangan: core/profile_rules.dart. Username yang tidak diganti tidak dinilai ulang.
    final e = validateUsername(user.text, current: me.handle);
    if (e != null) return e;
    if (!AppScope.read(context).usernameAvailable(normalizeUsername(user.text))) return 'Username sudah dipakai';
    return null;
  }

   void _save() {
    if (nameErr != null || userErr != null || phoneErr != null) {
      setState(() {});
      return;
    }
    me.photo = photo;
    final app = AppScope.read(context);
    if (phoneChanged) app.setPhone(phone.text);
    app.updateProfile(name: normalizeName(name.text), username: normalizeUsername(user.text), bio: bio.text);

    // UPDATE ke Firestore. Tidak di-await: SDK menulis ke cache lokal dulu,
    // jadi layar tidak menunggu server (sama seperti centang checkbox di tutorial).
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final host = Navigator.of(context).context; // tetap hidup walau halaman ini sudah ditutup
    if (uid != null) {
      UserService()
          .updateProfile(uid, name: normalizeName(name.text), handle: '@${normalizeUsername(user.text)}', bio: bio.text)
          .catchError((Object e) {
        debugPrint('Profil belum tersimpan: $e');
        if (host.mounted) showNgSnack(host, 'Perubahan belum tersimpan ke server. ${serverReason(e)}', kind: SnackKind.error);
      });
    }

    Navigator.pop(context);
    showNgSnack(context, 'Profil tersimpan.', kind: SnackKind.success);
  }
  
  @override
  void dispose() {
    name.dispose();
    user.dispose();
    bio.dispose();
    phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uErr = userErr;
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final r = await showNgDialog(
          context,
          title: 'Buang perubahan?',
          body: 'Perubahan profil yang baru kamu buat belum disimpan.',
          actions: const [
            DialogAction('Lanjut edit', kind: BtnKind.primary, value: false),
            DialogAction('Buang perubahan', kind: BtnKind.dangerText, value: true),
          ],
        );
        if (r == true && context.mounted) {
          name.text = me.name;
          user.text = me.handle.replaceFirst('@', '');
          bio.text = me.bio;
          phone.text = AppScope.read(context).phone ?? '';
          photo = me.photo;
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: NgAppBar(
          title: 'Edit profil',
          back: 'close',
          onBack: () => Navigator.maybePop(context),
          actions: [NgButton('Simpan', kind: BtnKind.text, size: BtnSize.md, onPressed: dirty ? _save : null)],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
          children: [
            Gap(
              16,
              children: [
                Row(
                  children: [
                    Avatar(me.name, size: 64, tint: me.tint, photo: photo),
                    const SizedBox(width: 14),
                    NgButton(
                      'Ganti foto profil',
                      kind: BtnKind.secondary,
                      size: BtnSize.md,
                      icon: 'photo_camera',
                      onPressed: () async {
                        final p = await pickPhotoSheet(context, title: 'Foto profil', canRemove: photo != null);
                        if (p != null) setState(() => photo = p.isEmpty ? null : p);
                      },
                    ),
                  ],
                ),
                NgField(
                  label: 'Nama lengkap',
                  controller: name,
                  onChanged: (_) => setState(() {}),
                  error: nameErr,
                ),
                NgField(
                  label: 'Username',
                  controller: user,
                  icon: 'alternate_email',
                  inputFormatters: [UsernameInputFormatter()],
                  onChanged: (_) => setState(() {}),
                  trailing: uErr == null ? const AppIcon('check_circle', size: 20, color: AppColors.positive, filled: true) : null,
                  helper: uErr == null ? 'Username tersedia.' : null,
                  error: uErr,
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NgField(label: 'Bio', controller: bio, area: true, maxLength: 150, onChanged: (_) => setState(() {})),
                    const SizedBox(height: 4),
                    Text('${bio.text.length}/150', style: AppText.small.muted, textAlign: TextAlign.right),
                  ],
                ),
                NgField(
                  label: 'Nomor HP (opsional)',
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  hint: '0812xxxxxxx',
                  onChanged: (_) => setState(() {}),
                  helper: phoneErr == null ? 'Tidak tampil di profil. Dipakai agar teman yang menyimpan nomormu bisa menemukanmu.' : null,
                  error: phoneErr,
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
            child: NgButton('Simpan perubahan', expand: true, onPressed: dirty ? _save : null),
          ),
        ),
      ),
    );
  }
}
