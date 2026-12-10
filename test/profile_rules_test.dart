// Tes aturan nama dan username (lib/core/profile_rules.dart).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/core/profile_rules.dart';

void main() {
  group('validateUsername', () {
    test('username sah', () {
      for (final u in ['budi', 'budi_ab12', 'budi.santoso', 'a1b', '@budi', ' budi ', 'x2y', 'abcdefghij0123456789']) {
        expect(validateUsername(u), isNull, reason: u);
      }
    });

    test('panjang batas: 3 dan 20 lolos, 2 dan 21 ditolak', () {
      expect(validateUsername('abc'), isNull);
      expect(validateUsername('a' * 20), isNull);
      expect(validateUsername('ab'), 'Minimal 3 karakter');
      expect(validateUsername('a' * 21), 'Maksimal 20 karakter');
    });

    test('tanpa huruf ditolak', () {
      for (final u in ['12345', '___', '1.2_3', '...']) {
        expect(validateUsername(u), 'Username harus berisi minimal 1 huruf', reason: u);
      }
    });

    test('huruf besar, spasi, strip, huruf non-Latin, dan emoji ditolak', () {
      for (final u in ['Budi', 'budi santoso', 'budi-s', 'ñandu', '李明明', 'budi😀', 'budi❤️']) {
        expect(validateUsername(u), 'Pakai huruf kecil, angka, titik, atau garis bawah', reason: u);
      }
    });

    test('kosong', () {
      expect(validateUsername(''), 'Isi username dulu');
      expect(validateUsername('@'), 'Isi username dulu');
    });

    test('username cadangan (data contoh dan nama resmi) ditolak', () {
      for (final u in ['dindasaragi', '@kevintbn', 'admin', 'ngikutaja', 'support']) {
        expect(validateUsername(u), 'Username ini tidak bisa dipakai', reason: u);
      }
    });

    test('username sekarang yang tidak diganti tidak dinilai ulang', () {
      expect(validateUsername('dindasaragi', current: '@dindasaragi'), isNull);
      expect(validateUsername('12345', current: '@12345'), isNull);
      expect(validateUsername('12346', current: '@12345'), 'Username harus berisi minimal 1 huruf');
    });
  });

  group('validateName', () {
    test('huruf Latin, beraksen, dan non-Latin', () {
      for (final n in ['Budi', 'Ñandú', '李', 'Nguyễn Văn An', 'Сергей', 'محمد', 'Δημήτρης', 'สมชาย', 'Siti Nurhaliza']) {
        expect(validateName(n), isNull, reason: n);
      }
    });

    test('nama dengan simbol boleh', () {
      for (final n in ['Budi & Ani', "D'Angelo", 'Toko #1', 'Budi ★', 'Kopi™', 'Merek®', '© Budi', 'A.B. Santoso', 'Rina (Medan)', 'Lagu ♪']) {
        expect(validateName(n), isNull, reason: n);
      }
    });

    test('piktograf tanpa VS16 juga ditolak: ❤ ♥ ☺ ✌', () {
      for (final n in ['Love ❤ Medan', 'I ♥ Toba', 'Budi ☺', 'Budi ✌']) {
        expect(validateName(n), 'Nama tidak boleh berisi emoji', reason: n);
      }
    });

    test('emoji ditolak: wajah, warna kulit, ZWJ, bendera, VS16, keycap', () {
      for (final n in [
        'Budi 😀',
        'Budi 👍🏽',
        'Keluarga 👨‍👩‍👧',
        'Budi 🇮🇩',
        'Budi ❤️',
        'Budi \u2764\uFE0F',
        'No 1️⃣',
        'Budi 🕷',
        'Budi\u200DAni',
      ]) {
        expect(validateName(n), 'Nama tidak boleh berisi emoji', reason: n);
      }
    });

    test('tanpa huruf ditolak', () {
      for (final n in ['12345', '★★★', '...', '#1']) {
        expect(validateName(n), 'Nama harus berisi minimal 1 huruf', reason: n);
      }
    });

    test('kosong dan hanya spasi', () {
      expect(validateName(''), 'Isi nama dulu');
      expect(validateName('   '), 'Isi nama dulu');
    });

    test('panjang batas dihitung per huruf yang terlihat', () {
      expect(validateName('a' * 40), isNull);
      expect(validateName('a' * 41), 'Maksimal 40 karakter');
      expect(validateName('李' * 40), isNull);
      // é sebagai e + tanda aksen (2 kode) tetap dihitung satu huruf.
      expect(validateName('e\u0301' * 40), isNull);
      expect(validateName('e\u0301' * 41), 'Maksimal 40 karakter');
    });

    test('spasi di tepi dan spasi berurutan dirapikan', () {
      expect(normalizeName('  Budi    Santoso '), 'Budi Santoso');
      expect(validateName('  ${'a' * 40}  '), isNull);
    });

    test('nama sekarang yang tidak diganti tidak dinilai ulang', () {
      expect(validateName('Budi 😀', current: 'Budi 😀'), isNull);
      expect(validateName('Budi 😎', current: 'Budi 😀'), 'Nama tidak boleh berisi emoji');
    });
  });

  group('sanitizeGoogleName', () {
    test('nama biasa tidak berubah', () {
      expect(sanitizeGoogleName('Budi Santoso', email: 'budi@gmail.com'), 'Budi Santoso');
      expect(sanitizeGoogleName('李明', email: 'li@gmail.com'), '李明');
    });

    test('emoji dibuang, spasi dirapikan', () {
      expect(sanitizeGoogleName('Budi 😀 Santoso 🇮🇩', email: 'budi@gmail.com'), 'Budi Santoso');
      expect(sanitizeGoogleName('👨‍👩‍👧 Keluarga Budi', email: 'budi@gmail.com'), 'Keluarga Budi');
    });

    test('dipotong 40 karakter', () {
      expect(sanitizeGoogleName('a' * 50, email: 'x@gmail.com'), 'a' * 40);
    });

    test('hanya emoji atau kosong: pakai bagian depan email', () {
      expect(sanitizeGoogleName('😀😀', email: 'budi.santoso@gmail.com'), 'budi santoso');
      expect(sanitizeGoogleName(null, email: 'rina_h@yahoo.co.id'), 'rina h');
      expect(sanitizeGoogleName('', email: 'ani@usu.ac.id'), 'ani');
    });

    test('email juga tidak berisi huruf: "Pengguna"', () {
      expect(sanitizeGoogleName('😀', email: '12345@gmail.com'), 'Pengguna');
      expect(sanitizeGoogleName(null), 'Pengguna');
    });
  });

  test('hasEmoji: © ® ™ dan simbol bukan piktograf boleh, piktograf lain ditolak', () {
    for (final s in ['©', '®', '™', '★', '&', '#', "'", '(', ')', '→', '1']) {
      expect(hasEmoji(s), isFalse, reason: s);
    }
    for (final s in ['😀', '❤️', '❤', '♥', '☺', '✌', '🇮🇩', '\u200D', '\uFE0F', '👍🏽', '⌚']) {
      expect(hasEmoji(s), isTrue, reason: s);
    }
  });

  group('usernameCandidates', () {
    const uid = 'AbC12xYz9QrStUvWxYz0123456';

    test('bagian depan email dulu, lalu dengan 4 dan 6 karakter uid', () {
      expect(usernameCandidates('budi@gmail.com', uid), ['budi', 'budi_abc1', 'budi_abc12x']);
    });

    test('dirapikan: huruf kecil, karakter tidak sah dibuang', () {
      expect(usernameCandidates('Budi.Santoso+trip@x.com', uid).first, 'budi.santosotrip');
      expect(usernameCandidates('rina-h@x.com', uid).first, 'rinah');
    });

    test('maksimal 20; base dipotong 15 (dengan 4 karakter uid) atau 13 (dengan 6)', () {
      final c = usernameCandidates('${'a' * 30}@x.com', uid);
      expect(c, ['a' * 20, '${'a' * 15}_abc1', '${'a' * 13}_abc12x']);
      expect(c.every((x) => x.length <= 20), isTrue);
    });

    test('base tidak sah: tanpa huruf, terlalu pendek, atau cadangan', () {
      expect(usernameCandidates('12345@x.com', uid), ['user_abc1', 'user_abc12x']);
      expect(usernameCandidates('...@x.com', uid), ['user_abc1', 'user_abc12x']);
      expect(usernameCandidates('ab@x.com', uid), ['ab_abc1', 'ab_abc12x']);
      expect(usernameCandidates('admin@x.com', uid), ['admin_abc1', 'admin_abc12x']);
      expect(usernameCandidates('', uid), ['user_abc1', 'user_abc12x']);
    });

    test('semua usulan lolos validateUsername', () {
      for (final e in ['budi@x', 'Ñandú@x', '李@x', '12@x', 'a.b_c@x', '😀@x']) {
        for (final c in usernameCandidates(e, uid)) {
          expect(validateUsername(c), isNull, reason: '$e -> $c');
        }
      }
    });

    test('usernameKey: tanpa @, huruf kecil', () {
      expect(usernameKey('@Budi_01'), 'budi_01');
      expect(usernameKey(' budi '), 'budi');
    });
  });

  group('UsernameInputFormatter', () {
    TextEditingValue type(String text) =>
        UsernameInputFormatter().formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));

    test('huruf besar jadi kecil, spasi di tepi dibuang', () {
      expect(type('Budi').text, 'budi');
      expect(type('  BUDI_01 ').text, 'budi_01');
      expect(type('  BUDI_01 ').selection.baseOffset, 'budi_01'.length);
    });

    test('karakter lain tidak diubah, validator yang menegur', () {
      expect(type('budi santoso').text, 'budi santoso');
      expect(type('budi-s').text, 'budi-s');
      expect(type('Ñandú').text, 'ñandú');
      expect(type('@budi').text, '@budi');
      expect(validateUsername(type('Budi Santoso').text), 'Pakai huruf kecil, angka, titik, atau garis bawah');
    });
  });
}
