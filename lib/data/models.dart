import 'dart:convert';

import '../core/format.dart';
import 'profile_directory.dart' show shownHandle;
import 'split.dart';

export 'split.dart';

enum Category {
  makan('Makan', 'restaurant'),
  budaya('Budaya', 'museum'),
  alam('Alam', 'landscape'),
  sosial('Sosial', 'groups'),
  lainnya('Lainnya', 'category');

  const Category(this.label, this.icon);
  final String label;
  final String icon;
}

class Creator {
  Creator({
    required this.id,
    required this.name,
    required this.handle,
    required this.tint,
    required this.bio,
    required this.followers,
    required this.following,
    this.photo,
  });

  final String id;
  String name;
  String handle;
  final int tint;
  String bio;
  /// -1: belum diketahui (gagal dihitung atau dibuka tamu). Tampilan menyembunyikan angkanya.
  int followers;
  int following;

  /// Foto profil (kunci foto). Null = avatar inisial.
  String? photo;
}

class Stop {
  Stop({
    required this.start,
    required this.end,
    required this.name,
    required this.cat,
    this.cost = 0,
    this.photo,
    this.note,
    this.desc,
    this.address,
    this.lat,
    this.lng,
    this.placeId,
  });

  String start;
  String end;
  String name;
  Category cat;
  int cost;
  String? photo;
  String? note;
  String? desc;
  String? address;

  /// Titik lokasi untuk check-in GPS. Null untuk tempat yang belum dipilih di peta.
  double? lat;
  double? lng;
  bool get hasPoint => lat != null && lng != null;

  /// Tempat di katalog (lib/data/places.dart). Null untuk tempat yang diisi manual.
  String? placeId;

  int get startMin => toMinutes(start);
  int get endMin => toMinutes(end);
  int get duration => (endMin - startMin).clamp(0, 24 * 60);

  Stop copy() =>
      Stop(start: start, end: end, name: name, cat: cat, cost: cost, photo: photo, note: note, desc: desc, address: address, lat: lat, lng: lng, placeId: placeId);
}

List<List<Stop>> copyPlan(List<List<Stop>> plan) => [
  for (final d in plan) [for (final s in d) s.copy()],
];

/// Musik latar postingan itinerary: lagu berlisensi Creative Commons dari Jamendo, diputar dari
/// detik [start] sampai [end] lalu diulang. Jamendo mensyaratkan nama artis, nama Jamendo, dan
/// tautan ke halaman lagu ([url]) ditampilkan.
class PostMusic {
  const PostMusic({
    required this.id,
    required this.title,
    required this.artist,
    required this.audio,
    required this.start,
    required this.end,
    this.image = '',
    this.url = '',
    this.license = '',
  });
  final String id;
  final String title;
  final String artist;

  /// Alamat streaming mp3 dari Jamendo.
  final String audio;
  final String image;

  /// Halaman lagu di Jamendo (wajib ditautkan).
  final String url;

  /// Alamat lisensi Creative Commons lagu ini.
  final String license;
  final int start;
  final int end;

  Map<String, dynamic> toMap() => {
    'source': 'jamendo',
    'id': id,
    'title': title,
    'artist': artist,
    'audio': audio,
    'image': image,
    'url': url,
    'license': license,
    'start': start,
    'end': end,
  };

  /// Null kalau data kosong atau rusak (misalnya tanpa alamat audio).
  static PostMusic? fromMap(Object? v) {
    if (v is! Map) return null;
    final audio = v['audio'];
    if (audio is! String || !audio.startsWith('https://')) return null;
    int n(Object? x) => x is num ? x.toInt() : 0;
    String t(Object? x) => x is String ? x : '';
    final start = n(v['start']);
    final end = n(v['end']);
    return PostMusic(
      id: t(v['id']),
      title: t(v['title']).isEmpty ? 'Tanpa judul' : t(v['title']),
      artist: t(v['artist']),
      audio: audio,
      image: t(v['image']),
      url: t(v['url']),
      license: t(v['license']),
      start: start,
      end: end > start ? end : start + 30,
    );
  }
}

/// Itinerary asal (hanya asal langsung) untuk itinerary yang diterbitkan dari trip hasil adopt.
/// Disimpan apa adanya, jadi kreditnya tetap tampil walau itinerary asal sudah dihapus.
class ItineraryCredit {
  const ItineraryCredit({required this.itineraryId, required this.title, required this.creatorId, required this.name, required this.handle});

  final String itineraryId;
  final String title;
  final String creatorId;
  final String name;
  final String handle;

  Map<String, dynamic> toMap() => {'itineraryId': itineraryId, 'title': title, 'creatorId': creatorId, 'name': name, 'handle': handle};

  /// Null kalau tidak ada atau rusak.
  static ItineraryCredit? fromMap(Object? v) {
    if (v is! Map) return null;
    final (id, title, creatorId, name, handle) = (v['itineraryId'], v['title'], v['creatorId'], v['name'], v['handle']);
    if (id is! String || title is! String || creatorId is! String || name is! String || handle is! String) return null;
    return ItineraryCredit(itineraryId: id, title: title, creatorId: creatorId, name: name, handle: handle);
  }
}

class Itinerary {
  Itinerary({
    required this.id,
    required this.title,
    required this.city,
    required this.region,
    required this.days,
    required this.cover,
    required this.creator,
    this.video,
    this.music,
    this.adopted = 0,
    this.likes = 0,
    this.rating,
    this.reviews,
    this.tags = const [],
    this.desc = '',
    List<String>? dayTitles,
    List<List<Stop>>? plan,
    this.lodging = 0,
    this.estimateSeed,
    this.placesSeed,
    DateTime? publishedAt,
    this.updatedAt,
    this.isDraft = false,
    this.basedOn,
    this.baseline,
    this.sourceTripId,
    this.sourceTripKey,
    this.price = 0,
    List<int>? lockedStops,
  }) : lockedStops = lockedStops ?? [],
       dayTitles = dayTitles ?? [],
       plan = plan ?? [],
       publishedAt = publishedAt ?? DateTime(2026, 1, 1);

  final String id;
  String title;
  String city;
  String region;
  int days;
  String? cover;

  /// Video itinerary (opsional): `vid:<path berkas di HP>` sebelum diunggah, lalu alamat Cloudinary.
  /// [cover] tetap dipakai sebagai gambar diam di grid dan feed.
  String? video;

  /// Musik latar postingan (opsional).
  PostMusic? music;
  Creator creator;
  int adopted;
  int likes;
  double? rating;
  int? reviews;

  /// Berapa kali halaman itinerary dibuka akun lain (untuk Creator dashboard).
  int views = 0;
  List<String> tags;
  String desc;
  List<String> dayTitles;
  List<List<Stop>> plan;

  /// Biaya penginapan yang ikut dihitung ke estimasi.
  int lodging;

  /// Estimasi dan jumlah tempat dari data contoh untuk itinerary yang jadwalnya tidak lengkap.
  int? estimateSeed;
  int? placesSeed;
  DateTime publishedAt;

  /// Terakhir diubah pembuatnya (Fitur ubah itinerary). Null kalau belum pernah diubah.
  DateTime? updatedAt;
  bool isDraft;

  /// Itinerary asal kalau ini diterbitkan dari trip hasil adopt. Tidak ikut diubah di mode ubah.
  ItineraryCredit? basedOn;

  /// Khusus draft dari trip: kunci stop ([stopKey]) per hari di itinerary asal, patokan syarat
  /// "ada kegiatan yang diubah" ([stopsChanged]). Tidak ikut terbit.
  List<List<String>>? baseline;

  /// Khusus draft dari trip: id trip sumbernya, supaya draft yang sama dibuka lagi.
  String? sourceTripId;

  /// Khusus draft dari trip: sidik jadwal trip ([scheduleKey]) saat jadwal draft diambil dari trip.
  /// Berbeda dengan trip sekarang (atau null, draft lama) = trip sudah berubah sejak itu.
  String? sourceTripKey;

  /// Harga sekali bayar dalam rupiah. 0 = gratis diadopsi.
  int price;

  /// Itinerary berbayar yang belum dibeli: jumlah aktivitas yang disembunyikan per hari (indeks = hari).
  /// Di [plan] hanya Hari 1 yang terisi; jadwal lengkapnya dibuka setelah dibeli. Kosong = jadwal lengkap.
  List<int> lockedStops;

  bool get isPaid => price > 0;

  /// Jadwal yang dipegang hanya cuplikan (Hari 1), belum jadwal lengkap.
  bool get locked => lockedStops.any((n) => n > 0);

  /// Jumlah aktivitas tersembunyi di hari [d].
  int lockedOn(int d) => d < lockedStops.length ? lockedStops[d] : 0;

  bool get hasVideo => video != null && video!.isNotEmpty;

  bool get hasFullPlan => plan.length == days && plan.every((d) => d.isNotEmpty);

  int dayCost(int d) => d < plan.length ? plan[d].fold(0, (a, s) => a + s.cost) : 0;
  int get stopCount => plan.fold(0, (a, d) => a + d.length);

  /// Estimasi per orang = jumlah biaya semua aktivitas (+ penginapan).
  int? get estimate {
    if (hasFullPlan) return plan.fold<int>(0, (a, d) => a + d.fold(0, (b, s) => b + s.cost)) + lodging;
    return estimateSeed;
  }

  int get places => hasFullPlan ? stopCount : (placesSeed ?? stopCount);

  String dayTitle(int d) => d < dayTitles.length && dayTitles[d].isNotEmpty ? dayTitles[d] : 'Hari ${d + 1}';

  /// Salinan untuk mode ubah (CreateItineraryPage.editOf): isi disalin dalam, objek ini (di feed)
  /// tidak tersentuh sampai simpan ke server berhasil ([applyEditFrom]).
  Itinerary copyForEdit() => Itinerary(
    id: id,
    title: title,
    city: city,
    region: region,
    days: days,
    cover: cover,
    creator: creator,
    video: video,
    music: music,
    adopted: adopted,
    likes: likes,
    rating: rating,
    reviews: reviews,
    tags: [...tags],
    desc: desc,
    dayTitles: [...dayTitles],
    plan: copyPlan(plan),
    lodging: lodging,
    estimateSeed: estimateSeed,
    placesSeed: placesSeed,
    publishedAt: publishedAt,
    updatedAt: updatedAt,
    basedOn: basedOn,
    price: price,
    lockedStops: [...lockedStops],
  );

  /// Terapkan isi hasil mode ubah [c]. Pembuat, publishedAt, dan angka gabungan tidak disentuh.
  void applyEditFrom(Itinerary c) {
    title = c.title;
    city = c.city;
    region = c.region;
    days = c.days;
    cover = c.cover;
    video = c.video;
    music = c.music;
    tags = [...c.tags];
    desc = c.desc;
    dayTitles = [...c.dayTitles];
    lodging = c.lodging;
    plan = copyPlan(c.plan);
    price = c.price;
    lockedStops = [...c.lockedStops];
  }
}

/// Sidik isi itinerary (field yang bisa diubah pembuatnya), untuk tahu apakah mode ubah mengubah sesuatu.
String contentKey(Itinerary it) => jsonEncode([
  it.title,
  it.city,
  it.region,
  it.days,
  it.cover,
  it.video,
  it.music?.toMap(),
  it.tags,
  it.desc,
  it.dayTitles,
  it.lodging,
  it.price,
  [
    for (final d in it.plan)
      [
        for (final s in d) _stopContent(s),
      ],
  ],
]);

List<Object?> _stopContent(Stop s) => [s.start, s.end, s.name, s.cat.name, s.cost, s.photo, s.note, s.desc, s.address, s.lat, s.lng, s.placeId];

/// Sidik jadwal (jumlah hari, judul hari, isi stop) untuk membandingkan trip dengan draft atau
/// itinerary. Jadwal kosong dihitung 1 hari kosong (seperti draft dari trip); judul kosong dan judul
/// bawaan "Hari N" dianggap sama, karena trip memberi judul bawaan sedangkan itinerary membiarkannya kosong.
String scheduleKey(List<List<Stop>> plan, List<String> dayTitles) {
  final days = plan.isEmpty ? const [<Stop>[]] : plan;
  String title(int k) {
    final t = k < dayTitles.length ? dayTitles[k].trim() : '';
    return t == 'Hari ${k + 1}' ? '' : t;
  }

  return jsonEncode([
    days.length,
    [for (var k = 0; k < days.length; k++) title(k)],
    [
      for (final d in days) [for (final s in d) _stopContent(s)],
    ],
  ]);
}

enum TripStatus {
  draft('Draft'),
  diadopsi('Diadopsi'),
  berjalan('Berjalan'),
  selesai('Selesai');

  const TripStatus(this.label);
  final String label;
}

enum MemberRole {
  owner('Pemilik'),
  editor('Bisa edit'),
  viewer('Hanya lihat');

  const MemberRole(this.label);
  final String label;
}

class Member {
  Member({required this.name, required this.handle, required this.role, required this.tint, this.joined, this.uid, this.invitedUid});

  /// UID akun anggota. Null untuk data lama (anggota hanya teks handle, belum terhubung ke akun).
  final String? uid;

  /// UID akun yang diundang tapi belum bergabung (sementara, sampai alur undangan Shared Trip Tahap 3).
  /// Sengaja tidak diisi ke [uid]: rules trips melarang pemilik menambah memberIds langsung, jadi anggota
  /// ini disimpan di legacyMembers dan belum bisa membuka trip.
  final String? invitedUid;
  final String name;
  final String handle;
  MemberRole role;
  final int tint;
  final String? joined;

  String get first => name.split(' ').first;
}

enum ExpenseCat {
  makan('Makan', 'restaurant'),
  transportasi('Transportasi', 'directions_car'),
  tiket('Tiket', 'local_activity'),
  lainnya('Lainnya', 'category');

  const ExpenseCat(this.label, this.icon);
  final String label;
  final String icon;
}

/// Pengeluaran format LAMA (field 'expenses' di dokumen trip): satu pembayar dengan nama depan, dibagi rata.
/// Hanya dibaca dan diteruskan apa adanya (HP berkode lama masih membacanya); pengeluaran baru ada di
/// [SplitExpense] (trips/{tripId}/expenses). Lihat legacySplit di split.dart.
class Expense {
  Expense({
    required this.id,
    required this.name,
    required this.cat,
    required this.amount,
    required this.by,
    required this.day,
    required this.time,
    this.receipt,
  });
  final String id;
  String name;
  ExpenseCat cat;
  int amount;
  String by; // nama depan anggota
  int day; // indeks hari (0 = Hari 1)
  String time;
  String? receipt;
}

/// Barang di packing list. [id] tetap selama barang ada (tidak berubah saat diganti nama atau diurutkan ulang),
/// karena centang setiap anggota disimpan per id di trips/{tripId}/packChecks/{uid}.
class PackItem {
  /// [legacyDone]: centang format lama (field 'done' di dokumen trip, satu centang untuk semua anggota).
  /// Hanya dibaca untuk dipindah ke centang pemilik; centang baru ada di [Trip.packChecked].
  PackItem(this.name, [this.legacyDone = false, String? id]) : id = id ?? newPackId();
  final String id;
  String name;
  bool legacyDone;
}

int _packSeq = 0;

/// Id barang baru: waktu + urutan di HP ini, supaya dua barang yang dibuat bersamaan tetap beda.
String newPackId() => 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_packSeq++).toRadixString(36)}';

/// Id tetap untuk barang lama yang tersimpan tanpa id. Dihitung dari nama grup, nama barang, dan urutan
/// kemunculan nama yang sama di grup itu (bukan posisi), jadi semua HP yang memuat dokumen yang sama
/// mendapat id yang sama, sebelum ada yang menyimpan ulang daftar dengan id.
String legacyPackId(String group, String name, int occurrence) {
  // FNV-1a 32-bit: String.hashCode Dart tidak dijamin sama antar-proses.
  var h = 0x811c9dc5;
  for (final c in utf8.encode('$group\u0000$name\u0000$occurrence')) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return 'l${h.toRadixString(36)}';
}

class PackGroup {
  PackGroup(this.name, this.items);
  String name;
  final List<PackItem> items;
}

class TripPhoto {
  TripPhoto({required this.src, required this.day, required this.caption, required this.time, this.publicVisible = false});
  final String src;
  final int day;
  final String caption;
  final String time;
  final bool publicVisible;
}

class JournalEntry {
  JournalEntry({required this.title, required this.text, this.photos = const []});
  String title;
  String text;
  List<String> photos;
}

/// Kunci stop untuk membandingkan jadwal: tempat katalog lewat [Stop.placeId], selain itu
/// nama (huruf kecil, spasi dirapikan) ditambah titik yang dibulatkan 4 desimal (sekitar 11 m).
String stopKey(Stop s) {
  if (s.placeId != null) return 'p:${s.placeId}';
  final name = s.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return s.hasPoint ? 'n:$name@${s.lat!.toStringAsFixed(4)},${s.lng!.toStringAsFixed(4)}' : 'n:$name';
}

/// Apakah [plan] berbeda dari patokan [base] (kunci [stopKey] per hari): ada stop yang ditambah,
/// dihapus, atau diganti di salah satu hari. Jam, biaya, catatan, dan urutan dalam satu hari tidak
/// dihitung; memindah stop ke hari lain dihitung. Hari yang tidak ada dianggap kosong.
bool stopsChanged(List<List<String>> base, List<List<Stop>> plan) {
  final n = base.length > plan.length ? base.length : plan.length;
  for (var d = 0; d < n; d++) {
    final a = [...d < base.length ? base[d] : const <String>[]]..sort();
    final b = [if (d < plan.length) for (final s in plan[d]) stopKey(s)]..sort();
    if (a.length != b.length) return true;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return true;
    }
  }
  return false;
}

/// Satu stop di jadwal asal: kunci ([stopKey]) dan jamnya saat diadopsi.
class OriginStop {
  const OriginStop(this.key, this.start, this.end);
  OriginStop.of(Stop s) : this(stopKey(s), s.start, s.end);
  final String key;
  final String start;
  final String end;
}

/// Itinerary asal saat trip diadopsi. Tidak ikut berubah walau itinerary asal diedit atau dihapus.
/// Null untuk trip lama (diadopsi sebelum ada snapshot) dan trip contoh.
class TripOrigin {
  const TripOrigin({
    required this.itineraryId,
    required this.title,
    required this.creatorId,
    required this.creatorName,
    required this.creatorHandle,
    required this.creatorTint,
    required this.adoptedAt,
    required this.days,
  });

  /// Snapshot [it] sebanyak [days] hari (hari tanpa jadwal tersimpan sebagai daftar kosong).
  factory TripOrigin.of(Itinerary it, {required DateTime at, required int days}) => TripOrigin(
    itineraryId: it.id,
    title: it.title,
    creatorId: it.creator.id,
    creatorName: it.creator.name,
    // Username akun yang sudah dihapus tidak ikut disalin.
    creatorHandle: shownHandle(it.creator.id, it.creator.handle),
    creatorTint: it.creator.tint,
    adoptedAt: at,
    days: [
      for (var d = 0; d < days; d++) [if (d < it.plan.length) for (final s in it.plan[d]) OriginStop.of(s)],
    ],
  );

  final String itineraryId;
  final String title;
  final String creatorId;
  final String creatorName;
  final String creatorHandle;
  final int creatorTint;
  final DateTime adoptedAt;
  final List<List<OriginStop>> days;
}

class Trip {
  Trip({
    required this.id,
    required this.title,
    required this.city,
    required this.region,
    required this.start,
    required this.cover,
    required this.plan,
    this.from,
    this.origin,
    this.fromId,
    this.desc = '',
    List<String>? dayTitles,
    List<Member>? members,
    List<Expense>? expenses,
    List<PackGroup>? packing,
    Set<String>? packChecked,
    Map<String, String>? checkins,
    List<TripPhoto>? photos,
    Map<int, JournalEntry>? journal,
    this.story = '',
    this.offline = false,
    this.offlineSize = 0,
    this.syncedAt,
    this.remindDayBefore = true,
    this.remindEach = true,
    this.remindOffset = 30,
    this.seedPlaces,
    this.seedVisited,
    this.seedSpending,
    this.recapNote,
    this.ownerId,
    this.version = 0,
  }) : dayTitles = dayTitles ?? [],
       members = members ?? [],
       expenses = expenses ?? [],
       packing = packing ?? [],
       // Belum ada centang pribadi: pakai centang format lama (lihat [PackItem.legacyDone]).
       packChecked = packChecked ?? {for (final g in packing ?? const <PackGroup>[]) for (final i in g.items) if (i.legacyDone) i.id},
       checkins = checkins ?? {},
       photos = photos ?? [],
       journal = journal ?? {};

  final String id;

  /// UID pemilik trip. Null untuk data lama dan data contoh (dianggap milik akun yang sedang masuk).
  String? ownerId;

  /// Versi dokumen di server saat trip dimuat atau terakhir disimpan.
  /// Dipakai untuk menolak simpan kalau trip sudah diubah orang lain (naik +1 setiap simpan).
  int version;
  String title;
  String city;
  String region;
  DateTime? start;
  String? cover;
  List<List<Stop>> plan;
  Itinerary? from;

  /// Snapshot itinerary asal saat diadopsi (lihat [TripOrigin]). Null untuk trip lama.
  TripOrigin? origin;

  /// Id itinerary asal, tetap ada walau [from] belum ketemu (di luar feed) atau sudah dihapus.
  String? fromId;
  String desc;
  List<String> dayTitles;
  List<Member> members;

  /// Pengeluaran format lama (lihat [Expense]). Jangan ditambah: catat lewat [split].
  List<Expense> expenses;

  /// Split budget (pengeluaran, peserta tambahan, pelunasan) dari subkoleksi trip. Bukan isi dokumen trip.
  final SplitData split = SplitData();
  List<PackGroup> packing;

  /// Centang packing list milik akun yang sedang masuk (id barang). Bukan bagian isi trip: setiap anggota,
  /// termasuk viewer, punya centangnya sendiri di trips/{tripId}/packChecks/{uid}. Id barang yang sudah
  /// dihapus diabaikan saat menghitung.
  final Set<String> packChecked;

  bool isPacked(PackItem i) => packChecked.contains(i.id);
  Iterable<PackItem> get packItems => packing.expand((g) => g.items);
  int get packCount => packItems.length;
  int get packedCount => packItems.where(isPacked).length;

  /// Kunci "hari-indeks" -> jam check-in, misalnya "0-1": "09.42".
  Map<String, String> checkins;
  List<TripPhoto> photos;
  Map<int, JournalEntry> journal;
  String story;
  bool offline;
  int offlineSize;
  String? syncedAt;
  bool remindDayBefore;
  bool remindEach;
  int remindOffset;
  /// Tanda lunas format lama ("Nama>Nama"). Hanya dibaca dan diteruskan; pelunasan baru ada di [split].
  final Set<String> settled = {};

  // Ringkasan dari data contoh untuk trip lama yang jadwal lengkapnya tidak tersimpan.
  int? seedPlaces;
  int? seedVisited;
  int? seedSpending;

  /// Kutipan catatan untuk recap: (nomor hari, isi).
  (int, String)? recapNote;

  int get days => plan.length;
  DateTime? get end => start?.add(Duration(days: days - 1));
  String? get dates => start == null ? null : dateRange(start!, end!);
  DateTime? dayDate(int d) => start?.add(Duration(days: d));

  TripStatus statusOn(DateTime today) {
    if (start == null) return TripStatus.draft;
    final t = DateTime(today.year, today.month, today.day);
    if (t.isBefore(start!)) return TripStatus.diadopsi;
    if (t.isAfter(end!)) return TripStatus.selesai;
    return TripStatus.berjalan;
  }

  int places() => seedPlaces ?? plan.fold(0, (a, d) => a + d.length);
  int visited() => seedVisited ?? checkins.length;
  int spending() => seedSpending ?? expenseTotal;

  /// Total split budget (catatan baru ditambah data lama yang belum dipindah).
  int get expenseTotal => SplitBook.of(this).total;
  bool isChecked(int day, int i) => checkins.containsKey('$day-$i');
  int dayCost(int d) => plan[d].fold(0, (a, s) => a + s.cost);

  String dayTitle(int d) => d < dayTitles.length && dayTitles[d].isNotEmpty ? dayTitles[d] : 'Hari ${d + 1}';
}

class Review {
  Review({
    required this.name,
    required this.tint,
    required this.stars,
    required this.date,
    required this.text,
    this.uid,
    this.verified = false,
    this.createdAt,
    this.tripId,
  });
  final String name;
  final int tint;
  final int stars;

  /// Bulan trip, misalnya "Okt 2026".
  final String date;
  final String text;

  /// Akun penulis. Null untuk ulasan contoh bawaan.
  final String? uid;

  /// Penulis sudah check-in di lebih dari separuh tempat itinerary ini.
  final bool verified;
  final DateTime? createdAt;

  /// Trip penulis yang diadopsi dari itinerary ini. Dicek oleh security rules.
  final String? tripId;
}

class Comment {
  Comment({
    required this.name,
    required this.tint,
    required this.time,
    required this.text,
    this.creator = false,
    this.replyTo,
    this.id,
    this.uid,
    this.createdAt,
    Set<String>? likedBy,
    this.edited = false,
  }) : likedBy = likedBy ?? {};
  final String name;
  final int tint;
  final String time;

  /// Bisa diubah penulisnya (lalu ditandai [edited]).
  String text;
  final bool creator;
  final String? replyTo;

  /// Id dokumen dan akun penulis. Null untuk komentar contoh bawaan.
  final String? id;
  final String? uid;
  final DateTime? createdAt;

  /// Akun yang menyukai komentar ini.
  final Set<String> likedBy;
  bool edited;
}

/// Angka gabungan satu itinerary yang disimpan di server (like, dilihat, rating).
class SocialStats {
  const SocialStats({this.likes = 0, this.views = 0, this.ratingSum = 0, this.ratingCount = 0});
  final int likes;
  final int views;
  final int ratingSum;
  final int ratingCount;
}

/// Apakah akun ini boleh menulis ulasan untuk sebuah itinerary.
class ReviewAccess {
  const ReviewAccess({this.trip, this.reason, this.visited = 0, this.places = 0});

  /// Trip yang diadopsi dari itinerary ini dan sudah dijalankan. Null = belum boleh menulis.
  final Trip? trip;

  /// Alasan belum boleh menulis ulasan (untuk ditampilkan).
  final String? reason;
  final int visited;
  final int places;

  bool get allowed => trip != null;

  /// Label "Terverifikasi": sudah check-in di lebih dari separuh tempat (README: "sebagian besar tempat").
  bool get verified => places > 0 && visited * 2 > places;
}

enum TxStatus {
  berhasil('Berhasil'),
  gagal('Gagal'),
  pending('Pending');

  const TxStatus(this.label);
  final String label;
}

/// Tiket yang bisa dibeli di sebuah tempat wisata (lib/data/places.dart). Hanya tiket yang jadi
/// transaksi; sewa, pemandu, dan souvenir cukup ditulis di deskripsi tempat (`Place.extras`).
class Offer {
  const Offer(this.id, this.name, this.price, this.unit, [this.desc]);
  final String id;
  final String name;
  final int price;

  /// Satuan harga, misalnya "orang", "kotak", "motor".
  final String unit;
  final String? desc;
}

class OrderLine {
  const OrderLine(this.offer, this.qty);

  /// Salinan data katalog saat dibeli, supaya riwayat tidak berubah kalau harga katalog diganti.
  final Offer offer;
  final int qty;
  int get total => offer.price * qty;
}

/// Pesanan tiket di satu tempat wisata, atau pembelian satu itinerary berbayar ([itineraryId]).
class Transaction {
  Transaction({
    required this.id,
    required this.placeId,
    required this.placeName,
    required this.city,
    this.photo,
    required this.lines,
    this.visitDate,
    this.tripId,
    required this.date,
    required this.method,
    required this.status,
    this.gateway = 'simulasi',
    this.payUrl,
    this.itineraryId,
  });
  final String id;

  /// Kosong untuk pembelian itinerary ([itineraryId]).
  final String placeId;
  final String placeName;
  final String city;
  final String? photo;
  final List<OrderLine> lines;

  /// Hari berlaku tiket. Null hanya untuk data lama yang belum menyimpan tanggal.
  final DateTime? visitDate;

  /// Trip yang memuat tempat ini, kalau pesanan dibuat dari trip.
  final String? tripId;
  final DateTime date;

  /// Metode bayar. Untuk Midtrans diisi server setelah pengguna memilih (QRIS, Transfer Bank, ...).
  String method;
  TxStatus status;

  /// 'simulasi' (tombol bayar langsung berhasil) atau 'midtrans' (status hanya diubah server).
  final String gateway;

  /// Halaman pembayaran Midtrans (Snap) untuk pesanan ini, kalau sudah dibuat.
  String? payUrl;

  bool get viaMidtrans => gateway == 'midtrans';

  /// Pembelian itinerary berbayar (bukan tiket tempat wisata). [placeName] berisi judul itinerary.
  final String? itineraryId;
  bool get isItinerary => itineraryId != null;

  /// Dokumen pesanan sudah ada di Firestore (tidak disimpan di dokumen). Pesanan yang dimuat dari
  /// server dianggap sudah tersimpan, jadi Midtrans tidak perlu membaca dulu sebelum menulis.
  bool savedRemote = false;

  /// Penyimpanan pernah dicoba (mungkin berhasil walau balasannya tidak sempat diterima).
  bool saveTried = false;

  int get amount => lines.fold(0, (a, l) => a + l.total);
  int get count => lines.fold(0, (a, l) => a + l.qty);

  /// "2 Tiket masuk, 1 Tiket sendratari Ramayana".
  String get summary => lines.map((l) => '${l.qty} ${l.offer.name}').join(', ');
}

enum NotifKind { reminder, invite, payment, departure, like, comment }

/// Aktivitas di halaman Notifikasi dari server (dibuat backend): 'like', 'comment', 'follow', 'payment'.
class Activity {
  Activity({
    required this.id,
    required this.kind,
    required this.at,
    this.actorId = '',
    this.actorName = '',
    this.itineraryId,
    this.itineraryTitle,
    this.text,
    this.orderId,
    this.status,
    this.read = false,
  });
  final String id;
  final String kind;
  final DateTime at;
  final String actorId;
  final String actorName;
  final String? itineraryId;
  final String? itineraryTitle;

  /// Potongan komentar, atau rincian pembayaran.
  final String? text;
  final String? orderId;
  final String? status;
  bool read;
}

class AppNotification {
  AppNotification({
    required this.id,
    required this.kind,
    required this.icon,
    required this.lead,
    required this.text,
    required this.time,
    required this.today,
    this.unread = false,
    this.inviteState,
  });
  final String id;
  final NotifKind kind;
  final String icon;
  final String lead; // bagian tebal di awal
  final String text;
  final String time;
  final bool today;
  bool unread;
  String? inviteState; // null = belum dijawab, 'Diterima', 'Ditolak'
}

/// Undangan trip bersama: dokumen invites/{tripId}_{toUid}.
/// status: 'pending' (menunggu), 'accepted' (bergabung), 'declined' (ditolak).
class TripInvite {
  TripInvite({
    required this.tripId,
    required this.tripTitle,
    required this.fromUid,
    required this.fromName,
    required this.toUid,
    required this.role,
    this.status = 'pending',
    this.toName = '',
    this.toHandle = '',
    this.toTint = 0,
    this.createdAt,
  });
  final String tripId;
  final String tripTitle;
  final String fromUid;
  final String fromName;
  final String toUid;
  final MemberRole role;
  final String status;

  /// Untuk tampilan di halaman Anggota pemilik (nama dan username yang diundang).
  final String toName;
  final String toHandle;
  final int toTint;
  final DateTime? createdAt;

  String get id => docId(tripId, toUid);
  bool get pending => status == 'pending';

  static String docId(String tripId, String toUid) => '${tripId}_$toUid';
}

class LocalTip {
  LocalTip({required this.icon, required this.title, required this.text, required this.body, this.photo, this.author, this.updated});
  final String icon;
  final String title;
  final String text;
  final List<String> body;
  final String? photo;
  final Creator? author;
  final String? updated;
}

class Person {
  Person(this.name, this.handle, this.tint, [this.id = '']);
  final String id; // uid akun
  final String name;
  final String handle;
  final int tint;
}

/// Permintaan pertemanan yang masuk. Pertemanan dua arah: baru jadi teman setelah diterima.
class FriendRequest {
  FriendRequest({required this.from, required this.at});
  final Person from;
  final DateTime at;
}

/// Hubungan akun ini dengan akun lain.
enum FriendState { none, sent, incoming, friend }

/// Kutipan pesan yang dibalas: id, pengirim, dan ringkasan isinya.
class ChatReply {
  const ChatReply({required this.id, required this.from, required this.text});
  final String id;
  final String from;
  final String text;

  Map<String, dynamic> toMap() => {'id': id, 'from': from, 'text': text};

  static ChatReply? fromMap(Object? m) =>
      m is Map ? ChatReply(id: '${m['id'] ?? ''}', from: '${m['from'] ?? ''}', text: '${m['text'] ?? ''}') : null;
}

/// Itinerary yang dibagikan lewat chat: salinan kecil supaya kartunya tetap tampil walau
/// itinerary aslinya belum dimuat.
class SharedItinerary {
  const SharedItinerary({required this.id, required this.title, required this.city, required this.days, required this.handle, this.cover});
  final String id;
  final String title;
  final String city;
  final int days;
  final String handle;
  final String? cover;

  Map<String, dynamic> toMap() => {'id': id, 'title': title, 'city': city, 'days': days, 'handle': handle, 'cover': ?cover};

  static SharedItinerary? fromMap(Object? m) => m is Map
      ? SharedItinerary(
          id: '${m['id'] ?? ''}',
          title: '${m['title'] ?? ''}',
          city: '${m['city'] ?? ''}',
          days: (m['days'] as num?)?.toInt() ?? 0,
          handle: '${m['handle'] ?? ''}',
          cover: m['cover'] as String?,
        )
      : null;
}

/// Keadaan pesan milik sendiri sebelum diterima server.
enum SendState { sent, sending, failed }

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.from,
    required this.text,
    required this.at,
    this.photo,
    this.audio,
    this.duration,
    this.reply,
    this.itinerary,
    Map<String, String>? reactions,
    this.state = SendState.sent,
  }) : reactions = reactions ?? {};
  final String id;

  /// uid pengirim.
  final String from;
  final String text;
  final DateTime at;

  /// Foto: alamat Cloudinary, atau kunci `mem:` selama masih diunggah.
  final String? photo;

  /// Pesan suara: alamat Cloudinary, atau path file di HP selama masih diunggah.
  final String? audio;

  /// Panjang pesan suara dalam detik.
  final int? duration;

  final ChatReply? reply;

  /// Itinerary yang dibagikan (kartu di chat).
  final SharedItinerary? itinerary;

  /// Reaksi emoji per uid.
  final Map<String, String> reactions;

  SendState state;

  bool get isPhoto => photo != null;
  bool get isVoice => audio != null;

  /// Isi singkat untuk kutipan balasan, notifikasi, dan kotak masuk.
  String get summary => isPhoto ? 'Foto' : (isVoice ? 'Pesan suara' : (itinerary != null ? 'Membagikan itinerary' : text));
}

/// Satu hiasan di cerita: teks atau stiker. Posisi [x], [y] relatif terhadap bingkai cerita (0..1),
/// [scale] dan [rotation] (radian) dari cubitan dua jari. Isi tergantung [type]:
/// - 'text': text, color (ARGB), bg (bool)
/// - 'location': place
/// - 'mention': uid, name
/// - 'question': prompt
/// - 'poll': question, options (2 teks)
/// - 'slider': question, emoji
/// - 'countdown': title, at (ms)
/// - 'weather': temp, label, icon, city
/// - 'time': text
/// - 'hashtag': tag
/// - 'emoji': emoji
/// - 'itinerary': id, title, city, days
class StoryItem {
  StoryItem({required this.type, this.x = .5, this.y = .45, this.scale = 1, this.rotation = 0, Map<String, dynamic>? data}) : data = data ?? {};
  final String type;
  double x;
  double y;
  double scale;
  double rotation;
  final Map<String, dynamic> data;

  String str(String k) => '${data[k] ?? ''}';

  Map<String, dynamic> toMap() => {'type': type, 'x': x, 'y': y, 'scale': scale, 'rotation': rotation, 'data': data};

  static StoryItem? fromMap(Object? m) {
    if (m is! Map || m['type'] is! String) return null;
    double n(Object? v, double d) => v is num ? v.toDouble() : d;
    return StoryItem(
      type: m['type'] as String,
      x: n(m['x'], .5),
      y: n(m['y'], .45),
      scale: n(m['scale'], 1),
      rotation: n(m['rotation'], 0),
      data: {for (final e in ((m['data'] as Map?) ?? const {}).entries) '${e.key}': e.value},
    );
  }
}

/// Cerita (story): foto (atau latar warna) dengan teks, stiker, dan keterangan; terlihat 24 jam.
/// [audience] 'all' = teman dan pengikut, 'friends' = Teman Dekat (hanya teman).
class Story {
  Story({
    required this.id,
    required this.uid,
    required this.name,
    required this.photo,
    required this.at,
    this.handle = '',
    this.tint = 0,
    this.text = '',
    this.background,
    this.audience = 'all',
    List<StoryItem>? items,
    DateTime? expiresAt,
  }) : items = items ?? [],
       expiresAt = expiresAt ?? at.add(storyLife);

  static const storyLife = Duration(hours: 24);

  final String id;
  final String uid;
  final String name;
  final String handle;
  final int tint;

  /// Alamat Cloudinary (atau nama foto contoh, atau kunci `mem:` tanpa server). Kosong = cerita teks.
  final String photo;

  /// Keterangan di bawah cerita.
  final String text;

  /// Warna latar (ARGB) untuk cerita tanpa foto.
  final int? background;
  final String audience;
  final List<StoryItem> items;
  final DateTime at;
  final DateTime expiresAt;

  bool get closeFriends => audience == 'friends';
}

/// Tanggapan penonton pada stiker interaktif cerita.
class StoryVote {
  const StoryVote({required this.uid, this.poll, this.slider});
  final String uid;

  /// Pilihan polling (0 atau 1).
  final int? poll;

  /// Nilai slider emoji (0..1).
  final double? slider;
}

/// Status aktif teman: sedang membuka aplikasi, atau kapan terakhir aktif.
class Presence {
  const Presence({required this.online, this.at});
  final bool online;
  final DateTime? at;
}
