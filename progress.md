# Progress NgikutAja

Terakhir diperbarui: 30 November 2026

## Anggota 6: Social, Marketplace & Integrasi

Branch: `feature/anggota6-social`, dibuat dari `main` + `feature/create-publish` (Firebase dari tim).

| Jobdesk | Status | Catatan |
|---|---|---|
| Like | Selesai | Like dan batal like tersimpan di Firestore. Angka like ikut berubah langsung dari akun lain. |
| Komentar | Selesai | Tulis, balas, dan hapus komentar sendiri (dengan konfirmasi). Komentar orang lain tidak bisa dihapus. |
| Simpan (wishlist) | Sudah ada | Dibuat di `create-publish`. Alur hapus dan urungkan lolos tes. |
| Follow | Sudah ada | Dibuat di `create-publish`. |
| Rating dan review | Selesai | Tulis, ubah, dan hapus ulasan. Satu ulasan per akun per itinerary. Lihat aturan di bawah. |
| Simulasi pembayaran | Sudah ada | Alur beli dengan QRIS (simulasi) lolos tes. |
| Dashboard kreator | Selesai | Ditambah jumlah dilihat, disukai, dan rating rata-rata (sesuai README), plus keterangan saat belum ada penjualan. |
| Integrasi antarmodul | Sebagian | Fitur sosial sudah tersambung ke login dan data Firebase tim. Branch `travelmode-*` dan `adopt-customize` belum diintegrasikan (proyek terpisah, menunggu keputusan tim). |
| Pengujian alur utama | Selesai | 162 tes lolos (`flutter test`). |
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

- Integrasi branch `travelmode-*` (shellyy032) dan `adopt-customize` (Riz Hum) setelah dibahas tim.
- Cek dan pasang security rules di atas.

## Status branch tim

Diambil dari git pada 30 November 2026. Isi branch selain `feature/anggota6-social` tidak diubah.

| Branch | Dasar | Commit | Terakhir |
|---|---|---|---|
| `main` | | | 15 Nov 2026 |
| `feature/login-firebase` | main | 4 | Kelly Wong, 29 Nov 2026 |
| `feature/create-publish` | main (+ login-firebase) | 7 | nepann, 29 Nov 2026 |
| `feature/anggota6-social` | create-publish | belum di-commit | |
| `feature/adopt-customize` | commit awal proyek | 1 | Riz Hum, 21 Nov 2026 |
| `feature/explore-feed` | commit awal proyek | 0 | Riz Hum, 30 Okt 2026 |
| `feature/travelmode-agenda` | commit README | 2 | shellyy032, 16 Nov 2026 |
| `feature/travelmode-checkin` | commit README | 4 | shellyy032, 16 Nov 2026 |
| `feature/travelmode-checkinhistory` | commit README | 5 | shellyy032, 22 Nov 2026 |
| `feature/travelmode-localnotif` | commit README | 6 | shellyy032, 22 Nov 2026 |
| `feature/travelmode-offlinetrip` | commit README | 7 | shellyy032, 23 Nov 2026 |
| `feature/travelmode-stopdetail` | commit README | 3 | shellyy032, 16 Nov 2026 |
