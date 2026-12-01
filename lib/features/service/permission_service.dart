import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionService {
  /// Minta izin [permission] untuk fitur [namaFitur].
  /// - Sudah diberikan: langsung true, tanpa dialog.
  /// - Diblokir permanen: arahkan ke Settings kalau [promptSettings] true.
  /// - Selain itu: tampilkan dialog izin Android.
  static Future<bool> requestPermission(
    BuildContext context,
    Permission permission,
    String namaFitur, {
    bool promptSettings = true,
  }) async {
    // Periksa status izin terlebih dahulu
    var status = await permission.status;

    // Jika sudah diberikan, tidak perlu meminta ulang
    if (status.isGranted || status.isLimited) {
      return true;
    }

    // Jika diblokir permanen, arahkan pengguna ke Settings
    if (status.isPermanentlyDenied) {
      if (promptSettings && context.mounted) _showSettingsDialog(context, namaFitur);
      return false;
    }

    // Minta izin kepada pengguna
    status = await permission.request();

    if (!context.mounted) return false;

    if (status.isGranted || status.isLimited) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Izin $namaFitur diberikan')),
      );
      return true;
    }

    if (status.isPermanentlyDenied) {
      if (promptSettings) _showSettingsDialog(context, namaFitur);
      return false;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Izin $namaFitur belum diberikan')),
    );

    return false;
  }

  /// Minta beberapa izin satu per satu (Android hanya menampilkan satu dialog izin sekali waktu).
  /// Penolakan satu izin tidak menghentikan yang berikutnya, dan tidak memunculkan dialog Settings.
  static Future<void> requestAll(
    BuildContext context,
    List<(Permission, String)> items,
  ) async {
    for (final (p, nama) in items) {
      if (!context.mounted) return;
      await requestPermission(context, p, nama, promptSettings: false);
    }
  }

  static void _showSettingsDialog(
    BuildContext context,
    String namaFitur,
  ) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Izin diperlukan'),
        content: Text(
          'Izin $namaFitur diblokir. '
          'Silakan aktifkan melalui pengaturan aplikasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await openAppSettings();
            },
            child: const Text('Buka Settings'),
          ),
        ],
      ),
    );
  }
}