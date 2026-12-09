# NgikutAja

Tugas Besar Pemrograman Mobile

## 1. Nama Aplikasi

**NgikutAja**: aplikasi mobile untuk berbagi itinerary liburan (Social Vacation Itinerary).

## 2. Deskripsi Singkat

NgikutAja adalah aplikasi mobile tempat pengguna membagikan itinerary liburan ke sebuah kota. Pengguna lain bisa **mengadopsi** itinerary tersebut ke akunnya, **menyesuaikannya** dengan kebutuhan, lalu **menjalankannya** langsung dari HP selama liburan. Sesuai namanya, pengguna tidak perlu menyusun rencana dari nol, cukup *ngikut aja* itinerary yang sudah terbukti.

Aplikasi ini menggabungkan perencana perjalanan, media sosial, dan marketplace template perjalanan. Alur utamanya:

**Create → Publish → Adopt → Customize → Travel**

## 3. Anggota Tim

- Anggie Rahmadina Nasution - 241402005
- Kelly Wong - 241402029
- Shelly - 241402032
- Rizya Humaira Badrun - 241402048
- Nayla Vania Rahma - 241402122
- Viter Moldy Kesuma - 251402079

## 4. Rencana Fitur

### Fitur Inti

1. **Autentikasi & Profil**: Daftar dan masuk akun, memilih minat liburan (kuliner, alam, budaya), serta mengelola profil.
2. **Buat Itinerary (Create)**: Menyusun itinerary per hari. Setiap tempat (stop) berisi nama, kategori, jam, durasi, biaya, catatan, foto, dan titik lokasi di peta. Itinerary bisa disimpan sebagai draft.
3. **Publish Itinerary**: Menerbitkan itinerary agar bisa ditemukan dan diadopsi pengguna lain secara gratis.
4. **Explore & Pencarian**: Feed itinerary trending, terbaru, dan dari creator yang diikuti. Pencarian berdasarkan kota dengan filter durasi, budget, dan rating. Tempat wisata di katalog ikut muncul di hasil pencarian.
5. **Detail Itinerary**: Menampilkan timeline per hari, peta rute antar tempat, info creator, rating, review, dan jumlah adopsi.
6. **Adopt Itinerary**: Menyalin itinerary orang lain ke "Trip Saya" dengan satu tombol, lalu menentukan tanggal keberangkatan. Asal salinan dan kredit untuk creator tetap tercatat.
7. **Customize Trip**: Mengubah urutan tempat dengan drag & drop, menambah, menghapus, atau memindahkan tempat ke hari lain, disertai peringatan jika jadwal terlalu padat.
8. **Travel Mode**: Panduan saat liburan berjalan: tempat berikutnya, navigasi ke Google Maps, check-in berbasis GPS, dan progress perjalanan.

### Fitur Sosial

9. **Interaksi Sosial**: Like, komentar, simpan, follow creator, dan bagikan link itinerary.
10. **Review Terverifikasi**: Pengguna memberi rating dan review setelah perjalanan. Review mendapat label *terverifikasi* jika pengguna sudah check-in di sebagian besar tempat.

### Fitur Marketplace

11. **Tempat Wisata dan Tiket**: Katalog tempat wisata yang disusun tim (info, jam buka, titik peta). Yang bisa dibeli hanya tiket masuk; sewa, pemandu, dan souvenir ditulis sebagai keterangan di halaman tempat. Tanggal tiket mengikuti hari kunjungan di trip. Pembayaran lewat Midtrans (sandbox) kalau backend di `backend/` sudah dipasang; tanpa backend, pembayaran disimulasikan.
12. **Wishlist**: Menyimpan itinerary yang ingin dipakai nanti.
13. **Creator Dashboard**: Statistik untuk creator: jumlah dilihat, diadopsi, disukai, dan rating.

### Fitur Mobile

14. **Offline Mode**: Trip yang diadopsi disimpan di database lokal sehingga tetap bisa dibuka tanpa koneksi internet.
15. **Notifikasi Jadwal**: Pengingat sebelum tempat berikutnya dan sebelum hari keberangkatan.
16. **Kamera & Share**: Mengambil foto untuk tempat, check-in, dan review, serta membagikan itinerary ke aplikasi lain.

### Layanan pihak ketiga

| Layanan | Dipakai untuk | Kunci |
|---|---|---|
| Nominatim (OpenStreetMap) | Mencari tempat berdasarkan nama di pemilih titik peta, saat menambah stop | Tanpa kunci |
| OSRM | Jarak dan waktu tempuh lewat jalan di Travel Mode dan halaman navigasi | Tanpa kunci |
| Open-Meteo | Prakiraan cuaca per hari di detail trip dan Travel Mode, sampai 16 hari ke depan | Tanpa kunci |
| Firebase Cloud Messaging | Notifikasi like, komentar, pengikut baru, pesan dari teman, dan status pembayaran | Lewat backend di `backend/` |
| Cloudinary | Menyimpan foto itinerary, stop, check-in, dan journal | Lewat backend di `backend/` |
| Midtrans (sandbox) | Pembayaran tiket masuk | Lewat backend di `backend/` |

Tiga layanan pertama gratis dan langsung jalan. Push, foto, dan pembayaran butuh backend Vercel serta build dengan `--dart-define=PAYMENT_API=<alamat Vercel>`; panduannya di [`backend/README.md`](backend/README.md).
