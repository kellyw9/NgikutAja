import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, FirebaseAuthException;
import '../service/auth_service.dart';
import '../service/offline_trips.dart';
import '../service/user_service.dart';
import '../../widgets/ui.dart';
import '../auth/login_page.dart';
import '../auth/terms_page.dart';
import '../shell/home_shell.dart';
import '../travel/offline_page.dart';

/// 9.7 Pengaturan (+ konfirmasi logout).
/// Total ukuran salinan offline di HP ini, misalnya " (1,2 MB)".
String _offlineBytes(List<Trip> trips) {
  final total = trips.fold(0, (a, t) => a + (OfflineTrips.bytes[t.id] ?? 0));
  return total == 0 ? '' : ' (${sizeLabel(total)})';
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _logout(BuildContext context) async {
    final r = await showNgDialog(
      context,
      icon: 'logout',
      title: 'Keluar dari akun?',
      body: 'Trip yang tersimpan offline tetap tersimpan di perangkat ini sampai kamu masuk dengan akun lain.',
      actions: const [
        DialogAction('Keluar', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r == true && context.mounted) {
      // Selagi masih login: HP ini berhenti menerima push untuk akun ini.
      await AppScope.read(context).onSigningOut?.call();
      if (!context.mounted) return;
      await AuthService().logout();
      if (!context.mounted) return;
      AppScope.read(context).logout();
      shellTab.value = tabExplore;
      resetTo(context, const LoginPage());
    }
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final r = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus akun?',
      body: 'Profil dan akunmu dihapus permanen dan tidak bisa dikembalikan.',
      actions: const [
        DialogAction('Hapus akun', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r != true || !context.mounted) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      // Urutan penting: dokumen Firestore dihapus dulu, selagi masih login.
      await UserService().deleteProfile(user.uid);
      await AuthService().deleteAccount();
      // Trip yang disimpan offline di HP ini ikut dihapus.
      await OfflineTrips.forget(user.uid);
    } catch (e) {
      if (!context.mounted) return;
      final msg = e is FirebaseAuthException ? authErrorMessage(e.code) : 'Gagal menghapus akun.';
      showNgSnack(context, msg, kind: SnackKind.error);
      return;
    }

    if (!context.mounted) return;
    AppScope.read(context).logout();
    shellTab.value = tabExplore;
    resetTo(context, const LoginPage());
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final offline = app.trips.where((t) => t.offline).toList();
    Widget sw(String key, String title, [String? sub]) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: sub != null ? 60 : 50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.body),
                  if (sub != null) ...[const SizedBox(height: 2), Text(sub, style: AppText.small.muted)],
                ],
              ),
            ),
            const SizedBox(width: 12),
            NgToggle(app.settings[key]!, label: title, onChanged: (v) => app.setSetting(key, v)),
          ],
        ),
      ),
    );
    Widget group(String title, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppText.smallStrong.muted),
        const SizedBox(height: 6),
        BoxList(inset: 14, children: rows),
      ],
    );

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Pengaturan'),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              group('Aplikasi', [ListRow(icon: 'language', title: 'Bahasa tampilan', sub: 'Bahasa Indonesia', trailing: null, padH: 14)]),
              group('Notifikasi pengingat', [
                sw('remindEach', 'Pengingat sebelum aktivitas', '30 menit sebelumnya'),
                sw('remindDayBefore', 'Pengingat H-1 perjalanan', 'Pukul 19.00 malam sebelum berangkat'),
                sw('invites', 'Undangan trip bersama'),
                sw('social', 'Interaksi sosial (like, komentar, pengikut baru)'),
                sw('chat', 'Pesan dari teman'),
                sw('payments', 'Status transaksi dan pembelian'),
              ]),
              group('Privasi', [sw('activity', 'Tampilkan status aktif', 'Teman bisa melihat saat kamu online dan kapan terakhir aktif')]),
              group('Penyimpanan offline', [
                sw('autoDownload', 'Unduh otomatis trip yang diadopsi', 'Hanya melalui jaringan Wi-Fi'),
                ListRow(
                  icon: 'download_for_offline',
                  title: 'Kelola data offline',
                  sub: offline.isEmpty
                      ? 'Belum ada trip tersimpan'
                      : '${offline.length} trip tersimpan${_offlineBytes(offline)}',
                  padH: 14,
                  onTap: () => push(context, const OfflinePage()),
                ),
              ]),
              group('Informasi aplikasi', [
                ListRow(
                  icon: 'info',
                  title: 'Tentang NgikutAja',
                  sub: 'Versi 1.0.0, Tugas Besar Pemrograman Mobile',
                  padH: 14,
                  onTap: () => push(context, const AboutPage()),
                ),
                ListRow(icon: 'info', title: 'Syarat & Ketentuan', padH: 14, onTap: () => push(context, const TermsPage())),
              ]),
              NgButton('Keluar dari akun', kind: BtnKind.dangerText, icon: 'logout', expand: true, onPressed: () => _logout(context)),
              NgButton('Hapus akun', kind: BtnKind.dangerText, icon: 'delete', expand: true, onPressed: () => _deleteAccount(context)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tentang aplikasi + kredit foto (wajib untuk lisensi CC BY / CC BY-SA).
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.ground,
    appBar: const NgAppBar(title: 'Tentang NgikutAja'),
    body: FutureBuilder<String>(
      future: rootBundle.loadString('assets/photos/credits.json'),
      builder: (context, snap) {
        final credits = snap.hasData ? (jsonDecode(snap.data!) as Map<String, dynamic>) : const <String, dynamic>{};
        return ListView(
          padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
          children: [
            Gap(
              16,
              children: [
                const Align(alignment: Alignment.centerLeft, child: Wordmark(large: false)),
                Text('Versi 1.0.0. Aplikasi itinerary liburan sosial untuk Tugas Besar Pemrograman Mobile.', style: AppText.body),
                const NgBanner(
                  kind: BannerKind.info,
                  text:
                      'Semua nama, itinerary, ulasan, dan transaksi di aplikasi ini adalah data contoh. Pembayaran dan lokasi check-in masih simulasi.',
                ),
                Text('Kredit foto', style: AppText.h2),
                if (snap.hasError) Text('Daftar kredit tidak bisa dimuat.', style: AppText.body.muted),
                if (!snap.hasData && !snap.hasError) const Align(alignment: Alignment.centerLeft, child: SpinIcon()),
                for (final e in credits.entries)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Photo(e.key, width: 44, height: 44, radius: AppRadius.inner),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((e.value as Map)['title'] as String, style: AppText.bodyStrong),
                            const SizedBox(height: 2),
                            Text('${(e.value as Map)['artist']}, ${(e.value as Map)['license']}, Wikimedia Commons', style: AppText.small.muted),
                          ],
                        ),
                      ),
                    ],
                  ),
                Text('Ikon: Material Symbols (Google, Apache 2.0). Huruf: Plus Jakarta Sans (SIL Open Font License).', style: AppText.small.muted),
              ],
            ),
          ],
        );
      },
    ),
  );
}
