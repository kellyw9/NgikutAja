# Progress NgikutAja

Terakhir diperbarui: 4 Desember 2026

Semua branch tim sudah digabung di `testing-viter`: `anggota6-social` (sudah berisi `main`, `login-firebase`, `create-publish`), `explore-feed`, `itinerary-detail`, `search-filter`, `travelmode-offlinetrip` (berisi semua `travelmode-*`), dan `adopt-customize`. Hasilnya: `flutter analyze` tanpa error, 183 tes lolos.

## Status per anggota

| Anggota | Sudah jalan di aplikasi | Belum |
|---|---|---|
| 1. Autentikasi & Profil | Daftar, login email dan Google, reset password, logout, validasi input, profil dan minat liburan di Firestore | Putuskan apakah tamu boleh melihat Explore tanpa login (sekarang AuthWrapper langsung membuka Login) |
| 2. Create & Publish | Itinerary per hari, detail tempat, draft, terbit gratis atau berbayar | Tempat belum punya titik koordinat, padahal dibutuhkan check-in GPS |
| 3. Explore, Search & Detail | Feed dari Firestore, pencarian kota, filter, detail dan profil creator, segarkan detail itinerary | |
| 4. Adopt & Customize | Adopsi, tanggal berangkat, ubah urutan, tambah, hapus, dan pindah tempat, peringatan jadwal padat (tersimpan di Firestore) | Modul `lib/features/adopt_customize/` belum dipakai aplikasi dan fiturnya dobel dengan yang sudah ada. Perlu keputusan tim |
| 5. Travel Mode & Mobile | Agenda, navigasi Google Maps, progres, pengingat jadwal lokal, simpan trip offline | Check-in GPS masih simulasi (menunggu koordinat tempat). Halaman `lib/travel_mode/` belum dipakai, layanan notifikasinya sudah |
| 6. Social & Marketplace | Like, komentar, simpan, follow, rating dan review terverifikasi, simulasi bayar, dashboard creator | Security rules Firebase, uji dengan Firebase asli |

## Integrasi 4 Desember

- **Pengingat jadwal (dari `travelmode-localnotif`).** `ReminderScheduler` menghitung pengingat dari trip yang belum selesai, lalu menjadwalkannya lewat `NotificationService` milik Travel Mode: H-1 pukul 19.00 dan beberapa menit sebelum tiap aktivitas yang belum di-check-in. Mengikuti saklar pengingat di Pengaturan dan di tiap trip. Izin notifikasi baru diminta saat ada trip yang perlu diingatkan.
- **Simpan offline.** Trip yang ditandai "Simpan untuk offline" disalin ke HP (`offlineTrips_{uid}` di SharedPreferences). Kalau Firestore tidak bisa dihubungi dan cache-nya kosong, trip itu tetap muncul. Kalau server punya versi trip itu, versi server yang dipakai. Ukuran yang ditampilkan sekarang ukuran salinan sebenarnya, bukan angka perkiraan.
- **Minat liburan** disimpan di `users/{uid}` field `interests`, jadi ikut saat login di HP lain.
- **Segarkan detail itinerary (dari `itinerary-detail`)** sekarang mengambil data dari Firestore. Itinerary contoh tidak dicek ke server, rating tidak ditimpa, dan kalau gagal menghubungi server, itinerary tidak dianggap terhapus.
- **Sinkronisasi akun** tidak lagi berjalan dua kali saat login dari halaman Login (halaman Login dan AuthWrapper sama-sama memanggilnya).

### Belum dicek di HP sungguhan

Pengingat dan simpan offline sudah lolos tes otomatis (`reminder_test.dart`, `offline_test.dart`), tapi notifikasi yang benar-benar muncul dan aplikasi yang dibuka tanpa sinyal belum dicoba di HP.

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
| Integrasi antarmodul | Sebagian | Semua branch digabung di `testing-viter`. Pengingat jadwal, simpan offline, minat liburan, dan segarkan detail sudah tersambung (lihat Integrasi 4 Desember). Modul `adopt_customize` belum dipakai. |
| Pengujian alur utama | Selesai | 183 tes lolos (`flutter test`). |
| Perbaikan bug | Selesai | Lihat daftar di bawah. |

### Aturan ulasan

- Boleh menulis ulasan kalau sudah menjalankan trip yang diadopsi dari itinerary itu (status Berjalan atau Selesai).
- Creator tidak bisa mengulas itinerary miliknya sendiri.
- Label **Terverifikasi** muncul kalau penulis sudah check-in di lebih dari separuh tempat (README: "sebagian besar tempat").
- Tombol tulis ulasan ada di halaman Ulasan dan di Trip Recap.
- Syarat di atas baru dicek di aplikasi, belum di server.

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

### Perlu dicek oleh pemegang proyek Firebase

Security rules ada di console Firebase dan belum saya lihat. Kalau rules sekarang tidak mengizinkan path di atas, simpan like, komentar, dan ulasan akan gagal, dan aplikasi menampilkan pesan "Gagal menyimpan ke server". Usulan rules berikut **belum diuji**:

```
match /users/{uid}/likes/{itineraryId} {
  allow read, write: if request.auth != null && request.auth.uid == uid;
}
match /comments/{id} {
  allow read: if true;
  allow create: if request.auth != null && request.resource.data.uid == request.auth.uid;
  allow delete: if request.auth != null && resource.data.uid == request.auth.uid;
}
match /reviews/{id} {
  allow read: if true;
  allow create, update: if request.auth != null
    && request.resource.data.uid == request.auth.uid
    && id == request.resource.data.itineraryId + '_' + request.auth.uid;
  allow delete: if request.auth != null && resource.data.uid == request.auth.uid;
}
// Angka gabungan: akun yang login hanya boleh mengubah field angka ini.
match /sampleStats/{id} {
  allow read: if true;
  allow create, update: if request.auth != null
    && request.resource.data.keys().hasOnly(['adopted', 'likes', 'views', 'ratingSum', 'ratingCount']);
}
// Untuk 'itineraries': tambahkan izin update oleh akun lain khusus field
// likes, views, ratingSum, ratingCount (dan adopted yang sudah dipakai tim).
```

### Berikutnya

- Keputusan tim soal modul `adopt_customize` dan mode tamu.
- Titik koordinat tempat di editor itinerary, lalu check-in GPS sungguhan memakai `check_in_service.dart` Travel Mode.
- Cek dan pasang security rules di atas, lalu uji alur utama dengan Firebase asli.
