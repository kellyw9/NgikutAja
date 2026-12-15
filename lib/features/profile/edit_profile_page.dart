import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import '../../core/profile_rules.dart';
import '../service/data_service.dart' show isPermissionDenied, serverReason;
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

  /// Ketersediaan username: handles/ dulu, kalau ditolak server kembali ke query profiles.
  late final checker = UsernameChecker(() {
    if (mounted) setState(() {});
  });
  bool saving = false;

  String get userKey => normalizeUsername(user.text);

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
    if (!AppScope.read(context).usernameAvailable(userKey)) return 'Username sudah dipakai';
    if (checker.statusOf(userKey) == UsernameStatus.taken) return 'Username sudah dipakai';
    return null;
  }

  /// Keterangan di bawah kolom username (hanya kalau username diganti dan formatnya sah).
  String? userHelper(String? err) {
    if (err != null || '@$userKey' == me.handle) return null;
    if (checker.isChecking(userKey)) return 'Memeriksa username...';
    if (checker.statusOf(userKey) == UsernameStatus.available) return 'Username tersedia.';
    return null;
  }

  /// Simpan. Username yang diganti disimpan ke server DULU (klaim unik lewat changeHandle); isi HP baru
  /// berubah setelah server menerima, supaya username di HP tidak berubah padahal di server gagal.
  /// Sudah dipakai: error di kolom, halaman tetap terbuka. Rules handles/ belum dipasang
  /// (permission-denied): cara lama, updateProfile ditunggu dulu lalu profil publik ikut diperbarui.
  Future<void> _save() async {
    if (saving) return;
    if (nameErr != null || userErr != null || phoneErr != null) {
      setState(() {});
      return;
    }
    final app = AppScope.read(context);
    final newName = normalizeName(name.text);
    final key = userKey;
    String? uid;
    try {
      uid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {} // tanpa Firebase (tes): hanya di HP
    var profileSaved = false; // users/{uid} sudah memuat nama, username, dan bio baru

    if ('@$key' != me.handle && uid != null) {
      setState(() => saving = true);
      try {
        await UserService().changeHandle(uid, from: me.handle, to: key);
      } on UsernameTakenException {
        if (!mounted) return;
        checker.markTaken(key);
        setState(() => saving = false);
        return;
      } catch (e) {
        if (!isPermissionDenied(e)) {
          debugPrint('Username belum tersimpan: $e');
          if (!mounted) return;
          setState(() => saving = false);
          showNgSnack(context, 'Username belum tersimpan. ${serverReason(e)}', kind: SnackKind.error);
          return;
        }
        try {
          await UserService().updateProfile(uid, name: newName, handle: '@$key', bio: bio.text).timeout(const Duration(seconds: 10));
        } on TimeoutException {
          // Offline: tulisan antre di SDK dan terkirim begitu tersambung.
        } catch (e) {
          debugPrint('Profil belum tersimpan: $e');
          if (!mounted) return;
          setState(() => saving = false);
          showNgSnack(context, 'Perubahan belum tersimpan ke server. ${serverReason(e)}', kind: SnackKind.error);
          return;
        }
        profileSaved = true;
      }
      if (!mounted) return;
    }

    // Foto profil: diunggah ke Cloudinary dulu, lalu alamatnya disimpan di users/{uid} dan profiles/{uid}.
    // Dulu hanya disimpan di memori HP, jadi hilang setiap aplikasi dibuka ulang.
    if (photo != me.photo) {
      setState(() => saving = true);
      try {
        await app.setProfilePhoto(photo);
      } catch (e) {
        debugPrint('Foto profil belum tersimpan: $e');
        if (!mounted) return;
        setState(() => saving = false);
        showNgSnack(
          context,
          e is PhotoUploadException ? 'Foto profil belum terunggah. Periksa koneksi lalu coba lagi.' : 'Foto profil belum tersimpan. ${serverReason(e)}',
          kind: SnackKind.error,
        );
        return;
      }
      if (!mounted) return;
    }
    if (phoneChanged) app.setPhone(phone.text);
    // Ikut memperbarui profil publik (onProfileChanged -> publishProfile).
    app.updateProfile(name: newName, username: key, bio: bio.text);

    // Nama dan bio: tidak di-await, SDK menulis ke cache lokal dulu jadi layar tidak menunggu server.
    // Username tidak dikirim lagi di sini: sudah tersimpan di atas, atau memang tidak diganti.
    final host = Navigator.of(context).context; // tetap hidup walau halaman ini sudah ditutup
    if (uid != null && !profileSaved) {
      UserService().updateProfile(uid, name: newName, bio: bio.text).catchError((Object e) {
        debugPrint('Profil belum tersimpan: $e');
        if (host.mounted) showNgSnack(host, 'Perubahan belum tersimpan ke server. ${serverReason(e)}', kind: SnackKind.error);
      });
    }

    Navigator.pop(context);
    showNgSnack(context, 'Profil tersimpan.', kind: SnackKind.success);
  }
  
  @override
  void dispose() {
    checker.dispose();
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
          actions: [NgButton('Simpan', kind: BtnKind.text, size: BtnSize.md, loading: saving, onPressed: dirty && !saving ? _save : null)],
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
                  onChanged: (_) {
                    // Cek ketersediaan hanya untuk username yang diganti (uid null = tanpa login: tidak dicek).
                    checker.schedule('@$userKey' == me.handle ? null : AppScope.read(context).uid, userKey);
                    setState(() {});
                  },
                  trailing: userHelper(uErr) == 'Username tersedia.'
                      ? const AppIcon('check_circle', size: 20, color: AppColors.positive, filled: true)
                      : null,
                  helper: userHelper(uErr),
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
