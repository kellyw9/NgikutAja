import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/services.dart';
import 'package:ngikutaja/features/service/photo_codec.dart';

/// Tes penyimpanan foto pengguna sebagai teks base64.
/// Jalankan: flutter test test/create_photo_test.dart
void main() {
  test('foto pengguna di-encode lalu dipulihkan dengan isi yang sama', () {
    final key = PhotoStore.put(Uint8List.fromList([1, 2, 3, 4]));
    final data = encodePhoto(key);
    expect(data, isNotNull);

    final baru = restorePhoto(key, data);
    expect(baru, isNotNull);
    expect(PhotoStore.get(baru!), [1, 2, 3, 4]);
  });

  test('foto bawaan (nama aset) tidak di-encode dan kuncinya tetap', () {
    expect(encodePhoto('holbung'), isNull);
    expect(restorePhoto('holbung', null), 'holbung');
  });

  test('kunci memori lama tanpa data menjadi kosong', () {
    expect(restorePhoto('mem:99999', null), isNull);
  });

  test('foto terlalu besar tidak ikut disimpan', () {
    final key = PhotoStore.put(Uint8List(maxPhotoBytes + 1));
    expect(encodePhoto(key), isNull);
  });

  test('jatah total per dokumen: foto yang melebihi sisa jatah dilewati', () {
    final budget = PhotoBudget(1000);
    final a = PhotoStore.put(Uint8List(600));
    final b = PhotoStore.put(Uint8List(600));
    final c = PhotoStore.put(Uint8List(300));
    expect(encodePhoto(a, budget), isNotNull);
    expect(encodePhoto(b, budget), isNull); // 600 > sisa 400
    expect(encodePhoto(c, budget), isNotNull); // 300 <= sisa 400
    expect(budget.left, 100);
  });

  test('data base64 rusak tidak membuat error', () {
    expect(restorePhoto('mem:1', '%%%bukan-base64%%%'), isNull);
  });

  test('tanpa foto, semuanya aman', () {
    expect(encodePhoto(null), isNull);
    expect(restorePhoto(null, null), isNull);
  });
}
