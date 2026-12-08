import 'models.dart';

/// Tempat wisata di katalog NgikutAja. Datanya disusun tim (lihat [placeCatalog]).
class Place {
  const Place({
    required this.id,
    required this.name,
    required this.city,
    required this.region,
    required this.cat,
    required this.desc,
    this.lat,
    this.lng,
    this.photo,
    this.address,
    this.hours,
    this.offers = const [],
    this.extras = const [],
  });

  final String id;
  final String name;
  final String city;
  final String region;
  final Category cat;
  final String desc;

  /// Titik dari OpenStreetMap (Nominatim). Null kalau titiknya belum ditemukan.
  final double? lat;
  final double? lng;
  final String? photo;
  final String? address;

  /// Jam buka dan tutup ("08.00", "17.00"). Null = tidak ada jam buka (jalan, pantai terbuka).
  final (String, String)? hours;
  /// Tiket yang bisa dibeli lewat aplikasi.
  final List<Offer> offers;

  /// Hal lain di tempat ini (sewa, pemandu, souvenir). Hanya informasi, tidak dijual lewat aplikasi.
  final List<String> extras;

  bool get hasPoint => lat != null && lng != null;

  /// Harga tiket masuk termurah, untuk biaya stop saat tempat dipilih dari katalog.
  int get entryPrice => offers.map((o) => o.price).fold<int?>(null, (a, p) => a == null || p < a ? p : a) ?? 0;

  /// Isi stop baru dari tempat ini.
  Stop toStop({required String start, required String end}) => Stop(
    start: start,
    end: end,
    name: name,
    cat: cat,
    cost: entryPrice,
    photo: photo,
    desc: desc,
    address: address ?? '$name, $city',
    lat: lat,
    lng: lng,
    placeId: id,
  );
}

Place? placeById(String? id) => id == null ? null : placeCatalog.where((p) => p.id == id).firstOrNull;

/// Cari tempat dari nama stop lama yang belum menyimpan placeId (itinerary contoh, data lama).
Place? placeForStop(Stop s) {
  final byId = placeById(s.placeId);
  if (byId != null) return byId;
  final n = s.name.toLowerCase();
  for (final p in placeCatalog) {
    if (p.aliases.any(n.contains)) return p;
  }
  return null;
}

/// Tempat di katalog untuk sebuah kota, atau semua kalau [city] kosong. Cocok dengan kota atau provinsinya.
List<Place> placesIn(String city) {
  final q = city.trim().toLowerCase();
  if (q.isEmpty) return placeCatalog;
  return placeCatalog.where((p) => p.city.toLowerCase().contains(q) || p.region.toLowerCase().contains(q) || q.contains(p.city.toLowerCase())).toList();
}

extension on Place {
  /// Potongan nama yang dipakai stop di itinerary contoh.
  List<String> get aliases => _aliases[id] ?? [name.toLowerCase()];
}

const _aliases = {
  'maimun': ['istana maimun'],
  'masjidraya': ['masjid raya al-mashun', 'masjid raya al mashun'],
  'tjongafie': ['tjong a fie'],
  'sotokesawan': ['soto kesawan'],
  'kesawan': ['kesawan'],
  'bika': ['bika ambon', 'pusat oleh-oleh jalan mojopahit'],
  'museumsumut': ['museum negeri sumatera utara'],
  'petisah': ['pasar petisah'],
  'ajibata': ['ajibata'],
  'tuktuk': ['tuktuk'],
  'holbung': ['bukit holbung'],
  'tomok': ['desa tomok', 'tomok'],
  'hutabolon': ['huta bolon'],
  'parbaba': ['parbaba'],
  'malioboro': ['malioboro'],
  'tamansari': ['taman sari'],
  'gudeg': ['gudeg yu djum'],
  'keraton': ['keraton'],
  'prambanan': ['prambanan'],
  'gedungsate': ['gedung sate'],
  'braga': ['braga'],
  'lovina': ['lovina'],
  'bratan': ['beratan', 'bratan'],
  'labuanbajo': ['pelabuhan labuan bajo'],
  'padar': ['padar'],
  'gundaling': ['gundaling'],
};

// Katalog disusun tim NgikutAja. Titik dari OpenStreetMap (Nominatim, Desember 2026).
// Harga dan jam buka adalah data katalog untuk pembayaran simulasi: cek ulang sebelum dipakai sungguhan.
const _sumut = 'Sumatera Utara', _diy = 'DI Yogyakarta';
const placeCatalog = <Place>[
  // ---------------- Medan ----------------
  Place(
    id: 'maimun',
    name: 'Istana Maimun',
    city: 'Medan',
    region: _sumut,
    cat: Category.budaya,
    lat: 3.575232,
    lng: 98.6838169,
    photo: 'maimun',
    address: 'Jalan Brigjen Katamso, Medan Maimun',
    hours: ('08.00', '17.00'),
    desc: 'Istana Kesultanan Deli. Ruang singgasana dan koleksi foto keluarga sultan terbuka untuk pengunjung.',
    offers: [Offer('maimun-tiket', 'Tiket masuk', 10000, 'orang')],
    extras: ['Sewa baju adat Melayu untuk foto. Dipakai di dalam area istana, sekitar 15 menit.', 'Gantungan kunci Istana Maimun.'],
  ),
  Place(
    id: 'masjidraya',
    name: 'Masjid Raya Al-Mashun',
    city: 'Medan',
    region: _sumut,
    cat: Category.budaya,
    lat: 3.5751538,
    lng: 98.6873071,
    photo: 'masjidraya',
    address: 'Jalan Sisingamangaraja, Medan Kota',
    hours: ('08.00', '17.00'),
    desc: 'Masjid peninggalan Kesultanan Deli. Masuk gratis, kain penutup dipinjamkan di pintu masuk.',
  ),
  Place(
    id: 'tjongafie',
    name: 'Tjong A Fie Mansion',
    city: 'Medan',
    region: _sumut,
    cat: Category.budaya,
    lat: 3.5855836,
    lng: 98.6805577,
    photo: 'tjongafie',
    address: 'Jalan Ahmad Yani 105, Kesawan',
    hours: ('09.00', '17.00'),
    desc: 'Rumah saudagar Tjong A Fie dengan perabot asli. Kunjungan dipandu dalam rombongan kecil.',
    offers: [Offer('tjongafie-tiket', 'Tiket masuk dengan pemandu', 35000, 'orang')],
    extras: ['Set kartu pos rumah Tjong A Fie.'],
  ),
  Place(
    id: 'sotokesawan',
    name: 'Soto Kesawan',
    city: 'Medan',
    region: _sumut,
    cat: Category.makan,
    lat: 3.5849748,
    lng: 98.6802575,
    photo: 'soto',
    address: 'Jalan Ahmad Yani, Kesawan',
    hours: ('07.00', '15.00'),
    desc: 'Soto Medan berkuah santan kuning. Bayar langsung di tempat.',
  ),
  Place(
    id: 'kesawan',
    name: 'Kawasan Kota Tua Kesawan',
    city: 'Medan',
    region: _sumut,
    cat: Category.sosial,
    lat: 3.5863207,
    lng: 98.6795954,
    photo: 'kesawan',
    address: 'Jalan Ahmad Yani, Kesawan',
    desc: 'Deretan ruko dan gedung zaman kolonial di sepanjang Jalan Ahmad Yani.',
    extras: ['Tur jalan kaki kota tua dengan pemandu. Sekitar 2 jam, mulai di depan Tjong A Fie Mansion.'],
  ),
  Place(
    id: 'bika',
    name: 'Bika Ambon Jalan Mojopahit',
    city: 'Medan',
    region: _sumut,
    cat: Category.makan,
    lat: 3.5878554,
    lng: 98.6665869,
    photo: 'bika',
    address: 'Jalan Mojopahit, Petisah Tengah',
    hours: ('07.00', '21.00'),
    desc: 'Deretan toko oleh-oleh khas Medan.',
    extras: ['Bika ambon pandan ukuran kecil.', 'Bika ambon pandan ukuran besar.', 'Kopi bubuk Sidikalang 250 gram.'],
  ),
  Place(
    id: 'museumsumut',
    name: 'Museum Negeri Sumatera Utara',
    city: 'Medan',
    region: _sumut,
    cat: Category.budaya,
    lat: 3.5680315,
    lng: 98.6962362,
    address: 'Jalan H.M. Joni 51, Medan Kota',
    hours: ('08.00', '16.00'),
    desc: 'Koleksi sejarah dan budaya suku-suku di Sumatera Utara.',
    offers: [Offer('museumsumut-tiket', 'Tiket masuk', 10000, 'orang')],
  ),
  Place(
    id: 'petisah',
    name: 'Pasar Petisah',
    city: 'Medan',
    region: _sumut,
    cat: Category.sosial,
    lat: 3.5904531,
    lng: 98.6664283,
    address: 'Jalan Rotan, Petisah Tengah',
    hours: ('07.00', '17.00'),
    desc: 'Pasar kain, pakaian, dan jajanan. Ramai di pagi hari.',
    extras: ['Selendang ulos tenun mesin.'],
  ),

  // ---------------- Danau Toba dan Samosir ----------------
  Place(
    id: 'ajibata',
    name: 'Pelabuhan Ajibata',
    city: 'Toba',
    region: _sumut,
    cat: Category.lainnya,
    address: 'Ajibata, Kabupaten Toba',
    desc: 'Pelabuhan kapal penyeberangan ke Tuktuk dan Tomok di Pulau Samosir. Titik di peta belum tersedia.',
    offers: [Offer('ajibata-kapal', 'Tiket kapal penumpang ke Tuktuk', 15000, 'orang', 'Sekali jalan, sekitar 45 menit.')],
  ),
  Place(
    id: 'tuktuk',
    name: 'Tuktuk Siadong',
    city: 'Samosir',
    region: _sumut,
    cat: Category.sosial,
    lat: 2.6705653,
    lng: 98.8608163,
    photo: 'samosir',
    address: 'Tuktuk Siadong, Simanindo',
    desc: 'Semenanjung di tepi Danau Toba dengan penginapan, kafe, dan tempat sewa kendaraan.',
    extras: ['Sewa motor setengah hari. Helm dan bensin awal termasuk.', 'Sewa sepeda seharian.'],
  ),
  Place(
    id: 'holbung',
    name: 'Bukit Holbung',
    city: 'Samosir',
    region: _sumut,
    cat: Category.alam,
    lat: 2.5338138,
    lng: 98.7010689,
    photo: 'holbung',
    address: 'Hariara Pohan, Harian',
    hours: ('06.00', '18.00'),
    desc: 'Bukit savana dengan pemandangan Danau Toba. Paling cerah pagi hari.',
    offers: [Offer('holbung-tiket', 'Tiket masuk', 10000, 'orang')],
  ),
  Place(
    id: 'tomok',
    name: 'Desa Tomok',
    city: 'Samosir',
    region: _sumut,
    cat: Category.budaya,
    lat: 2.6509038,
    lng: 98.8634626,
    address: 'Tomok, Simanindo',
    hours: ('08.00', '18.00'),
    desc: 'Desa adat Batak dengan makam Raja Sidabutar dan deretan kios kerajinan.',
    offers: [Offer('tomok-tiket', 'Tiket masuk makam Raja Sidabutar', 10000, 'orang')],
    extras: ['Kain ulos tenun tangan.', 'Patung Sigale-gale kecil.'],
  ),
  Place(
    id: 'hutabolon',
    name: 'Museum Huta Bolon Simanindo',
    city: 'Samosir',
    region: _sumut,
    cat: Category.budaya,
    lat: 2.7523751,
    lng: 98.7441232,
    address: 'Jalan Raya Ambarita, Simanindo',
    hours: ('09.00', '17.00'),
    desc: 'Rumah adat Batak dan pertunjukan tarian Sigale-gale.',
    offers: [Offer('hutabolon-tiket', 'Tiket masuk dan pertunjukan', 15000, 'orang')],
  ),
  Place(
    id: 'parbaba',
    name: 'Pantai Pasir Putih Parbaba',
    city: 'Samosir',
    region: _sumut,
    cat: Category.alam,
    lat: 2.6955645,
    lng: 98.6898366,
    photo: 'parbaba',
    address: 'Situngkir, Pangururan',
    hours: ('07.00', '18.00'),
    desc: 'Pantai berpasir putih di tepi Danau Toba. Airnya landai untuk berenang.',
    offers: [Offer('parbaba-tiket', 'Tiket masuk', 5000, 'orang')],
    extras: ['Sewa ban pelampung.'],
  ),

  // ---------------- Berastagi ----------------
  Place(
    id: 'gundaling',
    name: 'Bukit Gundaling',
    city: 'Berastagi',
    region: _sumut,
    cat: Category.alam,
    lat: 3.1929855,
    lng: 98.5010161,
    address: 'Jalan Kenangan, Berastagi',
    hours: ('07.00', '18.00'),
    desc: 'Bukit dengan pemandangan Gunung Sinabung dan Sibayak.',
    offers: [Offer('gundaling-tiket', 'Tiket masuk', 5000, 'orang')],
    extras: ['Naik kuda keliling bukit.'],
  ),

  // ---------------- Yogyakarta ----------------
  Place(
    id: 'malioboro',
    name: 'Malioboro',
    city: 'Yogyakarta',
    region: _diy,
    cat: Category.sosial,
    lat: -7.7932485,
    lng: 110.3657751,
    photo: 'malioboro',
    address: 'Jalan Malioboro, Yogyakarta',
    desc: 'Jalan belanja utama Jogja: batik, kerajinan, dan jajanan kaki lima.',
    extras: ['Naik andong keliling Malioboro dan keraton. Muat sampai 4 orang.', 'Kemeja batik cap.', 'Bakpia isi kacang hijau.'],
  ),
  Place(
    id: 'tamansari',
    name: 'Taman Sari',
    city: 'Yogyakarta',
    region: _diy,
    cat: Category.budaya,
    lat: -7.8086823,
    lng: 110.3600747,
    photo: 'tamansari',
    address: 'Patehan, Kraton, Yogyakarta',
    hours: ('09.00', '15.00'),
    desc: 'Bekas taman air keraton dengan kolam pemandian dan lorong bawah tanah.',
    offers: [Offer('tamansari-tiket', 'Tiket masuk', 15000, 'orang')],
    extras: ['Pemandu lokal.'],
  ),
  Place(
    id: 'gudeg',
    name: 'Gudeg Yu Djum Wijilan',
    city: 'Yogyakarta',
    region: _diy,
    cat: Category.makan,
    lat: -7.8045372,
    lng: 110.3668938,
    photo: 'gudeg',
    address: 'Jalan Wijilan, Kraton',
    hours: ('06.00', '21.00'),
    desc: 'Gudeg kering khas Jogja. Gudeg kendil bisa dibawa pulang sebagai oleh-oleh.',
    extras: ['Gudeg kendil untuk oleh-oleh.'],
  ),
  Place(
    id: 'keraton',
    name: 'Keraton Yogyakarta',
    city: 'Yogyakarta',
    region: _diy,
    cat: Category.budaya,
    lat: -7.8075974,
    lng: 110.3638696,
    address: 'Jalan Rotowijayan, Kraton',
    hours: ('08.00', '14.00'),
    desc: 'Istana Kesultanan Yogyakarta dengan museum dan pertunjukan seni harian.',
    offers: [Offer('keraton-tiket', 'Tiket masuk', 15000, 'orang')],
  ),
  Place(
    id: 'prambanan',
    name: 'Candi Prambanan',
    city: 'Sleman',
    region: _diy,
    cat: Category.budaya,
    lat: -7.7522269,
    lng: 110.4915331,
    photo: 'prambanan',
    address: 'Jalan Jogja-Solo, Prambanan',
    hours: ('06.30', '17.00'),
    desc: 'Kompleks candi Hindu terbesar di Indonesia. Pertunjukan Ramayana digelar malam hari di panggung terbuka.',
    offers: [Offer('prambanan-tiket', 'Tiket masuk candi', 50000, 'orang'), Offer('prambanan-ramayana', 'Tiket sendratari Ramayana', 150000, 'orang', 'Pertunjukan malam, kursi kelas II.')],
  ),

  // ---------------- Bandung ----------------
  Place(
    id: 'gedungsate',
    name: 'Gedung Sate',
    city: 'Bandung',
    region: 'Jawa Barat',
    cat: Category.budaya,
    lat: -6.9015419,
    lng: 107.6187689,
    photo: 'bandung',
    address: 'Jalan Diponegoro, Bandung Wetan',
    hours: ('09.00', '16.00'),
    desc: 'Gedung pemerintahan bergaya Indo-Eropa dengan museum sejarah di dalamnya.',
    offers: [Offer('gedungsate-museum', 'Tiket Museum Gedung Sate', 5000, 'orang')],
  ),
  Place(
    id: 'braga',
    name: 'Jalan Braga',
    city: 'Bandung',
    region: 'Jawa Barat',
    cat: Category.sosial,
    lat: -6.919146,
    lng: 107.6098034,
    address: 'Braga, Sumur Bandung',
    desc: 'Jalan tua dengan kafe, galeri, dan lukisan yang dijajakan di trotoar.',
    extras: ['Lukisan kecil seniman Braga.'],
  ),

  // ---------------- Bali ----------------
  Place(
    id: 'lovina',
    name: 'Pantai Lovina',
    city: 'Buleleng',
    region: 'Bali',
    cat: Category.alam,
    lat: -8.1609242,
    lng: 115.0245321,
    photo: 'lovina',
    address: 'Kalibukbuk, Buleleng',
    desc: 'Pantai pasir hitam di Bali utara. Perahu berangkat subuh untuk melihat lumba-lumba.',
    extras: ['Perahu lihat lumba-lumba. Berangkat pukul 06.00, sekitar 2 jam.'],
  ),
  Place(
    id: 'bratan',
    name: 'Pura Ulun Danu Beratan',
    city: 'Tabanan',
    region: 'Bali',
    cat: Category.budaya,
    lat: -8.2755069,
    lng: 115.16626,
    photo: 'bratan',
    address: 'Candikuning, Baturiti',
    hours: ('07.00', '17.00'),
    desc: 'Pura di tepi Danau Beratan, di dataran tinggi Bedugul.',
    offers: [Offer('bratan-tiket', 'Tiket masuk', 75000, 'orang')],
  ),

  // ---------------- Labuan Bajo ----------------
  Place(
    id: 'labuanbajo',
    name: 'Pelabuhan Labuan Bajo',
    city: 'Labuan Bajo',
    region: 'Nusa Tenggara Timur',
    cat: Category.lainnya,
    lat: -8.4917073,
    lng: 119.8758065,
    address: 'Labuan Bajo, Manggarai Barat',
    desc: 'Titik berangkat kapal ke Pulau Padar, Komodo, dan pulau-pulau sekitarnya.',
    extras: ['Paket lompat pulau sehari. Kapal bersama, makan siang termasuk.'],
  ),
  Place(
    id: 'padar',
    name: 'Pulau Padar',
    city: 'Labuan Bajo',
    region: 'Nusa Tenggara Timur',
    cat: Category.alam,
    lat: -8.6626996,
    lng: 119.5557377,
    photo: 'labuanbajo',
    address: 'Taman Nasional Komodo, Manggarai Barat',
    hours: ('05.00', '18.00'),
    desc: 'Pulau berbukit dengan pemandangan tiga teluk. Pendakian ke puncak sekitar 30 menit.',
    offers: [Offer('padar-tiket', 'Tiket masuk kawasan', 150000, 'orang')],
  ),
];
