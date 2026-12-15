import 'package:flutter/foundation.dart';

/// Foto profil dan tanda "akun dihapus" satu akun, dari profiles/{uid}.
@immutable
class ProfileInfo {
  const ProfileInfo({this.photo, this.deleted = false});

  /// Profil yang dibaca dari dokumen profiles/{uid}. Foto hanya alamat https (Cloudinary).
  factory ProfileInfo.fromMap(Map<String, dynamic>? m) {
    final photo = m?['photo'];
    return ProfileInfo(photo: photo is String && photo.startsWith('https://') ? photo : null, deleted: m?['deleted'] == true);
  }

  final String? photo;

  /// Akun ini sudah dihapus pemiliknya (profil tetap ada sebagai tanda, tanpa username).
  final bool deleted;
}

/// Direktori profil publik per uid untuk semua avatar (profil, komentar, chat, anggota trip, dll.).
/// Daftar teman, komentar, dan anggota trip hanya menyimpan nama dan username; foto dan tanda
/// dihapus dibaca sekali per uid dari profiles/{uid} lewat [loader] (dipasang FriendService),
/// lalu disimpan selama aplikasi terbuka. Tanpa [loader] (tamu, tes) tidak ada yang dimuat.
class Profiles extends ChangeNotifier {
  Profiles._();

  static final Profiles instance = Profiles._();

  final Map<String, ProfileInfo> _known = {};
  final Set<String> _loading = {};

  Future<ProfileInfo?> Function(String uid)? loader;

  /// Data yang sudah diketahui untuk [uid]; yang belum dimuat dimuat di latar belakang (null dulu).
  ProfileInfo? of(String uid) {
    if (uid.isEmpty) return null;
    final k = _known[uid];
    if (k == null) _load(uid);
    return k;
  }

  /// Foto profil [uid], atau null (belum dimuat, tidak ada foto, atau akun dihapus).
  String? photoOf(String uid) => of(uid)?.photo;

  bool isDeleted(String uid) => of(uid)?.deleted ?? false;

  /// Bertambah setiap kali tanda dihapus suatu akun berubah. AppState memantau angka ini (bukan setiap foto
  /// yang termuat) supaya semua tampilan yang menyembunyikan username akun dihapus ikut dibangun ulang.
  int get deletions => _deletions;
  int _deletions = 0;

  void _load(String uid) {
    final load = loader;
    if (load == null || !_loading.add(uid)) return;
    load(uid).then((info) {
      if (info != null) put(uid, info);
    }).catchError((Object e) {
      debugPrint('Profil $uid belum bisa dimuat: $e');
    }).whenComplete(() => _loading.remove(uid));
  }

  /// Simpan data terbaru (profil sendiri disimpan, profil dibaca server).
  void put(String uid, ProfileInfo info) {
    final old = _known[uid];
    _known[uid] = info;
    if ((old?.deleted ?? false) != info.deleted) _deletions++;
    if (old?.photo != info.photo || old?.deleted != info.deleted) notifyListeners();
  }

  /// Muat ulang [uid] dari server (mis. profil dibuka langsung).
  void refresh(String uid) {
    if (uid.isEmpty) return;
    _loading.remove(uid);
    _load(uid);
  }

  /// Ganti akun / tes: lupakan semuanya.
  void clear() {
    if (_known.values.any((p) => p.deleted)) _deletions++;
    _known.clear();
    _loading.clear();
    loader = null;
    notifyListeners();
  }
}

/// Akun [uid] sudah dihapus pemiliknya (tanda di profiles/{uid}, lihat [Profiles.isDeleted]).
bool accountDeleted(String uid) => Profiles.instance.isDeleted(uid);

/// Username yang boleh ditampilkan untuk akun [uid]: kosong kalau akun itu sudah dihapus. Salinan username
/// lama (di itinerary, trip, daftar pengikut, dll.) tidak ditampilkan, karena username itu bisa sudah
/// dipakai akun baru dan keduanya tidak boleh tertukar.
String shownHandle(String uid, String handle) => accountDeleted(uid) ? '' : handle;

/// Label singkat akun (mis. "oleh ..."): username kalau boleh tampil, selain itu nama.
String handleOrName(String uid, String handle, String name) {
  final h = shownHandle(uid, handle);
  return h.isEmpty ? name : h;
}

/// "username, teks lain" tanpa username yang kosong: `joinHandle('', '3 itinerary')` = '3 itinerary'.
String joinHandle(String handle, String rest) => handle.isEmpty ? rest : (rest.isEmpty ? handle : '$handle, $rest');
