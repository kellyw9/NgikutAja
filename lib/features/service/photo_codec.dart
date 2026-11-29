import 'dart:convert';

import '../../data/services.dart';

/// Foto pilihan pengguna hanya ada di memori (kunci `mem:<id>`) dan hilang saat aplikasi ditutup
/// atau di-refresh. Supaya ikut tersimpan di server, isinya diubah jadi teks base64 dan dipulihkan
/// saat dimuat. Foto bawaan (nama aset, misalnya "holbung") tidak perlu disimpan.

/// Batas ukuran satu foto (byte).
const int maxPhotoBytes = 400 * 1024;

/// Batas total foto (byte) dalam SATU dokumen Firestore. Dokumen maksimal 1 MiB dan base64
/// menambah sekitar 33%, jadi 600 KB mentah menjadi sekitar 800 KB, masih ada ruang untuk teks.
const int maxDocPhotoBytes = 600 * 1024;

/// Sisa jatah foto untuk satu dokumen. Buat satu per dokumen, lalu teruskan ke [encodePhoto].
class PhotoBudget {
  PhotoBudget([this.left = maxDocPhotoBytes]);
  int left;
}

/// Mengubah foto pengguna jadi base64. Null kalau bukan foto pengguna, sudah tidak ada di memori,
/// lebih besar dari [maxPhotoBytes], atau melebihi sisa jatah [budget].
String? encodePhoto(String? key, [PhotoBudget? budget]) {
  if (key == null || !key.startsWith('mem:')) return null;
  final bytes = PhotoStore.get(key);
  if (bytes == null || bytes.length > maxPhotoBytes) return null;
  if (budget != null) {
    if (bytes.length > budget.left) return null;
    budget.left -= bytes.length;
  }
  return base64Encode(bytes);
}

/// Menentukan kunci foto setelah dimuat dari server.
/// - Ada data base64: dimasukkan lagi ke memori dan dikembalikan kunci barunya.
/// - Kunci memori lama tanpa data (sudah tidak berlaku): null.
/// - Selain itu (misalnya foto bawaan): kunci dikembalikan apa adanya.
String? restorePhoto(String? key, String? data) {
  if (data != null) {
    try {
      return PhotoStore.put(base64Decode(data));
    } catch (_) {
      return null;
    }
  }
  if (key != null && key.startsWith('mem:')) return null;
  return key;
}
