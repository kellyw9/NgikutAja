import 'package:flutter/services.dart' show TextEditingValue, TextInputFormatter, TextRange, TextSelection;
import 'package:flutter/widgets.dart' show StringCharacters;

/// Aturan nama dan username akun. Satu sumber untuk register, edit profil, nama dari akun Google,
/// dan (nanti) klaim username unik di handles/{username}.

/// Username data contoh dan nama resmi yang dicadangkan (tanpa @, huruf kecil).
const reservedUsernames = {
  'bajoharian',
  'bandungjadul',
  'dindasaragi',
  'dodiginting',
  'jalanjalanmedan',
  'jogjahemat',
  'kevintbn',
  'putrihsb',
  'rinaharahap',
  'rutebaliutara',
  'sarilubis',
  'tobaslowtravel',
  'yohanapdd',
  'admin',
  'ngikutaja',
  'support',
};

const kMinUsername = 3;
const kMaxUsername = 20;
const kMaxName = 40;

final _usernameChars = RegExp(r'^[a-z0-9._]+$');
final _letter = RegExp(r'[a-z]');
final _anyLetter = RegExp(r'\p{L}', unicode: true);
final _spaces = RegExp(r'\s+');

/// Emoji: semua piktograf (Extended_Pictographic, termasuk ❤ ♥ ☺ ✌ walau tanpa VS16) kecuali © ® ™,
/// karakter yang tampil sebagai emoji secara bawaan (termasuk warna kulit), huruf bendera
/// (regional indicator), ZWJ (penyambung emoji gabungan), VS16 (pemaksa tampilan emoji), keycap,
/// dan karakter tag (bendera wilayah). Simbol bukan piktograf seperti ★ & # ' ( ) boleh dipakai.
// Analyzer tidak membaca \p{...} dengan unicode: true; polanya sah dan diuji di profile_rules_test.
final _emoji = RegExp(
  // ignore: valid_regexps
  r'[\p{Emoji_Presentation}\p{Regional_Indicator}\u{200D}\u{FE0F}\u{20E3}\u{E0020}-\u{E007F}]'
  r'|(?![©®™])\p{Extended_Pictographic}',
  unicode: true,
);

/// True kalau [s] berisi emoji (lihat [_emoji]).
bool hasEmoji(String s) => _emoji.hasMatch(s);

/// '@Budi' atau ' budi ' menjadi 'budi'. Huruf besar tidak diubah, supaya validator bisa menegurnya.
String normalizeUsername(String u) {
  final t = u.trim();
  return t.startsWith('@') ? t.substring(1) : t;
}

/// Error username, atau null kalau sah. Huruf kecil a-z, angka, titik, garis bawah; 3–20 karakter;
/// minimal 1 huruf; bukan username cadangan.
/// [current] = username akun sekarang: kalau tidak diganti, tidak dinilai ulang, supaya akun lama
/// dengan username format lama tetap bisa menyimpan bagian profil yang lain.
String? validateUsername(String u, {String? current}) {
  final t = normalizeUsername(u);
  if (current != null && t == normalizeUsername(current)) return null;
  if (t.isEmpty) return 'Isi username dulu';
  if (!_usernameChars.hasMatch(t)) return 'Pakai huruf kecil, angka, titik, atau garis bawah';
  if (t.length < kMinUsername) return 'Minimal $kMinUsername karakter';
  if (t.length > kMaxUsername) return 'Maksimal $kMaxUsername karakter';
  if (!_letter.hasMatch(t)) return 'Username harus berisi minimal 1 huruf';
  if (reservedUsernames.contains(t)) return 'Username ini tidak bisa dipakai';
  return null;
}

/// Kolom username: huruf besar langsung jadi huruf kecil dan spasi di tepi dibuang saat diketik.
/// Karakter lain tidak diubah diam-diam; validateUsername yang menegurnya.
class UsernameInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final lower = newValue.text.toLowerCase();
    final text = lower.trim();
    if (text == newValue.text) return newValue;
    final lead = lower.length - lower.trimLeft().length;
    int at(int offset) => offset < 0 ? offset : (offset - lead).clamp(0, text.length);
    return TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: at(newValue.selection.baseOffset), extentOffset: at(newValue.selection.extentOffset)),
      composing: TextRange.empty,
    );
  }
}

/// Kunci dokumen handles/{username}: '@Budi' menjadi 'budi'.
String usernameKey(String handle) => normalizeUsername(handle).toLowerCase();

/// Usulan username akun baru, urut dari yang paling disukai (murni, tanpa Firestore):
/// 1. bagian depan [email] yang dirapikan (huruf kecil, karakter tidak sah dibuang, maksimal 20),
///    kalau lolos [validateUsername];
/// 2. base (maksimal 15) + "_" + 4 karakter [uid] (huruf kecil);
/// 3. base (maksimal 13, supaya tetap 20) + "_" + 6 karakter uid.
/// Base tanpa huruf diganti "user", supaya usulan tetap berisi huruf. Pemanggil memakai yang
/// pertama yang belum dipakai akun lain.
List<String> usernameCandidates(String email, String uid) {
  var base = email.split('@').first.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._]'), '');
  if (base.length > kMaxUsername) base = base.substring(0, kMaxUsername);
  final id = uid.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final out = <String>[];
  void add(String c) {
    if (validateUsername(c) == null && !out.contains(c)) out.add(c);
  }

  add(base);
  for (final n in const [4, 6]) {
    final max = kMaxUsername - 1 - n;
    var short = base.length > max ? base.substring(0, max) : base;
    if (!_letter.hasMatch(short)) short = 'user';
    add('${short}_${id.substring(0, n < id.length ? n : id.length)}');
  }
  if (out.isEmpty) add('user_${id.substring(0, 6 < id.length ? 6 : id.length)}');
  return out;
}

/// Nama yang disimpan: tanpa spasi di awal dan akhir, spasi berurutan jadi satu.
String normalizeName(String n) => n.trim().replaceAll(_spaces, ' ');

/// Error nama, atau null kalau sah. 1–40 karakter (dihitung per huruf yang terlihat, jadi huruf
/// non-Latin dan huruf beraksen dihitung satu); minimal 1 huruf dari aksara apa pun; simbol boleh,
/// emoji tidak. [current] = nama akun sekarang: kalau tidak diganti, tidak dinilai ulang.
String? validateName(String n, {String? current}) {
  final t = normalizeName(n);
  if (current != null && t == normalizeName(current)) return null;
  if (t.isEmpty) return 'Isi nama dulu';
  if (t.characters.length > kMaxName) return 'Maksimal $kMaxName karakter';
  if (hasEmoji(t)) return 'Nama tidak boleh berisi emoji';
  if (!_anyLetter.hasMatch(t)) return 'Nama harus berisi minimal 1 huruf';
  return null;
}

/// Nama dari akun Google (displayName) yang aman disimpan: emoji dibuang dan dipotong 40 karakter.
/// Kalau sisanya tidak sah, pakai bagian depan [email] (titik, garis bawah, dan strip jadi spasi);
/// kalau itu juga tidak sah, "Pengguna".
String sanitizeGoogleName(String? raw, {String email = ''}) {
  String clip(String s) {
    final t = normalizeName(s);
    return t.characters.length > kMaxName ? t.characters.take(kMaxName).toString().trim() : t;
  }

  final name = clip((raw ?? '').replaceAll(_emoji, ''));
  if (validateName(name) == null) return name;
  final local = clip(email.split('@').first.replaceAll(RegExp(r'[._\-+]+'), ' '));
  if (validateName(local) == null) return local;
  return 'Pengguna';
}
