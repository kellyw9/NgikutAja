import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter/foundation.dart' show VoidCallback, debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/app_state.dart';
import '../../data/models.dart';
import 'data_service.dart';
import 'offline_trips.dart';
import 'photo_codec.dart';

typedef _Json = Map<String, dynamic>;

/// Simpan draft itinerary dan trip (hasil adopt) di users/{uid}/drafts dan users/{uid}/trips.
/// Setiap AppState berubah, hanya dokumen yang isinya berbeda yang ditulis ulang.
class TripStore {
  TripStore._(this.app, this.uid, this._db);
  final AppState app;
  final String uid;
  final fs.FirebaseFirestore _db;

  /// Isi terakhir tiap dokumen, kunci "koleksi/id".
  final Map<String, String> _saved = {};

  /// Salinan offline di HP (lihat offline_trips.dart). Null kalau penyimpanan lokal tidak tersedia.
  SharedPreferences? _prefs;
  String? _offlineSaved;

  static TripStore? _active;
  static VoidCallback? _listener;

  fs.CollectionReference<_Json> _col(String name) => _db.collection('users').doc(uid).collection(name);

  /// Muat dari Firestore, lalu mulai menyimpan otomatis.
  static Future<void> start(AppState app, String uid, {fs.FirebaseFirestore? db}) async {
    if (_listener != null) _active?.app.removeListener(_listener!);
    final store = _active = TripStore._(app, uid, db ?? fs.FirebaseFirestore.instance);
    try {
      store._prefs = await SharedPreferences.getInstance();
    } catch (e) {
      debugPrint('Penyimpanan lokal tidak tersedia: $e');
    }
    final local = store._prefs == null ? const <String, _Json>{} : OfflineTrips.read(store._prefs!, uid);
    final failed = <Object>[];
    final drafts = await store._read('drafts', (id, m) => _draftFrom(id, m, app.me), failed);
    final trips = await store._read('trips', (id, m) => _tripFrom(id, m, app), failed);
    // Sudah logout atau ganti akun selama memuat: jangan terapkan, jangan menulis apa pun.
    if (_active != store || app.uid != uid || !app.loggedIn) return;
    if (failed.isNotEmpty) {
      // Jangan anggap daftar kosong: trip lama di server tetap utuh, dan bisa dimuat ulang.
      showSyncMessage('Trip dan draft belum bisa dimuat. ${serverReason(failed.first)}', error: failed.first, retry: () => start(app, uid, db: db));
    }
    // Trip yang disimpan offline tetap muncul walau Firestore tidak bisa dihubungi dan cache-nya kosong.
    // Kalau server (atau cache Firestore) punya versinya, versi itu yang dipakai.
    final known = trips.map((t) => t.id).toSet();
    for (final e in local.entries.where((e) => !known.contains(e.key))) {
      try {
        trips.add(_tripFrom(e.key, e.value, app));
      } catch (err) {
        debugPrint('Salinan offline ${e.key} tidak bisa dibaca: $err');
      }
    }
    app.applyStored(uid, drafts: drafts, trips: trips);
    app.addListener(_listener = store._save);
    store._save();
  }

  /// Berhenti menyimpan otomatis (dipakai tes).
  static void stop() {
    if (_listener != null) _active?.app.removeListener(_listener!);
    _listener = null;
    _active = null;
  }

  Future<List<T>> _read<T>(String name, T Function(String id, _Json m) parse, List<Object> failed) async {
    final result = <T>[];
    for (var attempt = 1; ; attempt++) {
      try {
        final snap = await _col(name).get().timeout(const Duration(seconds: 15));
        // Id memuat waktu pembuatan, jadi urutan terbalik = terbaru di atas.
        for (final d in snap.docs.reversed) {
          try {
            result.add(parse(d.id, d.data()));
            _saved['$name/${d.id}'] = jsonEncode(_sorted(d.data()));
          } catch (e) {
            debugPrint('Dokumen $name/${d.id} tidak bisa dibaca: $e');
          }
        }
        return result;
      } catch (e) {
        // Tepat setelah login, izin Firestore kadang belum mengikuti akun baru: coba lagi sebentar,
        // selama akun ini masih yang dipakai.
        if (attempt < 3 && isPermissionDenied(e) && _active == this && app.uid == uid && app.loggedIn) {
          await Future<void>.delayed(Duration(seconds: attempt));
          continue;
        }
        debugPrint('Gagal memuat $name: $e');
        failed.add(e);
        return result;
      }
    }
  }

  void _save() {
    // Setelah logout atau hapus akun, jangan menulis apa pun lagi atas nama akun ini.
    if (app.uid != uid || !app.loggedIn) return;
    final now = <String, _Json>{
      for (final d in app.drafts) 'drafts/${d.id}': _draftTo(d),
      for (final t in app.trips) 'trips/${t.id}': _tripTo(t),
    };
    for (final e in now.entries) {
      final text = jsonEncode(_sorted(e.value));
      if (_saved[e.key] == text) continue;
      _saved[e.key] = text;
      _write(e.key, _doc(e.key).set(e.value));
    }
    _saveOffline(now);
    for (final key in _saved.keys.where((k) => !now.containsKey(k)).toList()) {
      _saved.remove(key);
      // Draft yang dipublish dihapus bersama proses publish, supaya tidak hilang kalau publish gagal.
      final id = key.split('/').last;
      if (key.startsWith('drafts/') && app.itineraries.any((x) => x.id == id)) continue;
      _write(key, _doc(key).delete());
    }
  }

  void _saveOffline(Map<String, _Json> now) {
    final prefs = _prefs;
    if (prefs == null) return;
    final copy = {for (final t in app.trips.where((t) => t.offline)) t.id: now['trips/${t.id}']!};
    final text = jsonEncode(_sorted(copy));
    if (text == _offlineSaved) return;
    _offlineSaved = text;
    OfflineTrips.write(prefs, uid, copy).catchError((Object e) {
      _offlineSaved = null;
      debugPrint('Gagal menyimpan salinan offline: $e');
    });
  }

  fs.DocumentReference<_Json> _doc(String key) {
    final parts = key.split('/');
    return _col(parts.first).doc(parts.last);
  }

  void _write(String key, Future<void> job) {
    job.catchError((Object e) {
      _saved.remove(key); // coba lagi pada perubahan berikutnya
      debugPrint('Gagal menyimpan $key: $e');
    });
  }
}

/// Urutan field dari Firestore tidak tetap, jadi disamakan dulu sebelum dibandingkan.
Object? _sorted(Object? v) => switch (v) {
  Map map => {for (final k in map.keys.map((k) => '$k').toList()..sort()) k: _sorted(map[k])},
  List list => [for (final x in list) _sorted(x)],
  _ => v,
};

/// Membuat satu dokumen dengan satu jatah foto (batas dokumen Firestore 1 MiB).
_Json _withPhotos(_Json Function(PhotoBudget photos) build) => build(PhotoBudget());

// Firestore tidak menerima array di dalam array, jadi tiap hari dibungkus map.
List<_Json> _planTo(List<List<Stop>> plan, [PhotoBudget? photos]) => [
  for (final day in plan) {'stops': day.map((s) => stopToMap(s, photos)).toList()},
];

List<List<Stop>> _planFrom(Object? v) => [
  for (final day in _maps(v)) _maps(day['stops']).map(stopFromMap).toList(),
];

List<_Json> _maps(Object? v) => [for (final x in v as List? ?? const []) Map<String, dynamic>.from(x as Map)];

List<String> _strings(Object? v) => List<String>.from(v as List? ?? const []);

_Json _draftTo(Itinerary d) => _withPhotos((photos) => {
  'title': d.title,
  'city': d.city,
  'region': d.region,
  'days': d.days,
  'cover': d.cover,
  'coverData': encodePhoto(d.cover, photos),
  // Draft hanya dibaca pemiliknya, jadi path video di HP ikut disimpan sampai videonya terunggah.
  'video': d.video,
  'music': d.music?.toMap(),
  'tags': d.tags,
  'desc': d.desc,
  'dayTitles': d.dayTitles,
  'lodging': d.lodging,
  'plan': _planTo(d.plan, photos),
});

Itinerary _draftFrom(String id, _Json m, Creator me) => Itinerary(
  id: id,
  title: m['title'] as String,
  city: m['city'] as String,
  region: m['region'] as String,
  days: (m['days'] as num).toInt(),
  cover: restorePhoto(m['cover'] as String?, m['coverData'] as String?),
  video: m['video'] as String?,
  music: PostMusic.fromMap(m['music']),
  creator: me,
  tags: _strings(m['tags']),
  desc: m['desc'] as String,
  dayTitles: _strings(m['dayTitles']),
  lodging: (m['lodging'] as num).toInt(),
  plan: _planFrom(m['plan']),
  isDraft: true,
);

_Json _tripTo(Trip t) => _withPhotos((photos) => {
  'title': t.title,
  'city': t.city,
  'region': t.region,
  'start': t.start?.millisecondsSinceEpoch,
  'cover': t.cover,
  'coverData': encodePhoto(t.cover, photos),
  'fromId': t.from?.id,
  'desc': t.desc,
  'dayTitles': t.dayTitles,
  'plan': _planTo(t.plan, photos),
  'members': [
    for (final m in t.members) {'name': m.name, 'handle': m.handle, 'role': m.role.name, 'tint': m.tint, 'joined': m.joined},
  ],
  'expenses': [
    for (final e in t.expenses)
      {'id': e.id, 'name': e.name, 'cat': e.cat.name, 'amount': e.amount, 'by': e.by, 'day': e.day, 'time': e.time, 'receipt': e.receipt},
  ],
  'packing': [
    for (final g in t.packing)
      {
        'name': g.name,
        'items': [
          for (final i in g.items) {'name': i.name, 'done': i.done},
        ],
      },
  ],
  'checkins': t.checkins,
  'photos': [
    for (final p in t.photos) {'src': p.src, 'day': p.day, 'caption': p.caption, 'time': p.time, 'public': p.publicVisible},
  ],
  'journal': {
    for (final e in t.journal.entries) '${e.key}': {'title': e.value.title, 'text': e.value.text, 'photos': e.value.photos},
  },
  'story': t.story,
  'settled': t.settled.toList(),
  'offline': t.offline,
  'offlineSize': t.offlineSize,
  'syncedAt': t.syncedAt,
  'remindDayBefore': t.remindDayBefore,
  'remindEach': t.remindEach,
  'remindOffset': t.remindOffset,
});

Trip _tripFrom(String id, _Json m, AppState app) {
  final start = m['start'] as num?;
  final trip = Trip(
    id: id,
    title: m['title'] as String,
    city: m['city'] as String,
    region: m['region'] as String,
    start: start == null ? null : DateTime.fromMillisecondsSinceEpoch(start.toInt()),
    cover: restorePhoto(m['cover'] as String?, m['coverData'] as String?),
    from: app.itineraries.where((x) => x.id == m['fromId']).firstOrNull,
    desc: m['desc'] as String,
    dayTitles: _strings(m['dayTitles']),
    plan: _planFrom(m['plan']),
    members: [
      for (final x in _maps(m['members']))
        Member(
          name: x['name'] as String,
          handle: x['handle'] as String,
          role: MemberRole.values.byName(x['role'] as String),
          tint: (x['tint'] as num).toInt(),
          joined: x['joined'] as String?,
        ),
    ],
    expenses: [
      for (final x in _maps(m['expenses']))
        Expense(
          id: x['id'] as String,
          name: x['name'] as String,
          cat: ExpenseCat.values.byName(x['cat'] as String),
          amount: (x['amount'] as num).toInt(),
          by: x['by'] as String,
          day: (x['day'] as num).toInt(),
          time: x['time'] as String,
          receipt: x['receipt'] as String?,
        ),
    ],
    packing: [
      for (final g in _maps(m['packing']))
        PackGroup(g['name'] as String, [for (final i in _maps(g['items'])) PackItem(i['name'] as String, i['done'] as bool)]),
    ],
    checkins: Map<String, String>.from(m['checkins'] as Map? ?? const {}),
    photos: [
      for (final p in _maps(m['photos']))
        TripPhoto(
          src: p['src'] as String,
          day: (p['day'] as num).toInt(),
          caption: p['caption'] as String,
          time: p['time'] as String,
          publicVisible: p['public'] as bool,
        ),
    ],
    journal: {
      for (final e in (m['journal'] as Map? ?? const {}).entries)
        int.parse(e.key as String): JournalEntry(
          title: (e.value as Map)['title'] as String,
          text: (e.value as Map)['text'] as String,
          photos: _strings((e.value as Map)['photos']),
        ),
    },
    story: m['story'] as String,
    offline: m['offline'] as bool,
    offlineSize: (m['offlineSize'] as num).toInt(),
    syncedAt: m['syncedAt'] as String?,
    remindDayBefore: m['remindDayBefore'] as bool,
    remindEach: m['remindEach'] as bool,
    remindOffset: (m['remindOffset'] as num).toInt(),
  );
  trip.settled.addAll(_strings(m['settled']));
  return trip;
}
