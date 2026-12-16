import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../data/places.dart';
import '../../data/profile_directory.dart' show handleOrName;

/// Data aplikasi yang boleh dibaca chatbot Tunas. Hanya itinerary yang sudah terbit, katalog tempat
/// wisata, dan trip milik akun yang sedang masuk. Setiap fungsi mengembalikan peta sederhana
/// (siap dikirim ke Gemini sebagai hasil pemanggilan fungsi).
class TunasTools {
  TunasTools(this.app);
  final AppState app;

  static String _norm(String s) => s.toLowerCase().trim();
  static bool _has(String text, String q) => q.isEmpty || _norm(text).contains(_norm(q));

  static String _clip(String s, int n) => s.length <= n ? s : '${s.substring(0, n).trimRight()}...';

  Map<String, Object?> _itinerarySummary(Itinerary it) => {
    'id': it.id,
    'judul': it.title,
    'kota': it.city,
    'wilayah': it.region,
    'hari': it.days,
    'jumlah_tempat': it.places,
    'estimasi_biaya_per_orang': it.estimate,
    // Berbayar: Hari 1 terbuka, hari lain terbuka setelah dibeli di aplikasi.
    'harga_itinerary': it.isPaid ? it.price : 'gratis',
    'rating': it.rating,
    'suka': it.likes,
    'diadopsi': it.adopted,
    'creator': handleOrName(it.creator.id, it.creator.handle, it.creator.name),
    'tag': it.tags,
    'deskripsi': _clip(it.desc, 160),
  };

  /// Itinerary terbit, disaring kota, kata kunci, jumlah hari, dan budget. Paling banyak 5, terpopuler dulu.
  Map<String, Object?> cariItinerary({String kota = '', String kataKunci = '', int? maksHari, int? maksBudget}) {
    final list =
        app.itineraries.where((it) {
          if (it.isDraft) return false;
          if (!_has('${it.city} ${it.region} ${it.title}', kota)) return false;
          if (kataKunci.isNotEmpty) {
            final stops = it.plan.expand((d) => d).map((s) => s.name).join(' ');
            if (!_has('${it.title} ${it.desc} ${it.tags.join(' ')} $stops', kataKunci)) return false;
          }
          if (maksHari != null && it.days > maksHari) return false;
          if (maksBudget != null && (it.estimate ?? 0) > maksBudget) return false;
          return true;
        }).toList()..sort((a, b) => (b.likes + b.adopted * 3).compareTo(a.likes + a.adopted * 3));
    return {
      'jumlah_ditemukan': list.length,
      'itinerary': [for (final it in list.take(5)) _itinerarySummary(it)],
    };
  }

  /// Jadwal lengkap satu itinerary per hari.
  Map<String, Object?> detailItinerary(String id) {
    final it = app.itineraries.where((x) => x.id == id && !x.isDraft).firstOrNull;
    if (it == null) return {'error': 'Itinerary dengan id itu tidak ditemukan.'};
    return {
      ..._itinerarySummary(it),
      'deskripsi': it.desc,
      'jadwal': [
        for (var d = 0; d < it.plan.length; d++)
          {
            'hari': d + 1,
            'judul_hari': it.dayTitle(d),
            if (it.lockedOn(d) > 0) 'terkunci': '${it.lockedOn(d)} tempat, terbuka setelah itinerary dibeli',
            'tempat': [
              for (final s in it.plan[d]) {'mulai': s.start, 'selesai': s.end, 'nama': s.name, 'kategori': s.cat.label, 'biaya': s.cost},
            ],
          },
      ],
    };
  }

  /// Tempat wisata dari katalog aplikasi: jam buka dan harga tiket. Paling banyak 8.
  Map<String, Object?> cariTempatWisata({String kota = '', String kataKunci = ''}) {
    final list = placeCatalog
        .where((p) => _has('${p.city} ${p.region}', kota) && _has('${p.name} ${p.desc} ${p.cat.label}', kataKunci))
        .toList();
    return {
      'jumlah_ditemukan': list.length,
      'tempat': [
        for (final p in list.take(8))
          {
            'id': p.id,
            'nama': p.name,
            'kota': p.city,
            'kategori': p.cat.label,
            'jam_buka': p.hours == null ? 'tidak ada jam buka khusus' : '${p.hours!.$1} sampai ${p.hours!.$2}',
            'tiket': [
              for (final o in p.offers) {'nama': o.name, 'harga': o.price, 'satuan': o.unit},
            ],
            'deskripsi': _clip(p.desc, 140),
          },
      ],
    };
  }

  /// Trip milik akun yang sedang masuk (hasil adopt), dengan status dan tanggalnya.
  Map<String, Object?> tripSaya() {
    if (!app.loggedIn) return {'error': 'Pengguna belum masuk akun, jadi trip tidak bisa dibaca.'};
    return {
      'jumlah': app.trips.length,
      'trip': [
        for (final t in app.trips)
          {
            'judul': t.title,
            'kota': t.city,
            'status': app.statusOf(t).label,
            'mulai': t.start == null ? 'belum diatur' : '${t.start!.day}-${t.start!.month}-${t.start!.year}',
            'hari': t.plan.length,
            'jumlah_check_in': t.checkins.length,
          },
      ],
    };
  }
}
