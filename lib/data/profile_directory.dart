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
    _known.clear();
    _loading.clear();
    loader = null;
    notifyListeners();
  }
}
