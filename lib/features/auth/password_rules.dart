import 'package:flutter/widgets.dart' show Color;

import '../../core/colors.dart';

/// Aturan password baru, dipakai register dan form password lain di aplikasi.
/// Satu-satunya syarat wajib: minimal [kMinPassword] karakter. Samakan dengan password policy
/// di Firebase Console, karena reset password lewat tautan email diketik di halaman web Firebase.
const kMinPassword = 8;

/// Error password baru, atau null kalau sudah sah.
String? validateNewPassword(String p) {
  if (p.isEmpty) return 'Isi password dulu';
  if (p.length < kMinPassword) return 'Minimal $kMinPassword karakter';
  return null;
}

/// Error konfirmasi password, atau null kalau sudah sama.
String? validateConfirmPassword(String p, String confirm) {
  if (confirm.isEmpty) return 'Ketik ulang password';
  if (confirm != p) return 'Password belum sama';
  return null;
}

/// Indikator kekuatan: (isi bar 0..1, label, warna). Campur huruf dan angka serta panjang
/// minimal 10 hanya menentukan label "Kuat", bukan syarat wajib.
(double, String, Color) passwordStrength(String p) {
  if (p.isEmpty) return (0, 'Minimal $kMinPassword karakter', AppColors.sunk);
  if (p.length < kMinPassword) return (.33, 'Terlalu pendek, minimal $kMinPassword karakter', AppColors.negative);
  final mixed = RegExp(r'[A-Za-z]').hasMatch(p) && RegExp(r'\d').hasMatch(p);
  return mixed && p.length >= 10 ? (1, 'Kuat', AppColors.positive) : (.66, 'Cukup kuat, minimal $kMinPassword karakter', AppColors.positive);
}
