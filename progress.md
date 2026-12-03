# Progress NgikutAja

Terakhir diperbarui: 4 Desember 2026

Semua branch tim sudah digabung di `testing-viter`: `anggota6-social` (sudah berisi `main`, `login-firebase`, `create-publish`), `explore-feed`, `itinerary-detail`, `search-filter`, `travelmode-offlinetrip` (berisi semua `travelmode-*`), dan `adopt-customize`. Hasilnya: `flutter analyze` tanpa error, 183 tes lolos.

## Status per anggota

| Anggota | Sudah jalan di aplikasi | Belum |
|---|---|---|
| 1. Autentikasi & Profil | Daftar, login email dan Google, reset password, logout, validasi input, profil dan minat liburan di Firestore | Putuskan apakah tamu boleh melihat Explore tanpa login (sekarang AuthWrapper langsung membuka Login) |
| 2. Create & Publish | Itinerary per hari, detail tempat, draft, terbit gratis atau berbayar, titik tempat dipilih di peta | Itinerary contoh dan tempat lama belum punya titik, jadi check-in di sana masih manual |
| 3. Explore, Search & Detail | Feed dari Firestore, pencarian kota, filter, detail dan profil creator, segarkan detail itinerary | |
| 4. Adopt & Customize | Adopsi, tanggal berangkat, ubah urutan, tambah, hapus, dan pindah tempat, peringatan jadwal padat (tersimpan di Firestore) | Modul `lib/features/adopt_customize/` belum dipakai aplikasi dan fiturnya dobel dengan yang sudah ada. Perlu keputusan tim |
| 5. Travel Mode & Mobile | Agenda, navigasi Google Maps, progres, pengingat jadwal lokal, simpan trip offline, check-in GPS radius 100 m, riwayat check-in, peta tempat | Halaman di `lib/travel_mode/` sudah dibawa ke desain aplikasi (lihat Integrasi 4 Desember). Perlu keputusan tim: folder lamanya dihapus atau disimpan |
| 6. Social & Marketplace | Like, komentar, simpan, follow, rating dan review terverifikasi, simulasi bayar, dashboard creator, security rules (sudah diuji di emulator) | Pasang rules di Firebase, uji dengan Firebase asli |

## Integrasi 4 Desember

- **Pengingat jadwal (dari `travelmode-localnotif`).** `ReminderScheduler` menghitung pengingat dari trip yang belum selesai, lalu menjadwalkannya lewat `NotificationService` milik Travel Mode: H-1 pukul 19.00 dan beberapa menit sebelum tiap aktivitas yang belum di-check-in. Mengikuti saklar pengingat di Pengaturan dan di tiap trip. Izin notifikasi baru diminta saat ada trip yang perlu diingatkan.
- **Simpan offline.** Trip yang ditandai "Simpan untuk offline" disalin ke HP (`offlineTrips_{uid}` di SharedPreferences). Kalau Firestore tidak bisa dihubungi dan cache-nya kosong, trip itu tetap muncul. Kalau server punya versi trip itu, versi server yang dipakai. Ukuran yang ditampilkan sekarang ukuran salinan sebenarnya, bukan angka perkiraan.
- **Minat liburan** disimpan di `users/{uid}` field `interests`, jadi ikut saat login di HP lain.
- **Segarkan detail itinerary (dari `itinerary-detail`)** sekarang mengambil data dari Firestore. Itinerary contoh tidak dicek ke server, rating tidak ditimpa, dan kalau gagal menghubungi server, itinerary tidak dianggap terhapus.
- **Sinkronisasi akun** tidak lagi berjalan dua kali saat login dari halaman Login (halaman Login dan AuthWrapper sama-sama memanggilnya).
- **Pengaturan** (saklar pengingat, unduh otomatis, dan lainnya) sekarang tersimpan di HP, tidak kembali ke bawaan saat aplikasi dibuka ulang.
- **Logout dan hapus akun.** Setelah logout, trip tidak lagi disimpan atas nama akun itu. Hapus akun juga menghapus salinan trip offline di HP.
- **Titik tempat dan check-in GPS.** Di form tempat, creator memilih titik di peta OpenStreetMap (ketuk peta atau pakai lokasi HP). Titik `lat` dan `lng` ikut tersimpan di draft, itinerary terbit, dan trip hasil adopsi. Saat check-in, posisi HP dibaca lewat `geolocator` dan check-in baru terbuka dalam radius 100 m (`CheckInService.radiusMeters` dari Travel Mode). Kalau lokasi HP mati atau izin ditolak, muncul petunjuk untuk menyalakannya. Tempat tanpa titik tetap bisa check-in manual. Titik juga bisa dipilih di form tempat saat mengubah trip hasil adopsi.
- **Halaman Travel Mode dari `travelmode-*`.** Halaman di `lib/travel_mode/` memakai model (`StopModel`) dan gaya (`TravelColors`) sendiri, jadi tidak dipasang langsung. Fiturnya dibawa ke halaman aplikasi:
  - Riwayat check-in semua hari (`checkin_history_page.dart`), dibuka dari Travel Mode dan halaman check-in.
  - Peta titik tempat di detail tempat saat perjalanan.
  - Navigasi: peta asli, posisi HP, dan jarak garis lurus kalau tempat punya titik. Google Maps dibuka ke titik itu, bukan ke nama tempat.
  - `CheckInService.radiusMeters` dan `NotificationService` dari folder itu tetap dipakai langsung.

### Uji di HP (4 Desember)

APK release dicoba di HP Samsung. Semua jalan: login email, peta dan tombol lokasi saya di Pilih titik, check-in terbuka di dekat titik dan tertutup saat jauh, riwayat check-in, navigasi, notifikasi pengingat, dan trip offline saat dibuka tanpa internet.

Belum bisa dicoba: login Google. APK di-build di laptop yang SHA-1-nya belum terdaftar di Firebase, jadi Google menolak login dan aplikasi menampilkan "Login gagal atau dibatalkan". Pemegang proyek Firebase perlu menambahkan SHA-1 laptop itu, lalu `google-services.json` diganti dengan yang baru.

### Catatan izin

Izin kontak diminta setelah login (`home_shell.dart`), tapi belum ada fitur yang memakai kontak. Kalau izin ini syarat tugas, sebaiknya dikaitkan ke fitur yang jelas, misalnya undang anggota trip dari kontak. Izin tanpa kegunaan bisa ditolak Play Store.

## Anggota 6: Social, Marketplace & Integrasi

Dikerjakan di `feature/anggota6-social`, lalu digabung ke `testing-viter`.

| Jobdesk | Status | Catatan |
|---|---|---|
| Like | Selesai | Like dan batal like tersimpan di Firestore. Angka like ikut berubah langsung dari akun lain. |
| Komentar | Selesai | Tulis, balas, dan hapus komentar sendiri (dengan konfirmasi). Komentar orang lain tidak bisa dihapus. |
| Simpan (wishlist) | Sudah ada | Dibuat di `create-publish`. Alur hapus dan urungkan lolos tes. |
| Follow | Sudah ada | Dibuat di `create-publish`. |
| Rating dan review | Selesai | Tulis, ubah, dan hapus ulasan. Satu ulasan per akun per itinerary. Lihat aturan di bawah. |
| Simulasi pembayaran | Sudah ada | Alur beli dengan QRIS (simulasi) lolos tes. |
| Dashboard kreator | Selesai | Ditambah jumlah dilihat, disukai, dan rating rata-rata (sesuai README), plus keterangan saat belum ada penjualan. |
| Integrasi antarmodul | Sebagian | Semua branch digabung di `testing-viter`. Pengingat jadwal, simpan offline, minat liburan, segarkan detail, dan check-in GPS sudah tersambung (lihat Integrasi 4 Desember). Modul `adopt_customize` belum dipakai. |
| Pengujian alur utama | Selesai | 204 tes lolos (`flutter test`). |
| Perbaikan bug | Selesai | Lihat daftar di bawah. |

### Aturan ulasan

- Boleh menulis ulasan kalau sudah menjalankan trip yang diadopsi dari itinerary itu (status Berjalan atau Selesai).
- Creator tidak bisa mengulas itinerary miliknya sendiri.
- Label **Terverifikasi** muncul kalau penulis sudah check-in di lebih dari separuh tempat (README: "sebagian besar tempat").
- Tombol tulis ulasan ada di halaman Ulasan dan di Trip Recap.
- Syarat trip juga dicek oleh security rules: ulasan menyimpan `tripId`, dan server memeriksa trip itu milik penulis, berasal dari itinerary yang sama, dan sudah dimulai. Label Terverifikasi masih dihitung di aplikasi.

### Bug yang diperbaiki

- 4 tes lama gagal setelah login pindah ke Firebase (halaman login langsung memanggil Firebase saat dibuka). Sekarang `AuthService` di halaman login baru dibuat saat tombol masuk ditekan, dan tes disesuaikan.
- Sheet berisi kolom teks (tulis ulasan, tag, trip journal, packing list) membuang controller sebelum animasi tutup selesai, yang memunculkan error. Undang anggota tidak pernah membuang controller-nya. Kelimanya sekarang dibuang setelah sheet benar-benar tertutup.
- Angka rating bisa terhitung dua kali kalau ulasan lama belum sempat dimuat. Sekarang simpan dan hapus ulasan memakai transaksi Firestore yang membaca data dari server.

### Struktur data Firestore baru

| Path | Isi |
|---|---|
| `users/{uid}/likes/{itineraryId}` | Itinerary yang disukai akun |
| `comments/{commentId}` | Komentar: `itineraryId`, `uid`, `name`, `text`, `replyTo`, `creator`, `createdAt` |
| `reviews/{itineraryId}_{uid}` | Ulasan: `itineraryId`, `uid`, `name`, `stars`, `text`, `date`, `verified`, `createdAt` |
| `itineraries/{id}` | Ditambah field `likes`, `views`, `ratingSum`, `ratingCount` |
| `sampleStats/{id}` | Sama, untuk itinerary contoh (ditambahkan di atas angka bawaan) |
| `users/{uid}` | Ditambah field `interests` (minat liburan) |

### Security rules

Rules untuk semua koleksi ada di [`firestore.rules`](firestore.rules), dan `firebase.json` sudah menunjuk ke file itu. File ini **menggantikan** rules yang sekarang ada di console Firebase. Pemegang proyek Firebase memasangnya dari folder `NgikutAja`:

```
firebase deploy --only firestore:rules --project ngikutaja-f9341
```

Ringkasan aturannya:

- Profil (`users/{uid}`, berisi email), draft, trip, like, dan wishlist hanya bisa dibaca dan ditulis pemiliknya.
- Jumlah follower dan following bisa dibaca akun yang login. Dokumen follower hanya bisa ditulis oleh akun yang mengikuti.
- Itinerary bisa dibaca siapa saja. Hanya creator yang boleh mengubah isinya; akun lain hanya boleh mengubah angka `adopted`, `likes`, `views`, `ratingSum`, dan `ratingCount`.
- Angka gabungan dicek untuk semua akun, termasuk creator: itinerary baru mulai dari 0, `views` dan `adopted` hanya naik 1 per tulis, `likes` hanya naik atau turun 1 bersamaan dengan dokumen like akun itu, dan rating hanya berubah bersamaan dengan ulasan akun itu (selisihnya harus sama dengan bintang ulasan).
- Komentar dan ulasan hanya bisa ditulis atas nama sendiri. Ulasan: bintang 1 sampai 5, teks paling banyak 500 karakter, satu per akun per itinerary, bukan oleh creator-nya, dan harus dari trip yang sudah dimulai.
- Pembelian dibaca pembeli dan creator-nya. Setelah dibuat, hanya statusnya yang bisa diubah, dan hanya oleh pembeli.

Sudah diuji di Firestore emulator (proyek `demo-`, tidak menyentuh data tim): 71 dari 71 skenario sesuai harapan, termasuk upaya curang seperti menambah like tanpa dokumen like, menambah lebih dari 1 sekaligus, dan mengulas tanpa trip. Yang belum bisa dibatasi: `views` dan `adopted` bisa ditambah 1 berulang kali oleh akun yang login, dan trip di `users/{uid}/trips` ditulis pemiliknya sendiri, jadi syarat trip hanya mencegah ulasan dari akun yang tidak pernah mengadopsi lewat aplikasi.

### Berikutnya

- Keputusan tim soal modul `adopt_customize` dan mode tamu.
- Tambah SHA-1 laptop build di Firebase, lalu coba login Google di APK.
- Keputusan tim: folder `lib/travel_mode/` dihapus atau disimpan.
- Pasang `firestore.rules`, lalu uji alur utama dengan Firebase asli.
