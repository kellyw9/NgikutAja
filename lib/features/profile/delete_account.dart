import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../auth/login_page.dart';
import '../service/account_deletion.dart';
import '../service/auth_service.dart' show FirebaseDeletionAuth;
import '../service/data_service.dart' show showSyncMessage;
import '../service/offline_trips.dart';
import '../service/trip_store.dart';
import '../shell/home_shell.dart';

/// Isi kotak password untuk login ulang (akun email). Null = dibatalkan.
Future<String?> askPassword(BuildContext context) {
  final input = TextEditingController();
  return showNgSheet<String>(
    context,
    title: 'Masukkan password',
    sub: 'Demi keamanan, masukkan password akunmu sebelum menghapus akun.',
    dispose: [input],
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Gap(
        16,
        children: [
          NgField(
            label: 'Password',
            icon: 'lock',
            controller: input,
            obscure: true,
            autofocus: true,
            autofillHints: const [AutofillHints.password],
            onChanged: (_) => set(() {}),
            onSubmitted: (v) => v.isEmpty ? null : Navigator.pop(ctx, v),
          ),
          NgButton(
            'Hapus akun',
            kind: BtnKind.danger,
            expand: true,
            onPressed: input.text.isEmpty ? null : () => Navigator.pop(ctx, input.text),
          ),
        ],
      ),
    ),
  );
}

/// Hapus akun dari Pengaturan atau dari "Lanjutkan hapus akun" (AccountGatePage).
/// Urutan: konfirmasi, cek online, login ulang di tempat (password atau Google), bersihkan data, hapus akun Auth.
/// Login ulang gagal atau dibatalkan: tidak ada data yang disentuh, pesan jelas. Pembersihan terputus:
/// keluar dari akun; saat masuk lagi ditawari "Lanjutkan hapus akun".
Future<void> deleteAccountFlow(BuildContext context, {DeletionAuth? auth, fs.FirebaseFirestore? db, bool resumed = false}) async {
  final app = AppScope.read(context);
  final r = await showNgDialog(
    context,
    icon: 'delete',
    title: resumed ? 'Lanjutkan hapus akun?' : 'Hapus akun?',
    body:
        'Profil, username, teman, chat, dan data pribadimu dihapus permanen. Itinerary yang sudah kamu publish tetap ada. '
        'Trip bersama milikmu dipindahkan ke anggota lain; trip pribadi dihapus.',
    actions: const [
      DialogAction('Hapus akun', kind: BtnKind.danger, value: true),
      DialogAction('Batal'),
    ],
  );
  if (r != true || !context.mounted) return;
  final a = auth ?? FirebaseDeletionAuth();
  final uid = a.uid;
  if (uid == null) return;
  if (!app.online) {
    showNgSnack(context, 'Tidak ada koneksi internet. Hapus akun butuh koneksi.', kind: SnackKind.error);
    return;
  }
  String? password;
  if (a.method == ReauthMethod.password) {
    password = await askPassword(context);
    if (password == null || !context.mounted) return;
  }

  var cleaning = false;
  final nav = Navigator.of(context, rootNavigator: true);
  var progress = false;
  void closeProgress() {
    if (progress) nav.pop();
    progress = false;
  }

  try {
    final report = await deleteAccountNow(
      auth: a,
      online: app.online,
      password: password,
      db: db,
      fallbackName: app.me.name,
      beforeCleanup: () async {
        cleaning = true;
        if (context.mounted) {
          progress = true;
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => PopScope(
              canPop: false,
              child: Dialog(
                backgroundColor: AppColors.surface,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Row(
                    children: [
                      const SpinIcon(),
                      const SizedBox(width: 16),
                      Expanded(child: Text('Menghapus akun...', style: AppText.body)),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        // HP ini berhenti menerima push untuk akun ini, lalu layanan berhenti menulis atas namanya.
        await app.onSigningOut?.call().catchError((Object _) {});
        app.closing = true;
        TripStore.stop();
      },
    );
    closeProgress();
    await OfflineTrips.forget(uid);
    await a.signOut();
    final moved = report.transferred.length;
    if (!context.mounted) return;
    _leave(
      context,
      app,
      'Akunmu sudah dihapus.${moved > 0 ? ' $moved trip bersama dipindahkan ke anggota lain.' : ''}'
      '${report.skipped.isNotEmpty ? ' Sebagian data (${report.skipped.join(', ')}) belum bisa dihapus dari aplikasi.' : ''}',
    );
  } on DeletionFailure catch (e) {
    closeProgress();
    if (!cleaning) {
      // Belum ada data yang disentuh: tetap di halaman.
      if (context.mounted) showNgSnack(context, e.message, kind: e.canceled ? SnackKind.neutral : SnackKind.error);
      return;
    }
    // Data sudah mulai dibersihkan: keluar; saat masuk lagi ditawari "Lanjutkan hapus akun".
    await a.signOut().catchError((Object _) {});
    if (context.mounted) _leave(context, app, e.message, error: true);
  }
}

void _leave(BuildContext context, AppState app, String message, {bool error = false}) {
  app.closing = false;
  app.clearGate();
  app.logout();
  Profiles.instance.clear();
  shellTab.value = tabExplore;
  resetTo(context, const LoginPage());
  showSyncMessage(message, error: error ? message : null);
}
