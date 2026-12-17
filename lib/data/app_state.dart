import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/format.dart';
import 'models.dart';
import 'itinerary_repository.dart';
import 'places.dart';
import 'profile_directory.dart';
import 'seed.dart';
import 'services.dart';


/// Gagal menyimpan karena perangkat offline (simulasi panggilan ke server).
/// Akun Firebase yang belum boleh masuk ke beranda (lihat [AppState.gate]).
enum AccountGateKind {
  /// Akun Auth baru (mis. masuk Google pertama kali) yang belum mendaftar di NgikutAja.
  unregistered,

  /// Penghapusan akun sudah dimulai tapi belum selesai.
  deleting,

  /// Data akun hilang sebagian (profil dan username terhapus, akun Auth masih ada).
  broken,
}

/// Foto belum bisa diunggah (offline atau Cloudinary belum diatur di backend).
class PhotoUploadException implements Exception {
  const PhotoUploadException();

  @override
  String toString() => 'Foto belum bisa diunggah';
}

class OfflineException implements Exception {
  const OfflineException();
}

/// Data terlalu besar untuk satu dokumen Firestore (batas 1 MiB per itinerary, draft, atau trip).
/// Jumlah hari tidak dibatasi; yang membuat dokumen kebesaran biasanya foto dan tulisan panjang.
class DocumentTooLargeException implements Exception {
  const DocumentTooLargeException();

  /// Pesan untuk pengguna.
  static const message =
      'Ukurannya terlalu besar untuk disimpan (batas sekitar 1 MB per itinerary atau trip). Kurangi foto atau tulisan yang panjang, lalu coba lagi.';

  @override
  String toString() => message;
}

/// Trip bersama sudah diubah anggota lain sejak dimuat. Perubahan tidak disimpan
/// supaya tidak menimpa perubahan orang lain.
/// Batas anggota satu trip (pemilik + anggota + undangan yang menunggu). Rules memakai angka yang sama.
const maxTripMembers = 20;

/// Server menolak karena fiturnya belum aktif (rules belum terpasang).
class FeatureNotActiveException implements Exception {
  const FeatureNotActiveException();
  static const message = 'Fitur ini belum aktif.';
  @override
  String toString() => message;
}

/// "Serahkan ke anggota lalu keluar": kepemilikan sudah pindah, tapi keluar dari trip gagal ([cause]).
class HandOverLeaveException implements Exception {
  const HandOverLeaveException(this.cause);
  final Object cause;
  @override
  String toString() => 'Kepemilikan sudah dipindahkan, tapi belum bisa keluar dari trip.';
}

class TripConflictException implements Exception {
  const TripConflictException();

  @override
  String toString() => 'Trip ini baru saja diubah anggota lain.';
}

class CityInfo {
  const CityInfo(this.name, this.photo, this.match);
  final String name;
  final String photo;
  final bool Function(Itinerary) match;
}

/// State aplikasi di memori. Belum ada backend: semua data berasal dari [Seed],
/// lalu berubah sesuai aksi pengguna selama aplikasi berjalan.
/// Hasil [AppState.draftFromTrip]: tepat satu dari [draft], [own], atau [error] terisi.
class TripAdaptation {
  const TripAdaptation.draft(Itinerary this.draft, {this.plain = false, this.stale = false}) : own = null, error = null, differs = false;
  const TripAdaptation.own(Itinerary this.own, {this.differs = false}) : draft = null, plain = false, stale = false, error = null;
  const TripAdaptation.blocked(String this.error) : draft = null, own = null, plain = false, stale = false, differs = false;

  /// Draft (baru atau yang sudah ada dari trip yang sama) untuk dibuka di alur Create.
  final Itinerary? draft;

  /// True kalau [draft] draft biasa tanpa kredit, karena itinerary asal milik sendiri sudah dihapus.
  final bool plain;

  /// True kalau [draft] draft lama dan jadwal trip sudah berubah sejak jadwal draft diambil
  /// (atau draft lama tanpa sidik). Pengguna memilih lanjutkan atau buat ulang ([AppState.redoDraftFromTrip]).
  final bool stale;

  /// True kalau jadwal trip berbeda dari [own]. Pengguna memilih memakai jadwal trip
  /// ([AppState.takeTripSchedule] ke salinan ubah) atau mengubah itinerary asal apa adanya.
  final bool differs;

  /// Itinerary asal milik akun sendiri yang masih ada: cukup diubah, bukan diterbitkan ulang.
  final Itinerary? own;

  /// Alasan trip ini belum bisa diterbitkan.
  final String? error;
}

class AppState extends ChangeNotifier {
    AppState(this._prefs, {DateTime? now, bool watchNetwork = true, this.repo, bool? liveApis})
    : seed = Seed(now ?? DateTime.now()),
      _clockShift = now == null ? Duration.zero : now.difference(DateTime.now()),
      liveApis = liveApis ?? watchNetwork {
    me = seed.me;
    itineraries = [...seed.itineraries];
    for (final it in itineraries) {
      _socialBase[it.id] = (likes: it.likes, rating: it.rating, reviews: it.reviews ?? 0, views: it.views);
    }
    drafts = [...seed.drafts];
    trips = [...seed.trips];
    comments = {
      for (final e in seed.comments.entries) e.key: [...e.value],
    };
    transactions = [...seed.transactions];
    notifications = [...seed.notifications];
    friends = [...seed.friends];
    requestsIn = [...seed.friendRequests];
    stories = [...seed.stories];
    myFollowers = [...seed.followers];
    myFollowing = [...seed.followingPeople];
    following.addAll(myFollowing.map((p) => p.id));
    me
      ..followers = myFollowers.length
      ..following = myFollowing.length;
    chats = {
      for (final e in seed.chats.entries) e.key: [...e.value],
    };
    recentSearches = _prefs?.getStringList('recentSearches') ?? [...Seed.recentSearches];
    // Akun yang ketahuan sudah dihapus: semua tampilan menyembunyikan username dan tombol Ikuti/Teman-nya.
    _deletions = Profiles.instance.deletions;
    Profiles.instance.addListener(_onProfiles);
    onboarded = _prefs?.getBool('onboarded') ?? false;
    loggedIn = _prefs?.getBool('loggedIn') ?? false;
    guest = !loggedIn && (_prefs?.getBool('guest') ?? false);
    if (guest) _becomeGuest();
    interests = (_prefs?.getStringList('interests') ?? ['Kuliner', 'Budaya']).toSet();
    for (final key in settings.keys.toList()) {
      final v = _prefs?.getBool('setting_$key');
      if (v != null) settings[key] = v;
    }
    final saved = _prefs?.getString('accounts');
    if (saved != null) {
      _accounts.addAll((jsonDecode(saved) as Map).cast<String, String>());
    }
    if (watchNetwork) {
      // Plugin koneksi bisa tidak tersedia (tes, platform tertentu): anggap online.
      try {
        // Saat aplikasi di belakang (misalnya halaman pembayaran Midtrans sedang terbuka), Android
        // membatasi jaringan aplikasi ini, jadi cek koneksi bisa gagal palsu dan memunculkan banner
        // "Anda kembali online" saat kembali. Selama di belakang status tidak diubah; dicek ulang saat kembali.
        _life = AppLifecycleListener(
          onStateChange: (state) {
            _background = state != AppLifecycleState.resumed;
            if (!_background) Network.check().then(setOnline).catchError((_) {});
          },
        );
        _netSub = Network.watch().listen((v) {
          _gotNetEvent = true;
          if (!_background) setOnline(v);
        }, onError: (_) {});
        Network.check()
            .then((v) {
              if (!_gotNetEvent) setOnline(v); // event yang lebih baru tidak ditimpa hasil awal
            })
            .catchError((_) {});
        // Wi-Fi yang tersambung tapi internetnya putus (atau pulih) tidak selalu mengirim event,
        // jadi status divalidasi ulang berkala.
        _poll = Timer.periodic(const Duration(seconds: 6), (_) {
          if (_background) return;
          Network.check().then((v) => _background ? null : setOnline(v)).catchError((_) {});
        });
      } catch (_) {}
    }
  }

  /// Ubah status online dan beri tahu pendengar hanya kalau memang berubah.
  void setOnline(bool v) {
    if (v == online) return;
    online = v;
    debugPrint('[Network] ${v ? 'online' : 'offline'}');
    notifyListeners();
  }

  final SharedPreferences? _prefs;
  final ItineraryRepository? repo;

  /// Memakai layanan internet pihak ketiga (cari tempat, rute jalan, cuaca). Mati di tes otomatis,
  /// yang membuat AppState dengan watchNetwork: false, supaya tes tidak bergantung internet.
  final bool liveApis;
  final Seed seed;
  StreamSubscription<bool>? _netSub;
  Timer? _poll;
  AppLifecycleListener? _life;
  bool _background = false;
  bool _gotNetEvent = false;

  DateTime get today => seed.today;

  /// Jam berjalan: sama dengan jam HP, atau mulai dari tanggal tes kalau AppState dibuat dengan `now`.
  DateTime get clock => DateTime.now().add(_clockShift);
  final Duration _clockShift;
  bool online = true;

  // ---------------- akun ----------------
  late bool onboarded;
  late bool loggedIn;

  /// Tamu: melihat Explore, pencarian, dan detail itinerary tanpa akun.
  /// Fitur akun (adopt, like, komentar, trip, profil) tetap meminta login lewat requireLogin.
  late bool guest;

  void browseAsGuest() {
    guest = true;
    _prefs?.setBool('guest', true);
    _becomeGuest();
    _setLoggedIn(false);
  }

  /// Data contoh milik akun demo tidak boleh terlihat sebagai milik tamu.
  void _becomeGuest() {
    _uid = null;
    me = Creator(id: 'tamu', name: 'Tamu', handle: '', tint: 0, bio: '', followers: 0, following: 0);
    _clearPersonal();
  }
  late Set<String> interests;

  /// Akun demo: dinda.saragi@gmail.com / ngikutaja. Akun baru dari Register ikut tersimpan di perangkat.
  final Map<String, String> _accounts = {'dinda.saragi@gmail.com': 'ngikutaja'};

  void finishOnboarding(Set<String> picked) {
    onboarded = true;
    interests = picked;
    _prefs?.setBool('onboarded', true);
    _prefs?.setStringList('interests', picked.toList());
    notifyListeners();
  }

  void finishIntro() {
    onboarded = true;
    _prefs?.setBool('onboarded', true);
    notifyListeners();
  }

  /// Disambungkan ke Firestore setelah login, supaya minat ikut pindah ke HP lain.
  void Function(Set<String> picked)? onInterestsChanged;

  void setInterests(Set<String> picked) {
    applyInterests(picked);
    onInterestsChanged?.call(picked);
  }

  /// Minat dari profil di server: disimpan di HP tanpa dikirim balik.
  void applyInterests(Set<String> picked) {
    interests = picked;
    _prefs?.setStringList('interests', picked.toList());
    notifyListeners();
  }

  bool emailRegistered(String email) => _accounts.containsKey(email.trim().toLowerCase());

  Future<bool> login(String email, String password) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final ok = _accounts[email.trim().toLowerCase()] == password;
    if (ok) _setLoggedIn(true);
    return ok;
  }

  Future<void> register(String name, String email, String password) async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    _accounts[email.trim().toLowerCase()] = password;
    _prefs?.setString('accounts', jsonEncode(_accounts));
    me.name = name.trim();
    _setLoggedIn(true);
  }

  void resetPassword(String email, String password) {
    _accounts[email.trim().toLowerCase()] = password;
    _prefs?.setString('accounts', jsonEncode(_accounts));
  }

  void logout() => _setLoggedIn(false);

  /// Dipanggil setelah login lewat Firebase (mis. Google) berhasil.
  /// Dipanggil setelah login lewat Firebase berhasil.
  void signInExternal({String? uid, String? name, String? handle, String? bio, Set<String>? interests, String? photo}) {
    if (guest) {
      guest = false;
      _prefs?.setBool('guest', false);
    }
    if (uid != null && uid != _uid) _resetForUser(uid);
    if (uid != null && gate?.uid == uid) gate = null;
    if (name != null && name.trim().isNotEmpty) me.name = name.trim();
    if (handle != null && handle.isNotEmpty) me.handle = handle;
    if (bio != null) me.bio = bio;
    if (photo != null && photo.startsWith('https://')) {
      me.photo = photo;
      Profiles.instance.put(me.id, ProfileInfo(photo: photo));
    }
    if (interests != null && interests.isNotEmpty) {
      this.interests = interests;
      _prefs?.setStringList('interests', interests.toList());
    }
    _setLoggedIn(true);
  }

  String? _uid;
  String? get uid => _uid;

  /// Layanan milik akun [uid] boleh menulis ke server: akun itu masih masuk dan bukan tamu.
  /// Hook layanan tetap terpasang setelah keluar akun (lalu jadi tamu), jadi setiap tulisan dicek di sini dulu.
  /// [_uid] null = akun contoh di memori (tes), yang tidak membedakan uid.
  bool writesAs(String uid) => uid.isNotEmpty && loggedIn && !guest && !closing && (_uid ?? uid) == uid;

  /// Akun ini sedang dihapus (lihat AccountDeletion): layanan berhenti menulis atas namanya, supaya
  /// dokumen yang sedang dibersihkan (mis. users/{uid}) tidak dibuat ulang oleh tulisan lain.
  bool closing = false;

  /// Akun Firebase yang belum boleh masuk ke beranda: belum terdaftar, sedang dihapus, atau setengah
  /// terhapus. Diisi saat login (lihat account_gate.dart); AuthWrapper lalu menampilkan AccountGatePage.
  ({String uid, AccountGateKind kind})? gate;

  void setGate(String uid, AccountGateKind kind) {
    gate = (uid: uid, kind: kind);
    notifyListeners();
  }

  void clearGate() {
    if (gate == null) return;
    gate = null;
    notifyListeners();
  }

  /// Akun ini harus memilih username baru: username lamanya sudah diklaim akun lain, tidak sah menurut
  /// aturan baru, atau termasuk cadangan. Diisi UserService.claimOnLogin; halaman Pilih username menyusul.
  bool needsHandle = false;

  /// Hanya untuk akun yang sedang masuk (hasil klaim akun sebelumnya diabaikan).
  void setNeedsHandle(String uid, bool v) {
    if (uid != _uid || needsHandle == v) return;
    needsHandle = v;
    notifyListeners();
  }

  Future<void> Function()? onRefreshFeed;

  /// Ambil satu itinerary dari server. Null kalau dokumennya sudah dihapus.
  Future<Itinerary?> Function(String id)? onFetchItinerary;

  /// Diisi DataService: pengikut atau yang diikuti akun lain (terbaru dulu, maksimal 100).
  Future<({List<Person> people, bool more})> Function(String uid, {required bool followers})? onLoadPeople;

  /// Diisi DataService: bio dan angka pengikut/mengikuti satu akun.
  Future<({String bio, int followers, int following})> Function(String uid)? onLoadProfile;

  /// Diisi DataService: unggah foto/video baru lalu simpan isi itinerary yang diubah pembuatnya.
  /// Melempar kalau gagal.
  Future<void> Function(Itinerary copy)? onUpdateItinerary;

  /// Salinan itinerary yang sedang diubah (mode ubah). Bukan draft dan bukan objek di feed; ikut diproses
  /// unggahan foto/video supaya alamatnya terisi sebelum disimpan. Dikosongkan saat alur ubah selesai.
  Itinerary? editing;

  /// Waktu isi itinerary terakhir diubah di HP ini (per id). Hasil [refreshItinerary] yang mulai sebelum
  /// waktu ini dibuang, supaya hasil edit tidak tertimpa versi lama.
  final Map<String, DateTime> _editedAt = {};

  /// Tambahkan itinerary dari server yang belum ada di memori.
  void addPublished(String uid, List<Itinerary> list) {
    if (uid != (_uid ?? '')) return;
    final known = itineraries.map((x) => x.id).toSet();
    final fresh = list.where((x) => !known.contains(x.id)).toList();
    if (fresh.isEmpty) return;
    itineraries.insertAll(0, fresh);
    _remoteIds.addAll(fresh.map((x) => x.id));
    notifyListeners();
  }

  /// Draft dan trip yang tersimpan di Firestore. Yang sudah ada di memori tidak ditimpa.
  void applyStored(String uid, {required List<Itinerary> drafts, required List<Trip> trips}) {
    if (uid != _uid) return;
    final draftIds = this.drafts.map((x) => x.id).toSet();
    final tripIds = this.trips.map((x) => x.id).toSet();
    this.drafts = [...this.drafts, ...drafts.where((x) => !draftIds.contains(x.id))];
    this.trips = [...this.trips, ...trips.where((x) => !tripIds.contains(x.id))];
    notifyListeners();
  }

  final Set<String> _remoteIds = {};
  List<Person> myFollowers = [];
  List<Person> myFollowing = [];
  void Function(Itinerary it)? onPublished;

  /// Video itinerary yang sudah dipublish baru selesai diunggah: alamat video dan sampulnya perlu ditulis ke server.
  void Function(Itinerary it)? onVideoUploaded;
  void Function(Creator c, bool on)? onFollowChanged;
  void Function(String itineraryId, bool on)? onWishChanged;
  void Function(Transaction tx)? onPaymentChanged;
  void Function(Itinerary it, bool sample)? onAdopted;

  /// Angka adopsi bawaan itinerary contoh, sebelum ditambah adopsi dari pengguna.
  final Map<String, int> _sampleBase = {};

  /// Perbarui angka adopsi itinerary yang dipublish pengguna.
  void syncAdopted(Map<String, int> counts) {
    for (final it in itineraries.where((x) => _remoteIds.contains(x.id))) {
      it.adopted = counts[it.id] ?? it.adopted;
    }
    notifyListeners();
  }

  /// Itinerary contoh: angka bawaan + jumlah adopsi yang tersimpan di Firestore.
  void syncSampleAdopted(Map<String, int> extra) {
    for (final it in itineraries.where((x) => !_remoteIds.contains(x.id))) {
      it.adopted = _sampleBase.putIfAbsent(it.id, () => it.adopted) + (extra[it.id] ?? 0);
    }
    notifyListeners();
  }

  /// Ganti data contoh (Dinda Saragi) dengan akun kosong milik [uid].
  void _resetForUser(String uid) {
    _uid = uid;
    needsHandle = false;
    closing = false;
    me = Creator(id: uid, name: 'Pengguna', handle: '@user${uid.substring(0, 5)}', tint: 0, bio: '', followers: 0, following: 0);
    itineraries.removeWhere((x) => _remoteIds.contains(x.id) || x.creator == seed.me);
    _remoteIds.clear();
    _clearPersonal();
  }

  void _clearPersonal() {
    drafts = [];
    trips = [];
    wishlist.clear();
    following.clear();
    liked.clear();
    unlocked.clear();
    transactions = [];
    notifications = [];
    incomingInvites = [];
    tripInvites.clear();
    _answering.clear();
    myFollowers = [];
    myFollowing = [];
    friends = [];
    requestsIn = [];
    requestsOut.clear();
    chats = {};
    activity = [];
    tripNotices = [];
    stories = [];
    lastChats.clear();
    seenBy.clear();
    presence.clear();
    for (final t in _typing.values) {
      t.cancel();
    }
    _typing.clear();
    phone = null;
    _userReviews.clear();
    _viewed.clear();
    comments = {
      for (final e in seed.comments.entries) e.key: [...e.value],
    };
  }

  /// Isi data akun ini dari Firestore. Bagian yang null (gagal dimuat) dibiarkan apa adanya.
  void applyRemote(
    String uid, {
    List<Itinerary>? posted,
    List<Person>? followers,
    List<Person>? following,
    Set<String>? wishlist,
    List<Transaction>? bought,
    Set<String>? unlocked,
  }) {
    if (uid != _uid) return; // sudah ganti akun saat data masih dimuat
    if (unlocked != null) {
      this.unlocked
        ..clear()
        ..addAll(unlocked);
    }
    if (posted != null) {
      final ids = posted.map((x) => x.id).toSet();
      itineraries.removeWhere((x) => _remoteIds.contains(x.id) || ids.contains(x.id));
      _remoteIds
        ..clear()
        ..addAll(ids);
      itineraries.insertAll(0, posted);
    }
    if (followers != null) {
      myFollowers = followers;
      me.followers = followers.length;
    }
    if (following != null) {
      myFollowing = following;
      me.following = following.length;
      this.following
        ..clear()
        ..addAll(following.map((p) => p.id));
    }
    if (wishlist != null) {
      this.wishlist
        ..clear()
        ..addAll(wishlist);
    }
    if (bought != null) transactions = bought;
    notifyListeners();
  }

  void _setLoggedIn(bool v) {
    loggedIn = v;
    _prefs?.setBool('loggedIn', v);
    notifyListeners();
  }

  // ---------------- profil ----------------
  late Creator me;

  /// Disambungkan FriendService: profil publik (nama, username) ikut diperbarui untuk pencarian teman.
  void Function(Creator me)? onProfileChanged;

  void updateProfile({required String name, required String username, required String bio}) {
    me
      ..name = name.trim()
      ..handle = '@${username.trim()}'
      ..bio = bio.trim();
    onProfileChanged?.call(me);
    notifyListeners();
  }

  /// Diisi PhotoUploader: unggah foto pilihan pengguna (kunci `mem:`) ke Cloudinary. Null = gagal.
  Future<String?> Function(String key)? onUploadPhoto;

  /// Diisi saat login: simpan alamat foto profil di users/{uid} (null = foto dihapus).
  Future<void> Function(String? url)? onProfilePhotoChanged;

  /// Foto profil baru: foto dari galeri/kamera (`mem:`) diunggah dulu ke Cloudinary, lalu alamatnya
  /// disimpan di users/{uid} dan profiles/{uid} (lewat [onProfileChanged]), supaya foto tetap ada
  /// setelah aplikasi ditutup dan terlihat di HP lain. Null = hapus foto.
  /// Gagal diunggah: melempar [PhotoUploadException], foto lama tetap.
  /// Tanpa pengunggah (tes, akun contoh) foto hanya disimpan di memori seperti sebelumnya.
  Future<void> setProfilePhoto(String? photo) async {
    var url = photo;
    final upload = onUploadPhoto;
    if (photo != null && photo.startsWith('mem:') && upload != null) {
      url = await upload(photo);
      if (url == null) throw const PhotoUploadException();
    }
    me.photo = url;
    if (url == null || url.startsWith('https://')) {
      Profiles.instance.put(me.id, ProfileInfo(photo: url));
      await onProfilePhotoChanged?.call(url);
      onProfileChanged?.call(me);
    }
    notifyListeners();
  }

  bool usernameAvailable(String u) {
    final h = '@${u.trim().toLowerCase()}';
    if (h == me.handle.toLowerCase()) return true;
    return !seed.creators.values.any((c) => c.handle.toLowerCase() == h) && !seed.followers.any((p) => p.handle == h);
  }

  // ---------------- itinerary ----------------
  late List<Itinerary> itineraries;
  late List<Itinerary> drafts;

  Itinerary itinerary(String id) => itineraries.firstWhere((x) => x.id == id, orElse: () => drafts.firstWhere((x) => x.id == id));

  List<Itinerary> get published => itineraries.where((x) => !x.isDraft && x.creator != me).toList();
  List<Itinerary> get mine => itineraries.where((x) => x.creator == me).toList();

  List<Itinerary> byCreator(Creator c) => itineraries.where((x) => x.creator == c).toList();

  /// Trending: adopsi per hari sejak terbit, itinerary yang cocok dengan minat pengguna diberi bobot 1,5x.
  /// Itinerary punya minimal satu tag yang sama dengan minat pengguna.
  bool matchesInterest(Itinerary x) => x.tags.any(interests.contains);

  /// Itinerary yang cocok dengan minat pengguna dipindah ke paling atas.
  /// Urutan awal tetap dipakai di dalam masing-masing kelompok.
  List<Itinerary> byInterest(List<Itinerary> list) {
    final indexed = list.indexed.toList()
      ..sort((a, b) {
        final byMatch = (matchesInterest(b.$2) ? 1 : 0).compareTo(matchesInterest(a.$2) ? 1 : 0);
        return byMatch != 0 ? byMatch : a.$1.compareTo(b.$1);
      });
    return [for (final e in indexed) e.$2];
  }

  /// Trending: adopsi per hari sejak terbit. Itinerary yang cocok dengan minat pengguna ditaruh di atas.
  List<Itinerary> trending() {
    final list = [...published];
    double score(Itinerary x) {
      final age = today.difference(x.publishedAt).inDays.clamp(1, 3650);
      return x.adopted / age;
    }

    list.sort((a, b) => score(b).compareTo(score(a)));
    return byInterest(list);
  }
  
  List<Itinerary> latest() => [...itineraries.where((x) => !x.isDraft)]..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));

  List<Itinerary> fromFollowing() => latest().where((x) => following.contains(x.creator.id)).toList();

    // Satu creator harus satu objek yang sama (kode lain membandingkan dengan ==).
  final Map<String, Creator> _creatorCache = {};

  Creator _creatorFor(String id, Map<String, dynamic> data) {
    if (id == me.id) return me;
    return _creatorCache.putIfAbsent(
      id,
      () =>
          seed.creators[id] ??
          Creator(
            id: id,
            name: (data['name'] ?? 'Pengguna') as String,
            handle: (data['handle'] ?? '@pengguna') as String,
            tint: (data['tint'] as num?)?.toInt() ?? 0,
            bio: (data['bio'] ?? '') as String,
            followers: (data['followers'] as num?)?.toInt() ?? 0,
            following: (data['following'] as num?)?.toInt() ?? 0,
            photo: data['photo'] as String?,
          ),
    );
  }

  /// Ambil feed. Urutan sumber: Firebase tim (onRefreshFeed, dipasang DataService setelah login),
  /// lalu [repo], lalu data contoh.
  Future<void> loadFeed() async {
    final refresh = onRefreshFeed;
    if (refresh != null) return refresh();
    final r = repo;
    if (r == null) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      return;
    }
    try {
      final remote = await r.fetchPublished(_creatorFor).timeout(const Duration(seconds: 10));
      final ids = remote.map((x) => x.id).toSet();
      final localOnly = itineraries.where((x) => x.id.startsWith('draft-') && !ids.contains(x.id));
      itineraries = [...remote, ...localOnly];
      notifyListeners();
    } catch (e) {
      if (itineraries.isEmpty) rethrow;
    }
  }

  /// Segarkan satu itinerary. False hanya kalau dokumennya benar-benar sudah tidak ada.
  /// Sumber: Firebase tim (onFetchItinerary, dipasang DataService setelah login), lalu [repo].
  Future<bool> refreshItinerary(Itinerary it) async {
    final fetch = onFetchItinerary;
    final r = repo;
    // Id berawalan draft- tetap dipakai setelah terbit; yang dilewati hanya yang belum ada di server.
    if ((it.id.startsWith('draft-') && !isRemote(it)) || (fetch == null && r == null)) return true;
    // Itinerary contoh tidak ada di koleksi 'itineraries', jadi jangan dianggap sudah dihapus.
    if (fetch != null && !isRemote(it)) return true;
    final started = DateTime.now();
    try {
      final fresh = await (fetch != null ? fetch(it.id) : r!.fetchOne(it.id, _creatorFor)).timeout(const Duration(seconds: 8));
      if (fresh == null) {
        itineraries.remove(it);
        notifyListeners();
        return false;
      }
      // Itinerary ini baru diubah di HP ini setelah pembaruan dimulai: hasilnya versi lama, buang.
      final edited = _editedAt[it.id];
      if (edited != null && !edited.isBefore(started)) return true;
      // Rating dan jumlah ulasan tidak ditimpa: angkanya dihitung SocialService dari ratingSum/ratingCount.
      it
        ..price = fresh.price
        ..lockedStops = fresh.lockedStops
        ..estimateSeed = fresh.estimateSeed
        ..placesSeed = fresh.placesSeed
        ..title = fresh.title
        ..desc = fresh.desc
        ..days = fresh.days
        ..plan = fresh.plan
        ..dayTitles = fresh.dayTitles
        ..city = fresh.city
        ..region = fresh.region
        ..tags = fresh.tags
        ..lodging = fresh.lodging
        ..updatedAt = fresh.updatedAt;
      // Sampul milik sendiri yang masih diunggah (`mem:`) jangan ditimpa versi server.
      if (!(it.cover?.startsWith('mem:') ?? false)) it.cover = fresh.cover;
      // Video milik sendiri yang masih diunggah (`vid:`) jangan ditimpa versi server yang belum punya video.
      if (!(it.video?.startsWith('vid:') ?? false)) it.video = fresh.video;
      it.music = fresh.music;
      notifyListeners();
    } catch (_) {}
    return true;
  }

  /// Itinerary per id: dari memori dulu, lalu server (onFetchItinerary) atau [repo].
  /// Null kalau dokumennya sudah tidak ada (atau tidak ada sumber untuk mencarinya).
  /// Melempar kalau belum bisa dicek, misalnya offline dan belum ada di cache.
  Future<Itinerary?> itineraryById(String id) async {
    final known = itineraries.where((x) => x.id == id).firstOrNull;
    if (known != null) return known;
    final fetch = onFetchItinerary;
    final r = repo;
    if (fetch == null && r == null) return null;
    return (fetch != null ? fetch(id) : r!.fetchOne(id, _creatorFor)).timeout(const Duration(seconds: 8));
  }

  /// Isi [Trip.from] yang belum ketemu (itinerary asal di luar 100 teratas feed) dari server,
  /// di latar belakang, lewat [Trip.origin] atau [Trip.fromId] (trip lama). Pemuatan trip tidak
  /// menunggu ini, dan kegagalan diabaikan (trip tetap tampil, dari snapshot kalau ada).
  void resolveTripSources() {
    for (final t in trips.where((t) => t.from == null)) {
      final id = t.origin?.itineraryId ?? t.fromId;
      if (id == null) continue;
      itineraryById(id).then((it) {
        if (it == null || t.from != null || !trips.contains(t)) return;
        t.from = it;
        notifyListeners();
      }, onError: (Object e) => debugPrint('Itinerary asal $id belum bisa dimuat: $e'));
    }
  }

  static final cities = <CityInfo>[
    CityInfo('Medan', 'masjidraya', (x) => x.city == 'Medan'),
    CityInfo('Danau Toba', 'holbung', (x) => x.city == 'Samosir' || x.title.contains('Toba')),
    CityInfo('Yogyakarta', 'tamansari', (x) => x.city == 'Yogyakarta'),
    CityInfo('Bali', 'lovina', (x) => x.region.contains('Bali')),
    CityInfo('Labuan Bajo', 'labuanbajo', (x) => x.city == 'Labuan Bajo'),
    CityInfo('Lombok', 'lombok', (x) => x.region.contains('Lombok')),
  ];

  int cityCount(CityInfo c) => itineraries.where((x) => !x.isDraft && c.match(x)).length;

  // ---------------- wishlist, follow, like ----------------
  final Set<String> wishlist = {'toba', 'bali', 'bajo'};
  final Set<String> following = {};
  final Set<String> liked = {};

  bool toggleWish(String id) {
    final on = !wishlist.contains(id);
    on ? wishlist.add(id) : wishlist.remove(id);
    onWishChanged?.call(id, on);
    notifyListeners();
    return on;
  }

  void restoreWish(String id) {
    wishlist.add(id);
    onWishChanged?.call(id, true);
    notifyListeners();
  }

  bool isFollowing(Creator c) => following.contains(c.id);

  void toggleFollow(Creator c) {
    if (c.id == me.id) return;
    final on = !following.contains(c.id);
    // Akun yang sudah dihapus tidak bisa diikuti lagi (berhenti mengikuti tetap boleh).
    if (on && Profiles.instance.isDeleted(c.id)) return;
    if (on) {
      following.add(c.id);
      if (c.followers >= 0) c.followers++;
      me.following++;
      myFollowing = [...myFollowing, Person(c.name, c.handle, c.tint, c.id)];
    } else {
      following.remove(c.id);
      if (c.followers > 0) c.followers--;
      me.following--;
      myFollowing = myFollowing.where((p) => p.id != c.id).toList();
    }
    onFollowChanged?.call(c, on);
    notifyListeners();
  }

  /// Profil yang angkanya belum diketahui (-1, mis. dibuka dari pencarian atau notifikasi):
  /// lengkapi bio dan angka pengikut/mengikuti di latar belakang. Gagal = tampilan tetap.
  Future<void> completeProfile(Creator c) async {
    final load = onLoadProfile;
    if (load == null || c.followers >= 0 || c.id == me.id || seed.creators.containsKey(c.id)) return;
    try {
      final r = await load(c.id);
      if (r.bio.isNotEmpty) c.bio = r.bio;
      c
        ..followers = r.followers
        ..following = r.following;
      notifyListeners();
    } catch (e) {
      debugPrint('Profil ${c.id} belum bisa dimuat: $e');
    }
  }

  // ---------------- sosial: like, dilihat, komentar, ulasan ----------------
  // Disimpan ke server oleh SocialService lewat hook di bawah. Tanpa login (atau di tes),
  // semua tetap berjalan di memori.
  void Function(Itinerary it, bool on)? onLikeChanged;
  void Function(Itinerary it, bool countView)? onItineraryOpened;
  void Function(Itinerary it, Comment c)? onCommentAdded;
  void Function(Itinerary it, Comment c)? onCommentDeleted;
  void Function(Itinerary it, Comment c, bool on)? onCommentLiked;
  void Function(Itinerary it, Comment c)? onCommentEdited;
  void Function(Itinerary it, Review r, Review? old)? onReviewSaved;
  void Function(Itinerary it, Review old)? onReviewDeleted;

  /// Itinerary yang datanya ada di koleksi 'itineraries' (dipublish pengguna), bukan contoh bawaan.
  bool isRemote(Itinerary it) => _remoteIds.contains(it.id);

  /// Angka bawaan itinerary contoh. Aktivitas pengguna dari server ditambahkan di atasnya.
  final Map<String, ({int likes, double? rating, int reviews, int views})> _socialBase = {};

  void toggleLike(Itinerary it) {
    final on = !liked.contains(it.id);
    if (on) {
      liked.add(it.id);
      it.likes++;
    } else {
      liked.remove(it.id);
      if (it.likes > 0) it.likes--;
    }
    onLikeChanged?.call(it, on);
    notifyListeners();
  }

  /// Itinerary yang disukai akun ini, dari server.
  void applyLiked(String uid, Set<String> ids) {
    if (uid != _uid) return;
    liked
      ..clear()
      ..addAll(ids);
    notifyListeners();
  }

  /// Angka like, dilihat, dan rating dari server.
  /// [remote] = koleksi 'itineraries' (angka penuh), selain itu 'sampleStats' (tambahan untuk itinerary contoh).
  void syncSocialStats(Map<String, SocialStats> stats, {required bool remote}) {
    for (final it in itineraries.where((x) => _remoteIds.contains(x.id) == remote)) {
      final s = stats[it.id] ?? const SocialStats();
      final base = remote ? (likes: 0, rating: null, reviews: 0, views: 0) : (_socialBase[it.id] ?? (likes: 0, rating: null, reviews: 0, views: 0));
      it.likes = base.likes + s.likes;
      it.views = base.views + s.views;
      final n = base.reviews + s.ratingCount;
      it.reviews = n;
      it.rating = n == 0 ? null : ((base.rating ?? 0) * base.reviews + s.ratingSum) / n;
    }
    notifyListeners();
  }

  final Set<String> _viewed = {};

  /// Dipanggil saat halaman itinerary dibuka. Dilihat dihitung sekali per sesi,
  /// tidak termasuk creator-nya sendiri. Tidak memanggil notifyListeners (aman dipanggil dari initState).
  /// [view] false: hanya muat komentar dan ulasan (misalnya dari Trip Recap), tanpa menambah dilihat.
  void openItinerary(Itinerary it, {bool view = true}) {
    final countView = view && it.creator.id != me.id && _viewed.add(it.id);
    if (countView) it.views++;
    onItineraryOpened?.call(it, countView);
  }

  late Map<String, List<Comment>> comments;

  /// Ulasan yang ditulis pengguna (dari server atau baru ditulis), terbaru di atas.
  final Map<String, List<Review>> _userReviews = {};

  List<Review> reviewsOf(Itinerary it) => [...?_userReviews[it.id], if (it.id == 'medan') ...seed.reviews];

  Review? myReview(Itinerary it) => _userReviews[it.id]?.where((r) => r.uid == me.id).firstOrNull;

  /// Sebaran bintang. Null kalau rinciannya tidak diketahui (itinerary contoh tanpa data sebaran).
  Map<int, int>? ratingDistOf(Itinerary it) {
    final users = _userReviews[it.id] ?? const <Review>[];
    final Map<int, int> base;
    if (it.id == 'medan') {
      base = Seed.ratingDist;
    } else if ((_socialBase[it.id]?.reviews ?? 0) > 0 || users.isEmpty) {
      return null;
    } else {
      base = const {5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    }
    return {for (final e in base.entries) e.key: e.value + users.where((r) => r.stars == e.key).length};
  }

  /// Ulasan dari server untuk satu itinerary (menggantikan yang ada di memori).
  void applyReviews(String itineraryId, List<Review> list) {
    _userReviews[itineraryId] = [...list]..sort((a, b) => (b.createdAt ?? today).compareTo(a.createdAt ?? today));
    notifyListeners();
  }

  /// Boleh menulis ulasan kalau sudah menjalankan trip yang diadopsi dari itinerary ini
  /// (status Berjalan atau Selesai). Creator tidak bisa mengulas itinerary miliknya.
  ReviewAccess reviewAccess(Itinerary it) {
    if (!loggedIn) return const ReviewAccess(reason: 'Masuk dulu untuk menulis ulasan.');
    if (it.creator.id == me.id) return const ReviewAccess(reason: 'Ini itinerary milikmu sendiri.');
    final done = trips.where((t) => (t.origin?.itineraryId ?? t.fromId ?? t.from?.id) == it.id && const {TripStatus.berjalan, TripStatus.selesai}.contains(statusOf(t))).toList();
    if (done.isEmpty) {
      return const ReviewAccess(reason: 'Ulasan bisa ditulis setelah kamu menjalankan trip dari itinerary ini.');
    }
    // Pilih trip dengan check-in terbanyak supaya label Terverifikasi tidak terlewat.
    done.sort((a, b) => b.visited().compareTo(a.visited()));
    final t = done.first;
    return ReviewAccess(trip: t, visited: t.visited(), places: t.places());
  }

  /// Tulis atau ubah ulasan milik akun ini (satu ulasan per itinerary).
  void saveReview(Itinerary it, int stars, String text) {
    final access = reviewAccess(it);
    if (!access.allowed) return;
    final old = myReview(it);
    final r = Review(
      uid: me.id,
      name: me.name,
      tint: me.tint,
      stars: stars.clamp(1, 5),
      text: text.trim(),
      date: monthYear(access.trip!.start ?? today),
      verified: access.verified,
      createdAt: DateTime.now(),
      tripId: access.trip!.id,
    );
    _userReviews.putIfAbsent(it.id, () => [])
      ..removeWhere((x) => x.uid == me.id)
      ..insert(0, r);
    _applyRatingChange(it, add: r.stars, remove: old?.stars, countDelta: old == null ? 1 : 0);
    onReviewSaved?.call(it, r, old);
    notifyListeners();
  }

  void deleteReview(Itinerary it) {
    final old = myReview(it);
    if (old == null) return;
    _userReviews[it.id]?.remove(old);
    _applyRatingChange(it, remove: old.stars, countDelta: -1);
    onReviewDeleted?.call(it, old);
    notifyListeners();
  }

  /// Perbarui rata-rata di layar langsung; angka dari server menyusul lewat syncSocialStats.
  void _applyRatingChange(Itinerary it, {int add = 0, int? remove, required int countDelta}) {
    final n = it.reviews ?? 0;
    final sum = (it.rating ?? 0) * n + add - (remove ?? 0);
    final next = n + countDelta;
    it.reviews = next;
    it.rating = next <= 0 ? null : sum / next;
  }

  List<Comment> commentsOf(Itinerary it) => comments[it.id] ?? const [];

  void addComment(Itinerary it, String text, {String? replyTo}) {
    final now = DateTime.now();
    final c = Comment(
      id: 'c${now.microsecondsSinceEpoch}_${me.id}',
      uid: me.id,
      name: me.name,
      tint: me.tint,
      time: 'Baru saja',
      text: text.trim(),
      creator: it.creator.id == me.id,
      replyTo: replyTo,
      createdAt: now,
    );
    comments.putIfAbsent(it.id, () => []).add(c);
    onCommentAdded?.call(it, c);
    notifyListeners();
  }

  bool isMine(Comment c) => c.uid != null && c.uid == me.id;

  /// Suka atau batal suka satu komentar.
  void toggleCommentLike(Itinerary it, Comment c) {
    final on = !c.likedBy.contains(me.id);
    on ? c.likedBy.add(me.id) : c.likedBy.remove(me.id);
    onCommentLiked?.call(it, c, on);
    notifyListeners();
  }

  /// Ubah isi komentar sendiri.
  void editComment(Itinerary it, Comment c, String text) {
    final t = text.trim();
    if (!isMine(c) || t.isEmpty || t == c.text) return;
    c
      ..text = t
      ..edited = true;
    onCommentEdited?.call(it, c);
    notifyListeners();
  }

  void deleteComment(Itinerary it, Comment c) {
    if (!isMine(c)) return;
    comments[it.id]?.remove(c);
    onCommentDeleted?.call(it, c);
    notifyListeners();
  }

  /// Komentar dari server untuk satu itinerary. Komentar contoh bawaan tetap di atas.
  void applyComments(String itineraryId, List<Comment> list) {
    comments[itineraryId] = [...?seed.comments[itineraryId], ...list];
    notifyListeners();
  }

  // ---------------- pembelian tiket tempat wisata dan itinerary berbayar ----------------
  late List<Transaction> transactions;

  /// Itinerary berbayar yang sudah dibeli akun ini (users/{uid}/unlocked, ditulis backend pembayaran).
  final Set<String> unlocked = {};

  /// Jadwal lengkap boleh dibuka: gratis, milik sendiri, atau sudah dibeli.
  bool canOpen(Itinerary it) => !it.isPaid || it.creator.id == me.id || unlocked.contains(it.id);

  /// Pesanan pending untuk membeli akses [it] (selalu lewat Midtrans; akses dibuka backend).
  Transaction startItineraryPayment(Itinerary it) {
    final now = DateTime.now();
    final cover = it.cover;
    final tx = Transaction(
      id: Seed.trxId(now, (1000 + transactions.length * 37 % 9000).toString().padLeft(4, '0')),
      placeId: '',
      itineraryId: it.id,
      placeName: it.title,
      city: it.region,
      // Hanya alamat foto (bukan isi foto di HP) yang ikut tersimpan di pesanan.
      photo: cover != null && cover.startsWith('https://') ? cover : null,
      lines: [OrderLine(Offer('itinerary-${it.id}', 'Akses itinerary ${it.days} hari', it.price, 'akses'), 1)],
      date: now,
      method: 'Midtrans',
      status: TxStatus.pending,
      gateway: 'midtrans',
    );
    transactions.insert(0, tx);
    notifyListeners();
    return tx;
  }

  /// Buat pesanan baru berstatus pending (pembayaran simulasi).
  Transaction startPayment(Place p, List<OrderLine> lines, {required String method, DateTime? visitDate, Trip? trip, String gateway = 'simulasi'}) {
    final now = DateTime.now();
    final tx = Transaction(
      id: Seed.trxId(now, (1000 + transactions.length * 37 % 9000).toString().padLeft(4, '0')),
      placeId: p.id,
      placeName: p.name,
      city: p.city,
      photo: p.photo,
      lines: [for (final l in lines) if (l.qty > 0) l],
      visitDate: visitDate,
      tripId: trip?.id,
      date: now,
      method: method,
      status: TxStatus.pending,
      gateway: gateway,
    );
    transactions.insert(0, tx);
    onPaymentChanged?.call(tx);
    notifyListeners();
    return tx;
  }

  void completePayment(Transaction tx, {bool success = true}) {
    tx.status = success ? TxStatus.berhasil : TxStatus.gagal;
    onPaymentChanged?.call(tx);
    notifyListeners();
  }

  /// Midtrans: buat transaksi di server lalu kembalikan alamat halaman pembayarannya.
  /// Null kalau backend pembayaran belum diatur, dan aplikasi memakai simulasi.
  Future<String> Function(Transaction tx)? onStartGateway;

  /// Midtrans: pantau status pesanan yang diubah server (status, metode, alamat halaman bayar).
  Stream<(TxStatus, String, String?)> Function(Transaction tx)? onWatchPayment;

  bool get gatewayReady => onStartGateway != null && loggedIn;

  /// Terapkan status dari server. Tidak menulis balik ke Firestore (status Midtrans milik server).
  void applyPaymentUpdate(Transaction tx, TxStatus status, {String? method, String? payUrl}) {
    final changed = tx.status != status || (method != null && method != tx.method) || (payUrl != null && payUrl != tx.payUrl);
    if (!changed) return;
    tx.status = status;
    if (method != null) tx.method = method;
    if (payUrl != null) tx.payUrl = payUrl;
    // Itinerary terbeli: backend sudah membuka aksesnya, muat jadwal lengkap.
    final itId = tx.itineraryId;
    if (status == TxStatus.berhasil && itId != null && unlocked.add(itId)) {
      final it = itineraries.where((x) => x.id == itId).firstOrNull;
      if (it != null) refreshItinerary(it);
    }
    notifyListeners();
  }

  /// Pesanan berhasil untuk satu tempat, misalnya untuk ditunjukkan saat check-in.
  List<Transaction> paidAt(String placeId, {DateTime? on}) => transactions
      .where((t) => t.status == TxStatus.berhasil && t.placeId == placeId && (on == null || t.visitDate == null || sameDay(t.visitDate!, on)))
      .toList();

  /// Trip mendatang atau berjalan yang memuat tempat ini: (trip, indeks hari). Dipakai untuk mengisi tanggal kunjungan.
  (Trip, int)? tripVisit(String placeId) {
    for (final t in trips) {
      final s = statusOf(t);
      if (s != TripStatus.diadopsi && s != TripStatus.berjalan) continue;
      for (var d = 0; d < t.plan.length; d++) {
        if (t.plan[d].any((st) => placeForStop(st)?.id == placeId)) return (t, d);
      }
    }
    return null;
  }

  int get totalAdopt => mine.fold(0, (a, x) => a + x.adopted);
  int get totalViews => mine.fold(0, (a, x) => a + x.views);
  int get totalLikes => mine.fold(0, (a, x) => a + x.likes);
  int get totalReviews => mine.fold(0, (a, x) => a + (x.reviews ?? 0));

  /// Rata-rata semua ulasan untuk itinerary milik akun ini (berbobot jumlah ulasan). Null kalau belum ada ulasan.
  double? get averageRating {
    final n = totalReviews;
    return n == 0 ? null : mine.fold<double>(0, (a, x) => a + (x.rating ?? 0) * (x.reviews ?? 0)) / n;
  }

  // ---------------- teman dan chat ----------------
  // Pertemanan dua arah (perlu diterima), terpisah dari follow creator yang satu arah.
  // Disimpan ke Firestore oleh FriendService lewat hook di bawah. Tanpa login, semuanya di memori.
  late List<Person> friends;
  late List<FriendRequest> requestsIn;
  final Set<String> requestsOut = {};
  late Map<String, List<ChatMessage>> chats;

  /// Kirim, batalkan, dan jawab permintaan di server (FriendService). Hasil null = berhasil;
  /// selain itu alasan gagal untuk pengguna, dan keadaan di HP dikembalikan.
  Future<String?> Function(Person to)? onFriendRequest;
  Future<String?> Function(Person to)? onFriendRequestCanceled;
  Future<String?> Function(FriendRequest r, bool accept)? onFriendAnswered;
  void Function(Person p)? onUnfriend;
  void Function(Person to, ChatMessage m)? onMessageSent;

  /// Reaksi emoji (null = dihapus), hapus pesan (beserta pesan terakhir yang baru), mengetik,
  /// dan sudah dilihat. Dipasang FriendService; tanpa login semuanya hanya di memori.
  void Function(Person to, ChatMessage m, String? emoji)? onReact;
  void Function(Person to, ChatMessage m, ChatMessage? newLast)? onDeleteMessage;
  void Function(Person to, bool typing)? onTyping;
  void Function(String friendId)? onSeen;

  /// Unggah foto ('image') atau pesan suara ('audio') ke Cloudinary. Null = belum ada server foto.
  Future<String?> Function(Uint8List bytes, String kind)? onUploadMedia;

  /// "Tampilkan status aktif" diubah di Pengaturan.
  void Function(bool visible)? onActivityVisibility;

  /// Pesan dari server untuk satu percakapan. Dipasang FriendService setelah login.
  Stream<List<ChatMessage>> Function(String friendId)? onWatchChat;

  /// Cari akun dari username atau nama. Dipasang FriendService; tanpa login mencari di data contoh.
  Future<List<Person>> Function(String q)? onSearchPeople;

  /// Cari satu akun dari username persis (profiles.handleLower). Dipasang FriendService;
  /// tanpa login dicari di data contoh. Hasil null = username tidak terdaftar.
  Future<Person?> Function(String handle)? onFindByHandle;

  /// Cocokkan nomor HP dari kontak dengan akun NgikutAja. Null = belum tersambung ke server.
  Future<List<Person>> Function(List<String> phones)? onMatchContacts;

  bool isFriend(String id) => friends.any((p) => p.id == id);

  FriendState friendState(String id) {
    if (isFriend(id)) return FriendState.friend;
    if (requestsIn.any((r) => r.from.id == id)) return FriendState.incoming;
    if (requestsOut.contains(id)) return FriendState.sent;
    return FriendState.none;
  }

  /// Akun yang permintaannya sedang dikirim, dibatalkan, atau dijawab (tombol tidak dobel).
  final Set<String> _friendBusy = {};

  static const _friendOffline = 'Tidak ada koneksi. Coba lagi setelah tersambung.';

  /// Tambah teman. Kalau [to] sudah lebih dulu mengirim permintaan, permintaannya langsung diterima.
  /// Hasil: (berhasil, pesan untuk snack). Gagal di server: keadaan tombol dikembalikan.
  Future<(bool, String)> sendFriendRequest(Person to) async {
    if (to.id.isEmpty || to.id == me.id) return (false, 'Ini akunmu sendiri.');
    if (Profiles.instance.isDeleted(to.id)) return (false, 'Akun ini sudah dihapus.');
    final incoming = requestsIn.where((r) => r.from.id == to.id).firstOrNull;
    if (incoming != null) return answerFriend(incoming, accept: true);
    if (friendState(to.id) != FriendState.none || _friendBusy.contains(to.id)) return (true, 'Permintaan ke ${to.name} sudah terkirim.');
    final send = onFriendRequest;
    if (send != null && !online) return (false, _friendOffline);
    _friendBusy.add(to.id);
    requestsOut.add(to.id);
    notifyListeners();
    try {
      final err = send == null ? null : await send(to);
      if (err == null) return (true, 'Permintaan pertemanan dikirim ke ${to.name}.');
      requestsOut.remove(to.id);
      notifyListeners();
      return (false, 'Permintaan ke ${to.name} belum terkirim. $err');
    } finally {
      _friendBusy.remove(to.id);
    }
  }

  /// Batalkan permintaan yang belum dijawab. Hasil seperti [sendFriendRequest].
  Future<(bool, String)> cancelFriendRequest(Person to) async {
    if (!requestsOut.contains(to.id) || _friendBusy.contains(to.id)) return (true, 'Permintaan ke ${to.name} dibatalkan.');
    final cancel = onFriendRequestCanceled;
    if (cancel != null && !online) return (false, _friendOffline);
    _friendBusy.add(to.id);
    requestsOut.remove(to.id);
    notifyListeners();
    try {
      final err = cancel == null ? null : await cancel(to);
      if (err == null) return (true, 'Permintaan ke ${to.name} dibatalkan.');
      requestsOut.add(to.id);
      notifyListeners();
      return (false, 'Permintaan belum dibatalkan. $err');
    } finally {
      _friendBusy.remove(to.id);
    }
  }

  /// Terima atau tolak permintaan masuk. Hasil seperti [sendFriendRequest].
  Future<(bool, String)> answerFriend(FriendRequest r, {required bool accept}) async {
    final id = r.from.id;
    if (_friendBusy.contains(id) || !requestsIn.contains(r)) return (true, '');
    final answer = onFriendAnswered;
    if (answer != null && !online) return (false, _friendOffline);
    _friendBusy.add(id);
    final wasFriend = isFriend(id);
    requestsIn.remove(r);
    if (accept && !wasFriend) friends = [...friends, r.from];
    notifyListeners();
    try {
      final err = answer == null ? null : await answer(r, accept);
      if (err == null) {
        // Permintaan dua arah: permintaan dari akun ini ke orang yang sama tidak perlu lagi.
        if (accept) requestsOut.remove(id);
        notifyListeners();
        return (true, accept ? 'Kamu dan ${r.from.name} sekarang berteman.' : 'Permintaan dari ${r.from.name} ditolak.');
      }
      if (!requestsIn.any((x) => x.from.id == id)) requestsIn = [...requestsIn, r]..sort((a, b) => b.at.compareTo(a.at));
      if (accept && !wasFriend) friends = friends.where((p) => p.id != id).toList();
      notifyListeners();
      return (false, accept ? 'Permintaan ${r.from.name} belum diterima. $err' : 'Permintaan ${r.from.name} belum ditolak. $err');
    } finally {
      _friendBusy.remove(id);
    }
  }

  void unfriend(Person p) {
    friends = friends.where((x) => x.id != p.id).toList();
    chats.remove(p.id);
    onUnfriend?.call(p);
    notifyListeners();
  }

  /// Kirim pesan teks. Hanya ke teman.
  ChatMessage? sendMessage(Person to, String text, {ChatReply? reply}) {
    final t = text.trim();
    if (t.isEmpty) return null;
    return _send(to, (id, now) => ChatMessage(id: id, from: me.id, text: t, at: now, reply: reply));
  }

  /// Kirim foto (kunci `mem:`). Diunggah dulu, baru pesannya tersimpan.
  ChatMessage? sendPhoto(Person to, String key, {ChatReply? reply}) =>
      _send(to, (id, now) => ChatMessage(id: id, from: me.id, text: '', at: now, photo: key, reply: reply));

  /// Kirim pesan suara (path file rekaman) sepanjang [seconds] detik.
  ChatMessage? sendVoice(Person to, String path, int seconds, {ChatReply? reply}) =>
      _send(to, (id, now) => ChatMessage(id: id, from: me.id, text: '', at: now, audio: path, duration: seconds, reply: reply));

  /// Bagikan itinerary ke beberapa teman sekaligus, masing-masing sebagai kartu di chat,
  /// diikuti [note] kalau diisi. Mengembalikan jumlah teman yang dikirimi.
  int shareItinerary(Itinerary it, List<Person> to, {String note = ''}) {
    final card = SharedItinerary(id: it.id, title: it.title, city: it.city, days: it.days, handle: shownHandle(it.creator.id, it.creator.handle), cover: it.cover);
    var n = 0;
    for (final p in to) {
      if (_send(p, (id, now) => ChatMessage(id: id, from: me.id, text: '', at: now, itinerary: card)) == null) continue;
      n++;
      if (note.trim().isNotEmpty) sendMessage(p, note);
    }
    return n;
  }

  ChatMessage? _send(Person to, ChatMessage Function(String id, DateTime now) make) {
    if (!isFriend(to.id)) return null;
    final now = DateTime.now();
    final m = make('c${now.microsecondsSinceEpoch}', now);
    // Tanpa server pesan langsung dianggap terkirim; dengan server menunggu konfirmasi.
    if (onMessageSent != null) m.state = SendState.sending;
    chats.putIfAbsent(to.id, () => []).add(m);
    onMessageSent?.call(to, m);
    notifyListeners();
    return m;
  }

  /// Kirim ulang pesan yang gagal.
  void resend(Person to, ChatMessage m) {
    if (m.state != SendState.failed) return;
    m.state = SendState.sending;
    onMessageSent?.call(to, m);
    notifyListeners();
  }

  /// Hasil pengiriman dari server (berhasil atau gagal).
  void markSendState(String friendId, String id, SendState state) {
    final m = chats[friendId]?.where((x) => x.id == id).firstOrNull;
    if (m == null || m.state == state) return;
    m.state = state;
    notifyListeners();
  }

  /// Beri atau ganti reaksi; memilih emoji yang sama lagi menghapusnya.
  void react(Person to, ChatMessage m, String emoji) {
    final next = m.reactions[me.id] == emoji ? null : emoji;
    if (next == null) {
      m.reactions.remove(me.id);
    } else {
      m.reactions[me.id] = next;
    }
    onReact?.call(to, m, next);
    notifyListeners();
  }

  /// Hapus pesan sendiri untuk kedua orang.
  void deleteMessage(Person to, ChatMessage m) {
    if (m.from != me.id) return;
    final list = chats[to.id];
    if (list == null || !list.remove(m)) return;
    if (lastChats[to.id]?.id == m.id || lastChats[to.id]?.text == m.summary) lastChats.remove(to.id);
    onDeleteMessage?.call(to, m, list.lastOrNull);
    notifyListeners();
  }

  /// Beri tahu teman bahwa akun ini sedang mengetik (atau berhenti).
  void setTyping(Person to, bool typing) => onTyping?.call(to, typing);

  /// Teman yang sedang mengetik. Tanpa pembaruan selama 6 detik dianggap berhenti (misalnya
  /// aplikasinya ditutup); dihitung dengan timer di HP ini, jadi beda jam HP tidak berpengaruh.
  final Map<String, Timer> _typing = {};

  bool isTyping(String id) => _typing.containsKey(id);

  /// Teman mengetik (diperbarui setiap beberapa detik selama mengetik) atau berhenti.
  void applyTyping(String friendId, bool typing) {
    _typing.remove(friendId)?.cancel();
    if (typing) {
      _typing[friendId] = Timer(const Duration(seconds: 6), () {
        _typing.remove(friendId);
        notifyListeners();
      });
    }
    notifyListeners();
  }

  /// Kapan teman terakhir membuka chat dengan akun ini (dari server).
  final Map<String, DateTime> seenBy = {};

  /// Status pesan milik sendiri: "Mengirim...", "Gagal terkirim", "Dilihat", atau "Terkirim".
  String? sendStatus(String friendId, ChatMessage m) {
    if (m.from != me.id) return null;
    if (m.state == SendState.sending) return 'Mengirim...';
    if (m.state == SendState.failed) return 'Gagal terkirim';
    final seen = seenBy[friendId];
    return seen != null && !seen.isBefore(m.at) ? 'Dilihat' : 'Terkirim';
  }

  /// Status aktif teman dari server.
  final Map<String, Presence> presence = {};

  void applyPresence(String friendId, Presence? p) {
    if (p == null) {
      presence.remove(friendId);
    } else {
      presence[friendId] = p;
    }
    notifyListeners();
  }

  /// Sedang membuka aplikasi: tanda online diperbarui tiap menit, dianggap usang setelah 3 menit.
  bool isOnline(String id) {
    final p = presence[id];
    return p != null && p.online && p.at != null && DateTime.now().difference(p.at!) < const Duration(minutes: 3);
  }

  /// "Aktif sekarang", "Aktif 5 menit yang lalu", dan seterusnya. Null kalau tidak diketahui.
  String? activeText(String id, DateTime now) {
    if (isOnline(id)) return 'Aktif sekarang';
    final at = presence[id]?.at;
    if (at == null) return null;
    final d = now.difference(at);
    if (d.inMinutes < 1) return 'Aktif baru saja';
    if (d.inMinutes < 60) return 'Aktif ${d.inMinutes} menit yang lalu';
    if (d.inHours < 24) return 'Aktif ${d.inHours} jam yang lalu';
    if (d.inDays < 7) return 'Aktif ${d.inDays} hari yang lalu';
    return 'Aktif ${at.day} ${monthsShort[at.month - 1]}';
  }

  List<ChatMessage> chatWith(String id) => chats[id] ?? const [];

  /// Teman yang chatnya sedang terbuka di layar. Push pesan dari teman ini tidak ditampilkan lagi.
  String? openChatWith;

  /// Pesan terakhir per teman dari ringkasan di dokumen pertemanan (server). Dipakai kotak masuk
  /// sebelum percakapannya dibuka.
  final Map<String, ChatMessage> lastChats = {};

  /// Kapan chat dengan setiap teman terakhir dibuka di HP ini (untuk tanda belum dibaca).
  late final Map<String, DateTime> chatReadAt = {
    for (final e in ((jsonDecode(_prefs?.getString('chatReadAt') ?? '{}') as Map?) ?? const {}).entries)
      if (e.value is int) '${e.key}': DateTime.fromMillisecondsSinceEpoch(e.value as int),
  };

  /// Pesan terakhir dengan teman: yang terbaru antara isi percakapan di memori dan ringkasan server.
  ChatMessage? lastMessageWith(String id) {
    final local = chats[id]?.lastOrNull;
    final remote = lastChats[id];
    if (local == null || remote == null) return local ?? remote;
    return remote.at.isAfter(local.at) ? remote : local;
  }

  /// Pesan terakhir dari teman ini belum dibaca: datang setelah chatnya terakhir dibuka.
  bool isUnread(String id) {
    final m = lastMessageWith(id);
    if (m == null || m.from == me.id) return false;
    final read = chatReadAt[id];
    return read == null || m.at.isAfter(read);
  }

  int get unreadChats => friends.where((p) => isUnread(p.id)).length;

  void markChatRead(String id) {
    chatReadAt[id] = DateTime.now();
    onSeen?.call(id);
    _prefs?.setString('chatReadAt', jsonEncode({for (final e in chatReadAt.entries) e.key: e.value.millisecondsSinceEpoch}));
    notifyListeners();
  }

  /// Ringkasan pesan terakhir dari server.
  void applyLastChats(String uid, Map<String, ChatMessage> last) {
    if (uid != _uid) return;
    lastChats
      ..clear()
      ..addAll(last);
    notifyListeners();
  }

  /// Teman diurutkan dari percakapan terbaru. Teman tanpa pesan di bawah, urut nama.
  List<Person> get friendsByChat {
    DateTime? last(Person p) => lastMessageWith(p.id)?.at;
    return [...friends]..sort((a, b) {
      final la = last(a), lb = last(b);
      if (la != null && lb != null) return lb.compareTo(la);
      if (la != null) return -1;
      if (lb != null) return 1;
      return a.name.compareTo(b.name);
    });
  }

  /// Pesan dari server (menggantikan yang ada di memori untuk percakapan itu). Kalau chatnya
  /// sedang terbuka, pesan yang datang langsung dianggap sudah dibaca.
  void applyChat(String friendId, List<ChatMessage> list) {
    // Pesan yang masih diunggah atau gagal belum ada di server: tetap ditampilkan di bawah.
    final local = (chats[friendId] ?? const <ChatMessage>[]).where((m) => m.state != SendState.sent && !list.any((x) => x.id == m.id));
    chats[friendId] = [...list, ...local]..sort((a, b) => a.at.compareTo(b.at));
    if (openChatWith == friendId) markChatRead(friendId);
    notifyListeners();
  }

  /// Teman dan permintaan dari server. Bagian yang null dibiarkan.
  void applyFriends(String uid, {List<Person>? friends, List<FriendRequest>? incoming, Set<String>? outgoing}) {
    if (uid != _uid) return;
    if (friends != null) this.friends = friends;
    if (incoming != null) requestsIn = incoming;
    if (outgoing != null) {
      requestsOut
        ..clear()
        ..addAll(outgoing);
    }
    // Permintaan lama dari/ke orang yang sudah berteman tidak ditampilkan (dibersihkan FriendService).
    final ids = {for (final p in this.friends) p.id};
    if (requestsIn.any((r) => ids.contains(r.from.id))) requestsIn = requestsIn.where((r) => !ids.contains(r.from.id)).toList();
    requestsOut.removeAll(ids);
    notifyListeners();
  }

  /// Pencarian akun di data contoh (tanpa server): username atau nama.
  List<Person> searchLocal(String q) {
    final t = q.trim().toLowerCase().replaceFirst('@', '');
    if (t.isEmpty) return const [];
    final people = <String, Person>{
      for (final p in seed.followers) p.id: p,
      for (final c in seed.creators.values) c.id: Person(c.name, c.handle, c.tint, c.id),
    };
    return people.values.where((p) => p.id != me.id && (p.handle.toLowerCase().contains(t) || p.name.toLowerCase().contains(t))).toList();
  }

  Future<List<Person>> searchPeople(String q) {
    final remote = onSearchPeople;
    return remote != null ? remote(q) : Future.value(searchLocal(q));
  }

  /// Nomor HP untuk dicocokkan dengan kontak teman. Disimpan oleh FriendService (tidak tampil di profil).
  String? phone;
  void Function(String? phone)? onPhoneChanged;

  /// Nomor dari server, tanpa dikirim balik.
  void applyPhone(String uid, String? v) {
    if (uid != _uid) return;
    phone = v;
    notifyListeners();
  }

  void setPhone(String? v) {
    final t = v?.trim();
    phone = t == null || t.isEmpty ? null : t;
    onPhoneChanged?.call(phone);
    notifyListeners();
  }

  // ---------------- trip ----------------
  late List<Trip> trips;

  TripStatus statusOf(Trip t) => t.statusOn(today);

  List<Trip> tripsWith(TripStatus s) => trips.where((t) => statusOf(t) == s).toList();

  Trip? get runningTrip => trips.where((t) => statusOf(t) == TripStatus.berjalan).firstOrNull;

  /// Hari ke berapa trip berjalan (0 = Hari 1).
  int currentDay(Trip t) => t.start == null ? 0 : today.difference(t.start!).inDays.clamp(0, t.days - 1);

  int daysUntil(Trip t) => t.start == null ? 0 : t.start!.difference(today).inDays;

  String? countdown(Trip t) {
    final n = daysUntil(t);
    if (statusOf(t) != TripStatus.diadopsi) return null;
    return n == 1 ? 'Berangkat besok' : 'Berangkat $n hari lagi';
  }

  Future<Trip> adopt(
    Itinerary it,
    DateTime start, {
    required bool remindDayBefore,
    required bool remindEach,
    required int offset,
    required bool offline,
  }) async {
    // Itinerary berbayar hanya bisa diadopsi lengkap, setelah dibeli (lihat startAdopt).
    if (!canOpen(it) || it.locked) throw StateError('Itinerary berbayar ini belum dibeli atau jadwal lengkapnya belum termuat.');
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (!online) throw const OfflineException();
    final t = Trip(
      id: 'trip-${DateTime.now().microsecondsSinceEpoch}',
      title: it.title,
      city: it.city,
      region: it.region,
      start: start,
      cover: it.cover,
      from: it,
      fromId: it.id,
      origin: TripOrigin.of(it, at: DateTime.now(), days: it.plan.length >= it.days ? it.plan.length : it.days),
      dayTitles: [...it.dayTitles],
      plan: it.plan.length >= it.days ? copyPlan(it.plan) : [...copyPlan(it.plan), for (var i = it.plan.length; i < it.days; i++) <Stop>[]],
      ownerId: _uid,
      members: [Member(name: me.name, handle: me.handle, role: MemberRole.owner, tint: me.tint, uid: _uid)],
      remindDayBefore: remindDayBefore,
      remindEach: remindEach,
      remindOffset: offset,
      offline: offline,
      syncedAt: offline ? fromMinutes(DateTime.now().hour * 60 + DateTime.now().minute) : null,
    );
    trips.insert(0, t);
    it.adopted++;
    onAdopted?.call(it, !_remoteIds.contains(it.id));
    notifyListeners();
    return t;
  }

  /// Simpan jadwal hasil Customize. Gagal kalau offline (perubahan tetap di layar).
  /// Trip bersama menunggu server: kalau sudah diubah anggota lain, jadwal dikembalikan
  /// dan [TripConflictException] dilempar (perubahan di layar Customize tetap ada).
  Future<void> saveTripPlan(Trip t, List<List<Stop>> plan, List<String> titles) async {
    if (!canEdit(t)) throw StateError(viewOnlyText);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!online) throw const OfflineException();
    final oldPlan = t.plan, oldTitles = t.dayTitles;
    t.plan = plan;
    t.dayTitles = titles;
    // Terlalu besar untuk satu dokumen: jangan dianggap tersimpan (simpan otomatis juga akan gagal).
    if (onTripTooLarge?.call(t) ?? false) {
      t.plan = oldPlan;
      t.dayTitles = oldTitles;
      throw const DocumentTooLargeException();
    }
    final now = onSaveTripNow;
    if (now != null && isShared(t)) {
      try {
        await now(t);
      } catch (_) {
        t.plan = oldPlan;
        t.dayTitles = oldTitles;
        rethrow;
      }
    }
    notifyListeners();
  }

  // ---------------- trip bersama (Shared Trip) ----------------
  /// Diisi TripStore: tulis trip bersama sekarang juga dan tunggu hasil server.
  /// Melempar [TripConflictException] kalau trip sudah diubah anggota lain.
  Future<void> Function(Trip t)? onSaveTripNow;

  /// Diisi TripStore: muat ulang satu trip dari server (isi [Trip] diganti di tempat).
  /// [discardLocal]: isi lokal yang belum terkirim boleh dibuang (pengguna memintanya).
  Future<void> Function(Trip t, {bool discardLocal})? onReloadTrip;

  /// Diisi TripStore: true kalau isi [Trip] sudah melebihi batas ukuran satu dokumen Firestore.
  bool Function(Trip t)? onTripTooLarge;

  /// Diisi TripStore: muat satu trip dari server ke Trip Saya (mis. setelah menerima undangan).
  Future<void> Function(String tripId)? onFetchTrip;

  /// Diisi TripStore: keluar dari trip di server. Ditolak rules: [FeatureNotActiveException].
  Future<void> Function(Trip t)? onLeaveTrip;

  /// Keluar dari trip milik orang lain (editor atau viewer). Berhasil: trip hilang dari Trip Saya;
  /// salinan offline dan pengingatnya ikut hilang karena keduanya dibuat dari daftar trip.
  /// Pemilik tidak bisa keluar. Offline atau ditolak: melempar error, trip tetap ada.
  Future<void> leaveTrip(Trip t) async {
    if (isOwner(t)) throw StateError('Pemilik tidak bisa keluar dari tripnya sendiri.');
    final leave = onLeaveTrip;
    if (leave != null) {
      if (!online) throw const OfflineException();
      await leave(t);
    }
    trips.remove(t);
    tripInvites.remove(t.id);
    notifyListeners();
  }

  /// Diisi TripStore: hapus trip milik akun ini di server (lihat TripStore.deleteTrip).
  Future<void> Function(Trip t)? onDeleteTrip;

  /// Pemilik menghapus [t] (trip bersama: untuk semua anggota). Trip bersama butuh koneksi dan menunggu
  /// server; trip pribadi langsung hilang (offline: penghapusannya diantre). Salinan offline dan pengingat
  /// ikut hilang karena keduanya dibuat dari daftar trip. Angka "diadopsi" di itinerary asal TIDAK berubah.
  /// Bukan pemilik: [StateError]. Offline (trip bersama) atau ditolak: melempar error, trip tetap ada.
  Future<void> deleteTrip(Trip t) async {
    if (!isOwner(t)) throw StateError('Hanya pemilik yang bisa menghapus trip.');
    final delete = onDeleteTrip;
    if (delete != null) {
      if (isShared(t) && !online) throw const OfflineException();
      await delete(t);
    }
    trips.remove(t);
    tripInvites.remove(t.id);
    notifyListeners();
  }

  /// Anggota lain (sudah bergabung) yang bisa menerima kepemilikan [t].
  List<Member> heirsOf(Trip t) => [for (final m in t.members) if (m.uid != null && m.uid != t.ownerId && m.uid != _uid) m];

  /// "Serahkan ke anggota lalu keluar": [m] jadi pemilik ([transferOwner]), lalu akun ini keluar ([leaveTrip]).
  /// Pindah pemilik gagal: tidak ada yang berubah. Keluar gagal setelah pindah berhasil: akun ini tetap
  /// anggota dengan akses "Bisa edit" dan error-nya dilempar sebagai [HandOverLeaveException].
  Future<void> handOverAndLeave(Trip t, Member m) async {
    await transferOwner(t, m);
    try {
      await leaveTrip(t);
    } catch (e) {
      throw HandOverLeaveException(e);
    }
  }

  /// Diisi TripStore: pindahkan kepemilikan [t] ke anggota [to] (uid) di server; pemilik lama jadi editor.
  /// Melempar [TripConflictException] kalau trip sudah berubah di server.
  Future<void> Function(Trip t, String to)? onTransferOwner;

  /// "Jadikan pemilik" (halaman Anggota): hanya pemilik, ke anggota yang sudah bergabung (punya UID).
  /// Berhasil: pemilik lama jadi editor. Offline atau ditolak: melempar error, tidak ada yang berubah.
  Future<void> transferOwner(Trip t, Member m) async {
    final to = m.uid;
    if (!isOwner(t) || to == null || to == _uid) throw StateError('Hanya pemilik yang bisa memindahkan kepemilikan.');
    final transfer = onTransferOwner;
    if (transfer != null) {
      if (!online) throw const OfflineException();
      await transfer(t, to);
    } else {
      moveOwner(t, from: t.ownerId ?? _uid ?? '', to: to);
    }
    notifyListeners();
  }

  /// Pindahkan pemilik di data [t] di HP: [to] jadi pemilik (anggota pertama), [from] jadi editor,
  /// atau dikeluarkan kalau [fromLeaves] (akun pemilik dihapus).
  static void moveOwner(Trip t, {required String from, required String to, bool fromLeaves = false}) {
    t.ownerId = to;
    final next = t.members.where((m) => m.uid == to).firstOrNull;
    if (next != null) next.role = MemberRole.owner;
    if (fromLeaves) {
      t.members.removeWhere((m) => m.uid == from);
    } else {
      // Pemilik lama bisa tersimpan tanpa UID (data lama): diberi UID-nya supaya tetap anggota, bukan anggota lama.
      t.members = [
        for (final m in t.members)
          m.uid == from || (m.uid == null && m.invitedUid == null && m.role == MemberRole.owner)
              ? Member(uid: from, name: m.name, handle: m.handle, role: MemberRole.editor, tint: m.tint, joined: m.joined)
              : m,
      ];
    }
    if (next != null) {
      t.members
        ..remove(next)
        ..insert(0, next);
    }
  }

  /// Diisi InviteService: anggota (punya UID) dikeluarkan pemilik; undangannya ikut dihapus.
  void Function(Trip t, Member m)? onMemberRemoved;

  /// Muat ulang trip ke versi terbaru di server. Tanpa Firebase tidak melakukan apa-apa.
  /// Tanpa [discardLocal], isi trip di HP yang belum terkirim ke server tidak ditimpa.
  Future<void> reloadTrip(Trip t, {bool discardLocal = false}) async {
    await onReloadTrip?.call(t, discardLocal: discardLocal);
    notifyListeners();
  }

  /// Peran akun ini di [t]. Trip lama/contoh tanpa pemilik dianggap milik sendiri.
  MemberRole roleOf(Trip t) {
    if (t.ownerId == null || t.ownerId == _uid) return MemberRole.owner;
    return t.members.where((m) => m.uid != null && m.uid == _uid).firstOrNull?.role ?? MemberRole.viewer;
  }

  bool isOwner(Trip t) => roleOf(t) == MemberRole.owner;

  /// Owner dan editor boleh mengubah isi trip; viewer hanya melihat.
  bool canEdit(Trip t) => roleOf(t) != MemberRole.viewer;

  /// Trip dengan lebih dari satu akun, atau milik orang lain.
  bool isShared(Trip t) => !isOwner(t) || t.members.where((m) => m.uid != null && m.uid != t.ownerId).isNotEmpty;

  void touch() => notifyListeners();

  /// Keterangan untuk viewer (Hanya lihat).
  static const viewOnlyText = 'Kamu hanya bisa melihat trip ini.';

  /// Ubah isi [t] lewat [change] (packing, jurnal, cerita, tandai lunas, edit pengeluaran, info trip, dll.).
  /// Viewer: tidak melakukan apa-apa dan mengembalikan false, supaya perubahan tidak hilang diam-diam
  /// (viewer tidak pernah menulis ke server) kalau ada tombol yang terlewat disembunyikan.
  bool updateTrip(Trip t, void Function() change) {
    if (!canEdit(t)) return false;
    change();
    notifyListeners();
    return true;
  }

  /// Disambungkan TripStore: simpan centang packing list akun ini (trips/{tripId}/packChecks/{uid}).
  void Function(Trip t)? onPackChecked;

  /// Centang atau batalkan [i] untuk akun ini saja. Semua anggota boleh, termasuk viewer: centang bukan isi
  /// trip, jadi tidak lewat [updateTrip] dan tidak mengubah dokumen trip maupun version-nya.
  void togglePacked(Trip t, PackItem i) {
    if (!t.packChecked.remove(i.id)) t.packChecked.add(i.id);
    // Pendengar dulu: trip yang baru dibuat di sesi ini masuk antrean tulis, lalu centangnya menunggu di belakangnya.
    notifyListeners();
    onPackChecked?.call(t);
  }

  void checkIn(Trip t, int day, int i) {
    if (!canEdit(t)) return;
    final now = DateTime.now();
    t.checkins['$day-$i'] = fromMinutes(now.hour * 60 + now.minute);
    notifyListeners();
  }

  /// Aktivitas berikutnya hari ini = yang pertama belum check-in.
  int? nextIndex(Trip t, int day) {
    for (var i = 0; i < t.plan[day].length; i++) {
      if (!t.isChecked(day, i)) return i;
    }
    return null;
  }

  // ---------------- split budget ----------------
  /// Diisi TripStore: tulis satu catatan split budget (trips/{tripId}/[collection]/[id]); [data] null = hapus.
  /// Tidak ditunggu: offline diantre SDK Firestore, isinya sudah ada di HP dan salinan offline.
  void Function(Trip t, String collection, String id, Map<String, dynamic>? data)? onSplitWrite;

  /// Diisi TripStore: tulis beberapa catatan split budget dalam SATU batch (semua atau tidak sama sekali),
  /// mis. "Hubungkan ke anggota". Setiap item: (koleksi, id, isi); isi null = hapus.
  void Function(Trip t, List<(String, String, Map<String, dynamic>?)> writes)? onSplitBatch;

  /// Diisi TripStore: pantau split budget satu trip selama layarnya terbuka. Mengembalikan fungsi berhenti.
  void Function() Function(Trip t)? onWatchSplit;

  /// Id akun ini di split budget (uid; mode demo: id profil).
  String get splitMe => _uid ?? me.id;

  int _splitSeq = 0;

  /// Id catatan baru, unik antar-HP (waktu + akun + urutan).
  String newSplitId(String prefix) =>
      '$prefix${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${splitMe.hashCode.toRadixString(36)}${(_splitSeq++).toRadixString(36)}';

  void _splitWrite(Trip t, String col, String id, Map<String, dynamic>? data) {
    onSplitWrite?.call(t, col, id, data);
    notifyListeners();
  }

  /// Pemilik dan editor mencatat, mengubah, dan menghapus pengeluaran dan peserta tambahan.
  bool canManageSplit(Trip t) => canEdit(t);

  /// Simpan pengeluaran baru atau yang diubah. Ditolak (false): viewer, isinya tidak valid, atau data lama
  /// yang belum dipindah (diubah setelah pemindahan selesai, supaya tidak tertimpa pemindahan).
  bool saveExpense(Trip t, SplitExpense e) {
    if (!canManageSplit(t) || e.legacy || validateExpense(e) != null) return false;
    e.createdBy ??= splitMe;
    e.createdAt ??= DateTime.now().millisecondsSinceEpoch;
    t.split.expenses[e.id] = e;
    _splitWrite(t, 'expenses', e.id, e.toMap());
    return true;
  }

  bool deleteExpense(Trip t, SplitExpense e) {
    if (!canManageSplit(t) || e.legacy) return false;
    t.split.expenses.remove(e.id);
    _splitWrite(t, 'expenses', e.id, null);
    return true;
  }

  /// Tambah atau ganti nama peserta tambahan. Null kalau ditolak.
  SplitGuest? saveGuest(Trip t, String name, {SplitGuest? edit}) {
    final n = name.trim();
    if (!canManageSplit(t) || n.isEmpty || n.length > 60) return null;
    final g = edit ?? SplitGuest(id: newSplitId('g'), name: n, createdBy: splitMe, createdAt: DateTime.now().millisecondsSinceEpoch);
    g.name = n;
    t.split.guests[g.id] = g;
    _splitWrite(t, 'guests', g.id, g.toMap());
    return g;
  }

  /// Hapus peserta tambahan. Pesan kesalahan kalau ditolak (masih disebut di catatan, atau viewer).
  String? deleteGuest(Trip t, SplitGuest g) {
    if (!canManageSplit(t)) return viewOnlyText;
    if (SplitBook.of(t).isUsed(g.id)) return '${g.name} masih tercatat di pengeluaran atau pelunasan.';
    t.split.guests.remove(g.id);
    _splitWrite(t, 'guests', g.id, null);
    return null;
  }

  Settlement _settlement(Trip t, String from, String to, int amount, SettleStatus status) {
    final book = SplitBook.of(t);
    final now = DateTime.now().millisecondsSinceEpoch;
    return Settlement(
      id: newSplitId('s'),
      from: from,
      to: to,
      amount: amount,
      at: now,
      status: status,
      createdBy: splitMe,
      decidedBy: status == SettleStatus.confirmed ? splitMe : null,
      decidedAt: status == SettleStatus.confirmed ? now : null,
      names: {from: book.person(from).name, to: book.person(to).name},
    );
  }

  /// [id] tidak bisa mengonfirmasi sendiri: peserta tambahan, atau bukan anggota trip lagi (keluar atau
  /// akunnya dihapus). Pelunasan dengannya dicatat dan dikonfirmasi pemilik/editor.
  bool _noConfirmer(Trip t, String id) => !SplitBook.of(t).person(id).canConfirm;

  /// Pemilik/editor boleh mencatat pelunasan [from] -> [to] langsung dikonfirmasi, KECUALI utangnya sendiri
  /// ke anggota trip (harus dikonfirmasi penerimanya atau pemilik/editor lain). Utang sendiri ke peserta
  /// tambahan atau ke orang yang sudah bukan anggota boleh (orang itu tidak bisa mengonfirmasi).
  /// Sama dengan selfConfirm di firestore.rules.
  bool canRecordSettlement(Trip t, String from, String to) => canManageSplit(t) && from != to && (from != splitMe || _noConfirmer(t, to));

  /// Pemilik/editor mencatat pelunasan (boleh sebagian): langsung dikonfirmasi. Lihat [canRecordSettlement].
  Settlement? recordSettlement(Trip t, String from, String to, int amount) {
    if (!canRecordSettlement(t, from, to) || amount <= 0) return null;
    final s = _settlement(t, from, to, amount, SettleStatus.confirmed);
    t.split.settlements[s.id] = s;
    _splitWrite(t, 'settlements', s.id, s.toMap());
    return s;
  }

  /// "Saya sudah transfer": yang berutang (peran apa pun, termasuk viewer) mencatat transfernya ke [to].
  /// Menunggu konfirmasi penerima (kalau punya akun) atau pemilik/editor.
  Settlement? claimTransfer(Trip t, String to, int amount) {
    final me = splitMe;
    final member = t.members.any((m) => m.uid == me) || isOwner(t);
    if (!member || amount <= 0 || to == me) return null;
    final s = _settlement(t, me, to, amount, SettleStatus.pending);
    t.split.settlements[s.id] = s;
    _splitWrite(t, 'settlements', s.id, s.toMap());
    return s;
  }

  /// Boleh mengonfirmasi atau menolak [s]: masih menunggu, dan akun ini penerimanya, atau pemilik/editor yang
  /// bukan si pengutang (kecuali utang ke peserta tambahan). Penerima peserta tambahan: hanya pemilik/editor.
  bool canDecide(Trip t, Settlement s) =>
      s.status == SettleStatus.pending && !s.legacy && (s.to == splitMe || canRecordSettlement(t, s.from, s.to));

  bool decideSettlement(Trip t, Settlement s, bool accept) {
    if (!canDecide(t, s)) return false;
    s
      ..status = accept ? SettleStatus.confirmed : SettleStatus.rejected
      ..decidedBy = splitMe
      ..decidedAt = DateTime.now().millisecondsSinceEpoch;
    _splitWrite(t, 'settlements', s.id, s.toMap());
    return true;
  }

  /// Anggota trip yang punya akun, untuk "Hubungkan ke anggota".
  List<Member> linkableMembers(Trip t) => [
    for (final m in t.members)
      if (m.uid != null && m.invitedUid == null) m,
  ];

  /// "Hubungkan ke anggota": peserta tambahan [g] ternyata anggota [uid]. Semua pengeluaran dan pelunasan
  /// atas nama [g] pindah ke [uid] (lihat [linkGuest]), lalu peserta tambahan itu dihapus; semuanya dalam satu
  /// batch. Hanya pemilik/editor. Mengembalikan pesan kesalahan, atau null kalau berhasil.
  String? linkGuestToMember(Trip t, SplitGuest g, String uid) {
    if (!t.split.guests.containsKey(g.id)) return canManageSplit(t) ? '${g.name} sudah tidak ada di peserta tambahan.' : viewOnlyText;
    return linkToMember(t, g.id, uid);
  }

  /// Bisa dihubungkan ke anggota: peserta tambahan, mantan anggota, atau akun dihapus (bukan anggota trip).
  static bool linkable(SplitPerson p) => p.kind != PersonKind.member;

  /// "Hubungkan ke anggota" untuk siapa pun yang bukan anggota trip: peserta tambahan [id], atau mantan
  /// anggota / akun dihapus (uid lama yang tidak ada lagi di memberIds, mis. akun dihapus lalu orangnya membuat
  /// akun baru dan diundang lagi). Semua catatan atas nama [id] pindah ke anggota [uid] dalam satu batch (lihat
  /// [linkGuest]); peserta tambahan ikut dihapus. Tidak pernah otomatis berdasarkan nama: pemilik/editor memilih
  /// dan mengonfirmasi. Mengembalikan pesan kesalahan, atau null kalau berhasil.
  String? linkToMember(Trip t, String id, String uid) {
    if (!canManageSplit(t)) return viewOnlyText;
    final m = linkableMembers(t).where((m) => m.uid == uid).firstOrNull;
    if (m == null || uid == id) return 'Pilih anggota trip yang punya akun.';
    final guest = t.split.guests[id];
    final book = SplitBook.of(t);
    final p = book.people[id];
    if (p == null || !linkable(p)) return 'Hanya peserta tambahan, mantan anggota, atau akun dihapus yang bisa dihubungkan.';
    // Data lama yang belum dipindah tidak bisa ditulis ulang (masih di dokumen trip).
    if (hasLegacyToMove(t)) return 'Catatan lama split budget trip ini belum selesai dipindah. Coba lagi saat online.';
    final link = linkGuest(t.split, id, uid, m.name, by: splitMe, memberIds: {for (final x in t.members) ?x.uid});
    for (final e in link.expenses) {
      t.split.expenses[e.id] = e;
    }
    for (final s in link.settlements) {
      t.split.settlements[s.id] = s;
    }
    link.removedSettlements.forEach(t.split.settlements.remove);
    if (guest != null) t.split.guests.remove(id);
    final writes = <(String, String, Map<String, dynamic>?)>[
      for (final e in link.expenses) ('expenses', e.id, e.toMap()),
      for (final s in link.settlements) ('settlements', s.id, s.toMap()),
      for (final sid in link.removedSettlements) ('settlements', sid, null),
      if (guest != null) ('guests', id, null),
    ];
    final batch = onSplitBatch;
    if (batch != null) {
      batch(t, writes);
    } else {
      for (final (col, id, data) in writes) {
        onSplitWrite?.call(t, col, id, data);
      }
    }
    notifyListeners();
    return null;
  }

  /// Hapus catatan pelunasan (salah catat). Hanya pemilik/editor.
  bool deleteSettlement(Trip t, Settlement s) {
    if (!canManageSplit(t) || s.legacy) return false;
    t.split.settlements.remove(s.id);
    _splitWrite(t, 'settlements', s.id, null);
    return true;
  }

  void addPhoto(Trip t, TripPhoto p) {
    if (!canEdit(t)) return;
    t.photos.add(p);
    notifyListeners();
  }

  /// Periksa calon anggota trip sebelum diundang (sementara, sampai alur undangan Shared Trip Tahap 3).
  /// Hasil (akun, null) kalau boleh diundang, atau (null, pesan error) kalau ditolak.
  Future<(Person?, String?)> checkInvitee(Trip t, String input) async {
    final v = input.trim();
    if (v.contains('@') && !v.startsWith('@')) return (null, 'Undang pakai username, misalnya @budi.');
    final name = v.replaceFirst('@', '').trim();
    if (name.length < 2) return (null, 'Isi username anggota, misalnya @budi.');
    final h = '@$name';
    final lower = h.toLowerCase();
    if (lower == me.handle.toLowerCase()) return (null, 'Ini akunmu sendiri.');
    if (t.members.any((m) => m.handle.toLowerCase() == lower)) return (null, '$h sudah ada di trip ini.');
    Person? p;
    try {
      final remote = onFindByHandle;
      if (remote != null && !online) throw const OfflineException();
      p = remote != null
          ? await remote(h).timeout(const Duration(seconds: 15))
          : searchLocal(name).where((x) => x.handle.toLowerCase() == lower).firstOrNull;
    } catch (e) {
      debugPrint('Gagal memeriksa username $h: $e');
      return (null, 'Tidak bisa memeriksa username. Cek koneksi lalu coba lagi.');
    }
    if (p == null) return (null, 'Username $h belum terdaftar di NgikutAja.');
    final id = p.id;
    if (id.isNotEmpty && (id == _uid || id == me.id)) return (null, 'Ini akunmu sendiri.');
    final ph = p.handle.toLowerCase();
    if (t.members.any((m) => (id.isNotEmpty && (m.uid == id || m.invitedUid == id)) || m.handle.toLowerCase() == ph)) {
      return (null, '${p.handle} sudah ada di trip ini.');
    }
    if (id.isNotEmpty && pendingInvitesOf(t).any((i) => i.toUid == id)) {
      return (null, '${p.handle} sudah diundang dan belum menjawab.');
    }
    // Anggota akun + undangan yang masih menunggu (rules juga membatasi jumlah memberIds).
    final count = t.members.where((m) => m.uid != null || m.invitedUid != null).length + pendingInvitesOf(t).length;
    if (count >= maxTripMembers) return (null, 'Trip sudah penuh (maksimal $maxTripMembers orang).');
    return (p, null);
  }

  // ---------------- undangan trip (invites/) ----------------
  /// Undangan masuk yang masih menunggu, dari invites/ (dipasang InviteService).
  List<TripInvite> incomingInvites = [];

  /// Undangan keluar per trip milik akun ini (semua status), dari invites/ (dipasang InviteService).
  final Map<String, List<TripInvite>> tripInvites = {};

  /// Undangan masuk yang sedang dijawab (tombol tidak bisa ditekan dua kali, notifikasinya tidak hilang).
  final Set<String> _answering = {};

  /// Undangan yang masih menunggu untuk [t] (halaman Anggota).
  List<TripInvite> pendingInvitesOf(Trip t) => [...?tripInvites[t.id]?.where((i) => i.pending)];

  /// Diisi InviteService: tulis undangan pending. False = invites/ belum aktif di server (ditolak).
  Future<bool> Function(TripInvite i)? onSendInvite;

  /// Diisi InviteService: hapus undangan (Batalkan).
  Future<void> Function(TripInvite i)? onCancelInvite;

  /// Diisi InviteService: terima/tolak di server. Null = berhasil; selain itu pesan untuk pengguna.
  Future<String?> Function(TripInvite i, bool accept)? onAnswerTripInvite;

  /// Undang [p] (hasil [checkInvitee]). True = undangan sungguhan terkirim ke invites/.
  /// False = fitur undangan di server belum aktif (atau mode demo): disimpan dengan cara sementara
  /// ([inviteMember], pill "Diundang"). Offline atau gagal kirim: melempar error.
  Future<bool> sendInvite(Trip t, Person p, MemberRole role) async {
    final send = onSendInvite;
    if (send == null || p.id.isEmpty) {
      inviteMember(t, p, role);
      return false;
    }
    if (!online) throw const OfflineException();
    final i = TripInvite(
      tripId: t.id,
      tripTitle: t.title,
      fromUid: _uid ?? '',
      fromName: me.name,
      toUid: p.id,
      role: role == MemberRole.editor ? MemberRole.editor : MemberRole.viewer,
      toName: p.name,
      toHandle: p.handle,
      toTint: p.tint,
      createdAt: DateTime.now(),
    );
    if (!await send(i)) {
      inviteMember(t, p, role);
      return false;
    }
    (tripInvites[t.id] ??= [])
      ..removeWhere((x) => x.toUid == i.toUid)
      ..add(i);
    notifyListeners();
    return true;
  }

  /// Batalkan undangan yang masih menunggu (dokumennya dihapus). Offline atau gagal: melempar error.
  Future<void> cancelInvite(TripInvite i) async {
    final cancel = onCancelInvite;
    if (cancel == null) return;
    if (!online) throw const OfflineException();
    await cancel(i);
    tripInvites[i.tripId]?.removeWhere((x) => x.id == i.id);
    notifyListeners();
  }

  /// Hasil pantauan undangan keluar untuk satu trip (InviteService). Akun lain diabaikan.
  void applyTripInvites(String uid, String tripId, List<TripInvite> list) {
    if (uid != _uid) return;
    tripInvites[tripId] = list;
    notifyListeners();
  }

  static const _invitePrefix = 'invite_';

  /// Hasil pantauan undangan masuk (InviteService): ditampilkan sebagai notifikasi undangan.
  /// Yang sudah dijawab di HP ini tetap tampil dengan pill-nya; yang dibatalkan pemilik hilang.
  void applyIncomingInvites(String uid, List<TripInvite> list) {
    if (uid != _uid) return;
    incomingInvites = list;
    final old = {for (final n in notifications) if (n.id.startsWith(_invitePrefix)) n.id: n};
    notifications.removeWhere((n) => n.id.startsWith(_invitePrefix) && n.inviteState == null && !_answering.contains(n.id));
    final shown = {for (final n in notifications) n.id};
    final now = DateTime.now();
    notifications.insertAll(0, [
      for (final i in list)
        if (!shown.contains('$_invitePrefix${i.id}'))
          AppNotification(
            id: '$_invitePrefix${i.id}',
            kind: NotifKind.invite,
            icon: 'group',
            lead: i.fromName,
            text: ' mengundangmu ke trip "${i.tripTitle}" (${i.role.label}).',
            time: i.createdAt == null
                ? 'Baru saja'
                : '${i.createdAt!.hour.toString().padLeft(2, '0')}.${i.createdAt!.minute.toString().padLeft(2, '0')}',
            today: i.createdAt == null || (i.createdAt!.year == now.year && i.createdAt!.month == now.month && i.createdAt!.day == now.day),
            unread: old['$_invitePrefix${i.id}']?.unread ?? true,
          ),
    ]);
    notifyListeners();
  }

  /// Jawab undangan dari halaman Notifikasi. Hasil: (berhasil, pesan untuk snack; null = tanpa snack).
  /// Undangan contoh (mode demo) dijawab di HP saja, seperti sebelumnya.
  Future<(bool, String?)> respondInvite(AppNotification n, bool accept) async {
    final i = incomingInvites.where((x) => '$_invitePrefix${x.id}' == n.id).firstOrNull;
    final answer = onAnswerTripInvite;
    if (i == null || answer == null) {
      answerInvite(n, accept);
      return (true, accept ? 'Undangan diterima. Trip muncul setelah pemilik menyimpan anggotanya.' : null);
    }
    if (!online) return (false, 'Tidak ada koneksi. Undangan belum dijawab, coba lagi setelah tersambung.');
    if (!_answering.add(n.id)) return (false, null);
    try {
      final err = await answer(i, accept);
      if (err != null) return (false, err);
      answerInvite(n, accept);
      return (true, accept ? 'Kamu bergabung ke trip "${i.tripTitle}". Trip ada di Trip Saya.' : null);
    } finally {
      _answering.remove(n.id);
    }
  }

  /// Tambah [p] (hasil [checkInvitee]) sebagai undangan tertunda: nama asli dari profil, UID di
  /// [Member.invitedUid]. [Member.uid] sengaja kosong; rules trips menolak pemilik menambah memberIds,
  /// dan penolakan itu menggagalkan seluruh tulisan trip. Anggota ini tersimpan di legacyMembers.
  void inviteMember(Trip t, Person p, MemberRole role) {
    t.members.add(
      Member(
        name: p.name,
        handle: p.handle,
        role: role,
        tint: p.tint,
        joined: '${today.day} ${monthsShort[today.month - 1]} ${today.year}',
        invitedUid: p.id.isEmpty ? null : p.id,
      ),
    );
    notifyListeners();
  }

  void removeMember(Trip t, Member m) {
    t.members.remove(m);
    if (m.uid != null) onMemberRemoved?.call(t, m);
    notifyListeners();
  }

  void setRole(Member m, MemberRole r) {
    m.role = r;
    notifyListeners();
  }

  // ---------------- membuat itinerary ----------------
  Itinerary newDraft() => Itinerary(
    id: 'draft-${DateTime.now().microsecondsSinceEpoch}',
    title: '',
    city: '',
    region: '',
    days: 1,
    cover: null,
    creator: me,
    isDraft: true,
    plan: [[]],
    dayTitles: [''],
  );

  void saveDraft(Itinerary d) {
    if (!drafts.contains(d)) drafts.insert(0, d);
    notifyListeners();
  }

  /// Draft itinerary dari trip hasil adopt ("Terbitkan sebagai itinerary"). Draft dari trip yang sama
  /// yang belum dipublish dibuka lagi. Isi yang disalin: judul, kota, wilayah, sampul, deskripsi,
  /// judul hari, dan jadwal; check-in, pengeluaran, foto perjalanan, jurnal, packing, dan anggota tidak.
  /// Patokan pembanding dari [Trip.origin]; trip lama tanpa snapshot memakai itinerary asal yang sekarang.
  /// Draft lama dari trip yang sama dibuka lagi; kalau jadwal trip sudah berubah sejak jadwal draft
  /// diambil (sidik [Itinerary.sourceTripKey] berbeda, atau draft lama tanpa sidik), hasilnya [TripAdaptation.stale].
  Future<TripAdaptation> draftFromTrip(Trip t) async {
    final existing = drafts.where((d) => d.sourceTripId == t.id).firstOrNull;
    if (existing != null) return TripAdaptation.draft(existing, stale: existing.sourceTripKey != scheduleKey(t.plan, t.dayTitles));
    final o = await _tripOrigin(t);
    if (o.error case final e?) return TripAdaptation.blocked(e);
    if (o.own case final own?) return TripAdaptation.own(own, differs: scheduleKey(own.plan, own.dayTitles) != scheduleKey(t.plan, t.dayTitles));
    final d = newDraft()
      ..title = t.title
      ..city = t.city
      ..region = t.region
      ..cover = t.cover
      ..desc = t.desc
      ..sourceTripId = t.id;
    takeTripSchedule(d, t);
    d
      ..basedOn = o.basedOn
      ..baseline = o.baseline;
    saveDraft(d);
    return TripAdaptation.draft(d, plain: o.mine);
  }

  /// "Buat ulang dari trip terbaru": jadwal, judul hari, jumlah hari, dan patokan pembanding draft [d]
  /// diambil lagi dari trip [t] (patokan dihitung sama seperti saat draft dibuat, dari itinerary asal trip).
  /// Sampul, musik, tag, dan deskripsi draft tetap. Mengembalikan alasan kalau belum bisa (draft tidak berubah).
  Future<String?> redoDraftFromTrip(Itinerary d, Trip t) async {
    final o = await _tripOrigin(t);
    if (o.error case final e?) return e;
    takeTripSchedule(d, t);
    // Itinerary asal milik sendiri: draft biasa tanpa kredit dan patokan, sama seperti saat dibuat.
    d
      ..basedOn = o.basedOn
      ..baseline = o.baseline;
    notifyListeners();
    return null;
  }

  /// Salin jadwal, judul hari, dan jumlah hari trip [t] ke [d] (draft, atau salinan mode ubah).
  /// Untuk draft dari trip, sidik jadwal trip ikut dicatat ([Itinerary.sourceTripKey]).
  void takeTripSchedule(Itinerary d, Trip t) {
    final n = t.plan.isEmpty ? 1 : t.plan.length;
    d
      ..days = n
      ..plan = t.plan.isEmpty ? [[]] : copyPlan(t.plan)
      ..dayTitles = [for (var i = 0; i < n; i++) i < t.dayTitles.length ? t.dayTitles[i] : ''];
    if (d.sourceTripId != null) d.sourceTripKey = scheduleKey(t.plan, t.dayTitles);
  }

  /// Itinerary asal trip [t]: [own] kalau milik sendiri dan masih ada; selain itu kredit dan patokan
  /// pembanding untuk draft (null kalau milik sendiri yang sudah dihapus), atau [error].
  Future<({String? error, Itinerary? own, bool mine, ItineraryCredit? basedOn, List<List<String>>? baseline})> _tripOrigin(Trip t) async {
    final o = t.origin;
    final id = o?.itineraryId ?? t.fromId ?? t.from?.id;
    if (id == null) {
      return (error: 'Trip ini tidak diadopsi dari itinerary, jadi tidak bisa diterbitkan dari sini.', own: null, mine: false, basedOn: null, baseline: null);
    }
    Itinerary? src;
    if (o == null || o.creatorId == me.id) {
      try {
        src = await itineraryById(id);
      } catch (_) {
        return (error: 'Belum bisa mengecek itinerary asal. Periksa koneksi, lalu coba lagi.', own: null, mine: false, basedOn: null, baseline: null);
      }
    }
    final mine = (o?.creatorId ?? src?.creator.id) == me.id;
    if (mine) return (error: null, own: src, mine: true, basedOn: null, baseline: null);
    if (o != null) {
      return (
        error: null,
        own: null,
        mine: false,
        basedOn: ItineraryCredit(itineraryId: id, title: o.title, creatorId: o.creatorId, name: o.creatorName, handle: shownHandle(o.creatorId, o.creatorHandle)),
        baseline: [for (final day in o.days) [for (final s in day) s.key]],
      );
    }
    if (src == null) {
      return (error: 'Itinerary asal sudah dihapus, jadi perubahanmu tidak bisa dicek. Trip ini tidak bisa diterbitkan.', own: null, mine: false, basedOn: null, baseline: null);
    }
    final n = src.plan.length > src.days ? src.plan.length : src.days;
    return (
      error: null,
      own: null,
      mine: false,
      basedOn: ItineraryCredit(itineraryId: id, title: src.title, creatorId: src.creator.id, name: src.creator.name, handle: shownHandle(src.creator.id, src.creator.handle)),
      baseline: [for (var i = 0; i < n; i++) [if (i < src.plan.length) for (final s in src.plan[i]) stopKey(s)]],
    );
  }

  void deleteDraft(Itinerary d) {
    drafts.remove(d);
    notifyListeners();
  }

  /// Itinerary milik sendiri yang ada di server bisa diubah (bukan draft, bukan data contoh).
  bool canEditItinerary(Itinerary it) => onUpdateItinerary != null && !it.isDraft && it.creator.id == me.id && isRemote(it);

  /// Simpan hasil mode ubah ke server, lalu terapkan ke [original] di feed. Gagal (termasuk offline) =
  /// melempar, [original] tidak berubah dan salinan tetap utuh di editor.
  Future<void> saveItineraryEdit(Itinerary original, Itinerary copy) async {
    final save = onUpdateItinerary;
    if (save == null) throw StateError('Belum terhubung ke server');
    if (!online) throw const OfflineException();
    await save(copy);
    original
      ..applyEditFrom(copy)
      ..updatedAt = DateTime.now();
    _editedAt[original.id] = DateTime.now();
    if (identical(editing, copy)) editing = null;
    notifyListeners();
  }

  void publish(Itinerary d) {
    drafts.remove(d);
    d
      ..isDraft = false
      ..publishedAt = DateTime.now();
    itineraries.insert(0, d);
    _remoteIds.add(d.id);
    onPublished?.call(d);
    notifyListeners();
  }

  // ---------------- notifikasi dan pencarian ----------------
  late List<AppNotification> notifications;
  late List<String> recentSearches;

  bool get hasUnread => notifications.any((n) => n.unread) || activity.any((a) => !a.read) || tripNotices.any((a) => !a.read);

  // ---------------- cerita (story) ----------------
  /// Cerita yang masih berlaku (24 jam) dari server, atau contoh di mode demo.
  List<Story> stories = [];

  /// Cerita yang sudah dilihat di HP ini (cincin abu-abu).
  late final Set<String> seenStories = {...?_prefs?.getStringList('seenStories')};

  /// Unggah foto (kalau ada) lalu simpan cerita. Dipasang SocialService; gagal = melempar error.
  Future<void> Function(Story s, String? photoKey)? onPostStory;
  void Function(Story s)? onDeleteStory;

  /// Mulai memantau tanggapan satu cerita (polling, slider; untuk pemiliknya juga penonton dan jawaban).
  /// Mengembalikan fungsi untuk berhenti memantau.
  void Function() Function(Story s)? onWatchStory;
  void Function(Story s, {int? poll, double? slider})? onStoryVote;
  void Function(Story s, String answer)? onStoryAnswer;
  void Function(Story s)? onStoryViewed;

  /// Tanggapan per cerita: suara polling dan slider, jawaban pertanyaan (pemilik), dan penonton (pemilik).
  final Map<String, List<StoryVote>> storyVotes = {};
  final Map<String, List<(String name, String text)>> storyAnswers = {};
  final Map<String, List<(String name, DateTime at)>> storyViewers = {};

  void applyStoryVotes(String id, List<StoryVote> v) {
    storyVotes[id] = v;
    notifyListeners();
  }

  void applyStoryAnswers(String id, List<(String, String)> a) {
    storyAnswers[id] = a;
    notifyListeners();
  }

  void applyStoryViewers(String id, List<(String, DateTime)> v) {
    storyViewers[id] = v;
    notifyListeners();
  }

  StoryVote? myVote(Story s) => storyVotes[s.id]?.where((v) => v.uid == me.id).firstOrNull;

  /// Pilih di polling atau geser slider. Suara lama akun ini diganti.
  void voteStory(Story s, {int? poll, double? slider}) {
    final old = myVote(s);
    final mine = StoryVote(uid: me.id, poll: poll ?? old?.poll, slider: slider ?? old?.slider);
    storyVotes[s.id] = [...?storyVotes[s.id]?.where((v) => v.uid != me.id), mine];
    onStoryVote?.call(s, poll: mine.poll, slider: mine.slider);
    notifyListeners();
  }

  /// Jawab stiker pertanyaan. Hanya pemilik cerita yang melihat jawabannya.
  void answerStory(Story s, String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    if (onStoryAnswer != null) {
      onStoryAnswer!(s, t);
    } else {
      storyAnswers[s.id] = [...?storyAnswers[s.id], (me.name, t)];
    }
    notifyListeners();
  }

  void applyStories(List<Story> list) {
    stories = list;
    notifyListeners();
  }

  /// Akun yang cerita dan itinerary-nya tampil di Explore: diri sendiri, teman, dan yang diikuti.
  Set<String> get circle => {me.id, ...following, for (final p in friends) p.id};

  /// Cerita yang masih berlaku dari lingkaran akun ini, per pemilik, urut waktu.
  Map<String, List<Story>> storiesByAuthor() {
    final now = clock;
    final c = circle;
    final out = <String, List<Story>>{};
    for (final s in [...stories]..sort((a, b) => a.at.compareTo(b.at))) {
      if (s.expiresAt.isBefore(now) || !c.contains(s.uid)) continue;
      // Teman Dekat: hanya untuk teman (server juga menolak akun lain).
      if (s.closeFriends && s.uid != me.id && !isFriend(s.uid)) continue;
      out.putIfAbsent(s.uid, () => []).add(s);
    }
    return out;
  }

  bool allStoriesSeen(List<Story> list) => list.every((s) => seenStories.contains(s.id));

  /// Urutan deretan cerita: cerita sendiri dulu, lalu yang belum dilihat, lalu yang sudah; terbaru dulu.
  List<List<Story>> storyGroups() {
    final groups = storiesByAuthor().values.toList();
    int rank(List<Story> g) => g.first.uid == me.id ? 0 : (allStoriesSeen(g) ? 2 : 1);
    return groups..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : b.last.at.compareTo(a.last.at);
    });
  }

  void markStorySeen(Story s) {
    if (s.uid != me.id) onStoryViewed?.call(s);
    if (!seenStories.add(s.id)) return;
    _prefs?.setStringList('seenStories', seenStories.toList());
    notifyListeners();
  }

  /// Bagikan cerita: foto ([photoKey]) atau latar warna ([background]), hiasan, dan keterangan.
  /// Tanpa server langsung tampil; dengan server menunggu unggahan selesai.
  Future<void> postStory({String? photoKey, int? background, String caption = '', List<StoryItem> items = const [], String audience = 'all'}) async {
    final now = clock;
    final s = Story(
      id: 's${now.microsecondsSinceEpoch}',
      uid: me.id,
      name: me.name,
      handle: me.handle,
      tint: me.tint,
      photo: photoKey ?? '',
      background: background,
      text: caption.trim(),
      items: items,
      audience: audience,
      at: now,
    );
    final post = onPostStory;
    if (post != null) return post(s, photoKey);
    stories = [...stories, s];
    notifyListeners();
  }

  void deleteStory(Story s) {
    if (s.uid != me.id) return;
    stories = stories.where((x) => x.id != s.id).toList();
    onDeleteStory?.call(s);
    notifyListeners();
  }

  /// Itinerary di beranda Explore: dari teman, yang diikuti, dan milik sendiri, terbaru dulu.
  List<Itinerary> homeFeed() {
    final c = circle;
    return latest().where((x) => c.contains(x.creator.id)).toList();
  }

  /// Aktivitas dari server: suka, komentar, pengikut baru, pembayaran (terbaru di depan).
  List<Activity> activity = [];

  /// Tandai aktivitas sudah dibaca di server. Dipasang SocialService.
  void Function(List<String> ids)? onActivityRead;

  /// Pemberitahuan yang dibuat di HP ini (bukan backend): akun ini dikeluarkan dari trip atau tripnya
  /// dihapus pemiliknya. Disimpan di HP per akun oleh TripStore; tampil bersama [activity].
  List<Activity> tripNotices = [];

  /// Diisi TripStore: simpan [tripNotices] di HP (setelah ditandai dibaca).
  void Function(List<Activity> list)? onTripNoticesChanged;

  void applyTripNotices(String uid, List<Activity> list) {
    if (uid != _uid) return;
    tripNotices = list;
    notifyListeners();
  }

  /// Aktivitas server ditambah pemberitahuan trip di HP.
  List<Activity> get allActivity => [...activity, ...tripNotices];

  void applyActivity(String uid, List<Activity> list) {
    if (uid != _uid) return;
    activity = list;
    notifyListeners();
  }

  /// Semua aktivitas dianggap dibaca begitu halaman Notifikasi dibuka.
  void markActivityRead() {
    if (tripNotices.any((a) => !a.read)) {
      for (final a in tripNotices) {
        a.read = true;
      }
      onTripNoticesChanged?.call(tripNotices);
      notifyListeners();
    }
    final ids = [for (final a in activity) if (!a.read) a.id];
    if (ids.isEmpty) return;
    for (final a in activity) {
      a.read = true;
    }
    onActivityRead?.call(ids);
    notifyListeners();
  }

  void markAllRead() {
    for (final n in notifications) {
      n.unread = false;
    }
    notifyListeners();
  }

  void markRead(AppNotification n) {
    n.unread = false;
    notifyListeners();
  }

  void answerInvite(AppNotification n, bool accept) {
    n
      ..inviteState = accept ? 'Diterima' : 'Ditolak'
      ..unread = false;
    notifyListeners();
  }

  void _saveRecent() => _prefs?.setStringList('recentSearches', recentSearches);

  void addRecent(String q) {
    final v = q.trim();
    if (v.isEmpty) return;
    recentSearches
      ..removeWhere((x) => x.toLowerCase() == v.toLowerCase())
      ..insert(0, v);
    if (recentSearches.length > 6) recentSearches.removeLast();
    _saveRecent();
    notifyListeners();
  }

  void removeRecent(String q) {
    recentSearches.remove(q);
    _saveRecent();
    notifyListeners();
  }

  void clearRecent() {
    recentSearches.clear();
    _saveRecent();
    notifyListeners();
  }

  // ---------------- pengaturan ----------------
  /// Pengaturan perangkat, tersimpan di HP (kunci `setting_<nama>`).
  final Map<String, bool> settings = {
    'remindEach': true,
    'remindDayBefore': true,
    'invites': true,
    'social': false,
    'chat': true,
    'activity': true,
    'payments': true,
    'autoDownload': true,
  };

  // ---------------- foto ----------------
  /// Unggah foto itinerary ini (Cloudinary) sebelum dipublish, lalu ganti kuncinya dengan alamat foto.
  Future<void> Function(Itinerary it)? onPreparePhotos;

  /// Foto pilihan pengguna yang masih di memori HP (kunci `mem:`), di draft, itinerary milik
  /// sendiri, dan trip, ditambah video itinerary yang belum diunggah (kunci `vid:`).
  /// Foto ini hilang saat aplikasi ditutup kalau belum diunggah.
  Set<String> pendingPhotoKeys([Itinerary? only]) {
    final out = <String>{};
    void add(String? k) {
      if (k != null && k.startsWith('mem:')) out.add(k);
    }

    void plan(List<List<Stop>> p) {
      for (final day in p) {
        for (final s in day) {
          add(s.photo);
        }
      }
    }

    for (final it in only != null ? [only] : [...drafts, ...mine, ?editing]) {
      add(it.cover);
      final v = it.video;
      if (v != null && v.startsWith('vid:')) out.add(v);
      plan(it.plan);
    }
    if (only == null) {
      for (final t in trips) {
        add(t.cover);
        plan(t.plan);
        for (final p in t.photos) {
          add(p.src);
        }
        for (final e in t.expenses) {
          add(e.receipt);
        }
        for (final e in t.split.expenses.values) {
          add(e.receipt);
        }
        for (final j in t.journal.values) {
          j.photos.forEach(add);
        }
      }
    }
    return out;
  }

  /// Ganti kunci foto [old] dengan [url] di semua tempat (setelah diunggah). Penyimpanan biasa
  /// lalu menulis alamatnya, bukan isi foto.
  void replacePhotoKey(String old, String url) {
    var changed = false;
    String? swap(String? k) {
      if (k != old) return k;
      changed = true;
      return url;
    }

    void plan(List<List<Stop>> p) {
      for (final day in p) {
        for (final s in day) {
          s.photo = swap(s.photo);
        }
      }
    }

    for (final it in [...drafts, ...itineraries, ?editing]) {
      it.cover = swap(it.cover);
      if (it.video == old) {
        it.video = url;
        changed = true;
        // Tanpa foto sampul: bingkai pertama video dari Cloudinary jadi sampulnya.
        if (it.cover == null || it.cover!.isEmpty) it.cover = videoThumbUrl(url);
        // Salinan mode ubah belum disimpan: alamat videonya baru dikirim saat "Simpan perubahan".
        if (!it.isDraft && !identical(it, editing)) onVideoUploaded?.call(it);
      }
      plan(it.plan);
    }
    for (final t in trips) {
      t.cover = swap(t.cover);
      plan(t.plan);
      t.photos = [
        for (final p in t.photos)
          p.src == old ? TripPhoto(src: swap(p.src)!, day: p.day, caption: p.caption, time: p.time, publicVisible: p.publicVisible) : p,
      ];
      for (final e in t.expenses) {
        e.receipt = swap(e.receipt);
      }
      for (final e in t.split.expenses.values) {
        if (e.receipt != old) continue;
        e.receipt = swap(e.receipt);
        if (canManageSplit(t)) onSplitWrite?.call(t, 'expenses', e.id, e.toMap());
      }
      for (final j in t.journal.values) {
        j.photos = [for (final k in j.photos) swap(k)!];
      }
    }
    me.photo = swap(me.photo);
    if (changed) notifyListeners();
  }

  /// Pengaturan berubah (push: pilihan notifikasi disimpan di akun supaya dihormati backend).
  void Function(String key, bool v)? onSettingChanged;

  /// Kabarkan kejadian ke backend supaya orang lain menerima notifikasi push (like, komentar, follow).
  void Function(Map<String, dynamic> event)? onPushEvent;

  /// Dipanggil sebelum keluar akun, selagi masih login (melepas token push HP ini).
  Future<void> Function()? onSigningOut;

  void setSetting(String key, bool v) {
    settings[key] = v;
    _prefs?.setBool('setting_$key', v);
    onSettingChanged?.call(key, v);
    if (key == 'activity') onActivityVisibility?.call(v);
    notifyListeners();
  }

  int _deletions = 0;

  void _onProfiles() {
    final n = Profiles.instance.deletions;
    if (n == _deletions) return;
    _deletions = n;
    notifyListeners();
  }

  @override
  void dispose() {
    Profiles.instance.removeListener(_onProfiles);
    for (final t in _typing.values) {
      t.cancel();
    }
    _netSub?.cancel();
    _poll?.cancel();
    _life?.dispose();
    super.dispose();
  }
}

/// Akses [AppState] dari widget: `AppScope.of(context)` (ikut rebuild) atau `AppScope.read(context)`.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}