import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/format.dart';
import 'models.dart';
import 'itinerary_repository.dart';
import 'seed.dart';
import 'services.dart';


/// Gagal menyimpan karena perangkat offline (simulasi panggilan ke server).
class OfflineException implements Exception {
  const OfflineException();
}

class CityInfo {
  const CityInfo(this.name, this.photo, this.match);
  final String name;
  final String photo;
  final bool Function(Itinerary) match;
}

/// State aplikasi di memori. Belum ada backend: semua data berasal dari [Seed],
/// lalu berubah sesuai aksi pengguna selama aplikasi berjalan.
class AppState extends ChangeNotifier {
    AppState(this._prefs, {DateTime? now, bool watchNetwork = true, this.repo}) : seed = Seed(now ?? DateTime.now()) {
    me = seed.me;
    itineraries = [...seed.itineraries];
    drafts = [...seed.drafts];
    trips = [...seed.trips];
    comments = {
      for (final e in seed.comments.entries) e.key: [...e.value],
    };
    transactions = [...seed.transactions];
    notifications = [...seed.notifications];
    recentSearches = _prefs?.getStringList('recentSearches') ?? [...Seed.recentSearches];
    onboarded = _prefs?.getBool('onboarded') ?? false;
    loggedIn = _prefs?.getBool('loggedIn') ?? false;
    interests = (_prefs?.getStringList('interests') ?? ['Kuliner', 'Budaya']).toSet();
    final saved = _prefs?.getString('accounts');
    if (saved != null) {
      _accounts.addAll((jsonDecode(saved) as Map).cast<String, String>());
    }
    if (watchNetwork) {
      // Plugin koneksi bisa tidak tersedia (tes, platform tertentu): anggap online.
      try {
        _netSub = Network.watch().listen((v) {
          if (v != online) {
            online = v;
            notifyListeners();
          }
        }, onError: (_) {});
        Network.check()
            .then((v) {
              online = v;
              notifyListeners();
            })
            .catchError((_) {});
      } catch (_) {}
    }
  }

  final SharedPreferences? _prefs;
  final ItineraryRepository? repo;
  final Seed seed;
  StreamSubscription<bool>? _netSub;

  DateTime get today => seed.today;
  bool online = true;

  // ---------------- akun ----------------
  late bool onboarded;
  late bool loggedIn;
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

  void _setLoggedIn(bool v) {
    loggedIn = v;
    _prefs?.setBool('loggedIn', v);
    notifyListeners();
  }

  // ---------------- profil ----------------
  late Creator me;

  void updateProfile({required String name, required String username, required String bio}) {
    me
      ..name = name.trim()
      ..handle = '@${username.trim()}'
      ..bio = bio.trim();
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
  List<Itinerary> trending() {
    final list = [...published];
    double score(Itinerary x) {
      final age = today.difference(x.publishedAt).inDays.clamp(1, 3650);
      return x.adopted / age * (x.tags.any(interests.contains) ? 1.5 : 1);
    }

    list.sort((a, b) => score(b).compareTo(score(a)));
    return list;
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

  /// Ambil feed. Tanpa repository (belum ada Firebase), memakai data contoh seperti sebelumnya.
  Future<void> loadFeed() async {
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
  Future<bool> refreshItinerary(Itinerary it) async {
    final r = repo;
    if (r == null || it.id.startsWith('draft-')) return true;
    try {
      final fresh = await r.fetchOne(it.id, _creatorFor).timeout(const Duration(seconds: 8));
      if (fresh == null) return false;
      it
        ..title = fresh.title
        ..desc = fresh.desc
        ..days = fresh.days
        ..plan = fresh.plan
        ..dayTitles = fresh.dayTitles
        ..price = fresh.price
        ..rating = fresh.rating
        ..reviews = fresh.reviews;
      notifyListeners();
    } catch (_) {}
    return true;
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
    notifyListeners();
    return on;
  }

  void restoreWish(String id) {
    wishlist.add(id);
    notifyListeners();
  }

  bool isFollowing(Creator c) => following.contains(c.id);

  void toggleFollow(Creator c) {
    if (following.remove(c.id)) {
      c.followers--;
    } else {
      following.add(c.id);
      c.followers++;
    }
    notifyListeners();
  }

  void toggleLike(Itinerary it) {
    if (liked.remove(it.id)) {
      it.likes--;
    } else {
      liked.add(it.id);
      it.likes++;
    }
    notifyListeners();
  }

  // ---------------- ulasan dan komentar ----------------
  late Map<String, List<Comment>> comments;

  List<Review> reviewsOf(Itinerary it) => it.id == 'medan' ? seed.reviews : const [];
  Map<int, int>? ratingDistOf(Itinerary it) => it.id == 'medan' ? Seed.ratingDist : null;
  List<Comment> commentsOf(Itinerary it) => comments[it.id] ?? const [];

  void addComment(Itinerary it, String text, {String? replyTo}) {
    comments
        .putIfAbsent(it.id, () => [])
        .add(Comment(name: me.name, tint: me.tint, time: 'Baru saja', text: text.trim(), creator: it.creator == me, replyTo: replyTo));
    notifyListeners();
  }

  // ---------------- pembelian ----------------
  final Set<String> purchased = {};
  late List<Transaction> transactions;

  bool canOpen(Itinerary it) => !it.isPaid || purchased.contains(it.id) || it.creator == me;

  /// Buat transaksi baru berstatus pending (pembayaran simulasi).
  Transaction startPayment(Itinerary it, String method) {
    final now = DateTime.now();
    final tx = Transaction(
      id: Seed.trxId(now, (1000 + transactions.length * 37 % 9000).toString().padLeft(4, '0')),
      item: it,
      date: now,
      method: method,
      amount: it.price,
      status: TxStatus.pending,
    );
    transactions.insert(0, tx);
    notifyListeners();
    return tx;
  }

  void completePayment(Transaction tx, {bool success = true}) {
    tx.status = success ? TxStatus.berhasil : TxStatus.gagal;
    if (success) purchased.add(tx.item.id);
    notifyListeners();
  }

  int get revenue => mine.fold(0, (a, x) => a + x.price * salesOf(x));
  int salesOf(Itinerary x) => x.id == 'samosirmotor' ? Seed.monthly.fold(0, (a, m) => a + m.$2) : (x.isPaid ? x.adopted : 0);
  int get totalAdopt => mine.fold(0, (a, x) => a + x.adopted);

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
      dayTitles: [...it.dayTitles],
      plan: it.plan.length >= it.days ? copyPlan(it.plan) : [...copyPlan(it.plan), for (var i = it.plan.length; i < it.days; i++) <Stop>[]],
      members: [Member(name: me.name, handle: me.handle, role: MemberRole.owner, tint: me.tint)],
      remindDayBefore: remindDayBefore,
      remindEach: remindEach,
      remindOffset: offset,
      offline: offline,
      offlineSize: offline ? 6 + it.places : 0,
      syncedAt: offline ? fromMinutes(DateTime.now().hour * 60 + DateTime.now().minute) : null,
    );
    trips.insert(0, t);
    it.adopted++;
    notifyListeners();
    return t;
  }

  /// Simpan jadwal hasil Customize. Gagal kalau offline (perubahan tetap di layar).
  Future<void> saveTripPlan(Trip t, List<List<Stop>> plan, List<String> titles) async {
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!online) throw const OfflineException();
    t.plan = plan;
    t.dayTitles = titles;
    notifyListeners();
  }

  void touch() => notifyListeners();

  void checkIn(Trip t, int day, int i) {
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

  void addExpense(Trip t, Expense e) {
    t.expenses.add(e);
    notifyListeners();
  }

  void removeExpense(Trip t, Expense e) {
    t.expenses.remove(e);
    notifyListeners();
  }

  void addPhoto(Trip t, TripPhoto p) {
    t.photos.add(p);
    notifyListeners();
  }

  void inviteMember(Trip t, String handle, MemberRole role) {
    final h = handle.trim().startsWith('@') ? handle.trim() : '@${handle.trim()}';
    final name = h.substring(1);
    t.members.add(
      Member(name: name, handle: h, role: role, tint: t.members.length % 6, joined: '${today.day} ${monthsShort[today.month - 1]} ${today.year}'),
    );
    notifyListeners();
  }

  void removeMember(Trip t, Member m) {
    t.members.remove(m);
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

  void deleteDraft(Itinerary d) {
    drafts.remove(d);
    notifyListeners();
  }

  void publish(Itinerary d) {
    drafts.remove(d);
    d
      ..isDraft = false
      ..publishedAt = DateTime.now();
    itineraries.insert(0, d);
    notifyListeners();
  }

  // ---------------- notifikasi dan pencarian ----------------
  late List<AppNotification> notifications;
  late List<String> recentSearches;

  bool get hasUnread => notifications.any((n) => n.unread);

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
  final Map<String, bool> settings = {
    'remindEach': true,
    'remindDayBefore': true,
    'invites': true,
    'social': false,
    'payments': true,
    'autoDownload': true,
  };

  void setSetting(String key, bool v) {
    settings[key] = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _netSub?.cancel();
    super.dispose();
  }
}

/// Akses [AppState] dari widget: `AppScope.of(context)` (ikut rebuild) atau `AppScope.read(context)`.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
