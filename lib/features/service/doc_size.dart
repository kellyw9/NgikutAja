import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;

import '../../data/app_state.dart' show DocumentTooLargeException;

/// Ukuran dokumen Firestore. Firestore menolak dokumen di atas 1 MiB (1.048.576 byte) dengan error
/// invalid-argument. Jumlah hari tidak dibatasi; yang dijaga ukuran datanya.
///
/// Perkiraan dari panjang JSON (UTF-8) sedikit berbeda dari hitungan Firestore, jadi batasnya diberi
/// ruang. Foto base64 sudah dibatasi PhotoBudget (sekitar 800 KB per dokumen); sisanya teks jadwal,
/// catatan, pengeluaran, dan jurnal.
const int maxDocBytes = 1000 * 1000;

/// Perkiraan ukuran [data] (map atau teks JSON) dalam byte.
int docBytes(Object? data) => utf8.encode(data is String ? data : jsonEncode(data, toEncodable: (o) => '$o')).length;

bool fitsInDoc(Object? data) => docBytes(data) <= maxDocBytes;

/// Gagal karena dokumen terlalu besar: dicek sebelum menulis, atau ditolak server.
bool isTooLarge(Object e) =>
    e is DocumentTooLargeException ||
    (e is fs.FirebaseException && e.code == 'invalid-argument' && RegExp(r'size|exceed|too (big|large)', caseSensitive: false).hasMatch(e.message ?? ''));
