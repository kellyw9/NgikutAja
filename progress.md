# Progress NgikutAja

Terakhir diperbarui: 7 Desember 2026

Semua branch tim sudah digabung di `testing-viter`: `anggota6-social` (sudah berisi `main`, `login-firebase`, `create-publish`), `explore-feed`, `itinerary-detail`, `search-filter`, `travelmode-offlinetrip` (berisi semua `travelmode-*`), dan `adopt-customize`. Hasilnya: `flutter analyze` tanpa error, 183 tes lolos.

## Status per anggota

| Anggota | Sudah jalan di aplikasi | Belum |
|---|---|---|
| 1. Autentikasi & Profil | Daftar, login email dan Google, reset password, logout, validasi input, profil dan minat liburan di Firestore, mode tamu (lihat 7 Desember) | |
| 2. Create & Publish | Itinerary per hari, detail tempat, draft, terbit (semua gratis sejak 7 Desember), titik tempat dipilih di peta atau dari katalog tempat | Itinerary contoh dan tempat lama belum punya titik, jadi check-in di sana masih manual |
| 3. Explore, Search & Detail | Feed dari Firestore, pencarian kota, filter, detail dan profil creator, segarkan detail itinerary | |
| 4. Adopt & Customize | Adopsi, tanggal berangkat, ubah urutan, tambah, hapus, dan pindah tempat, peringatan jadwal padat (tersimpan di Firestore) | |
| 5. Travel Mode & Mobile | Agenda, navigasi Google Maps, progres, pengingat jadwal lokal, simpan trip offline, check-in GPS radius 100 m, riwayat check-in, peta tempat | |
| 6. Social & Marketplace | Like, komentar, simpan, follow, rating dan review terverifikasi, simulasi bayar, dashboard creator, security rules (sudah diuji di emulator) | |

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

Login Google sempat gagal karena SHA-1 laptop build belum terdaftar di Firebase. SHA-1 sudah ditambahkan dan `google-services.json` sudah diganti.

### Catatan izin

Sejak 7 Desember izin kontak tidak lagi diminta setelah login. Izin baru diminta saat pengguna membuka Teman, lalu Tambah teman, lalu "Cari dari kontak HP".

## Pengembangan 7 Desember (`pengembangan-viter`)

Belum di-commit saat catatan ini ditulis. `flutter analyze` hanya info lama, 265 tes lolos, rules diuji di emulator 112 dari 112.

| Poin | Hasil |
|---|---|
| 1. Mode tamu | "Lihat-lihat dulu tanpa akun" di halaman login. Tamu bisa melihat Explore, Cari, dan katalog tiket. Detail itinerary, Trip Saya, Profil, wishlist, beli, dan komentar meminta masuk dulu. |
| 2. `adopt_customize` dan `lib/travel_mode/` | Dipindah ke `arsip_modul/` di folder TubesPemob (di luar repo), dengan catatan `BACA.md`. `check_in_service.dart` dan `notification_service.dart` masih dipakai, jadi tetap di `lib/travel_mode/`. |
| 3. Izin kontak | Dipakai untuk fitur Teman: cari username, cari dari kontak HP, permintaan pertemanan (terima atau tolak), dan chat khusus teman. Tetap ada Pengikut dan Mengikuti seperti sebelumnya. |
| 4. UI/UX | Teks yang berdempet dirapikan (rincian pesanan, banner, editor hari, pengeluaran, recap). Splash beranimasi saat aplikasi dibuka, transisi pudar saat pindah konteks (onboarding, login, logout), pudar saat ganti tab, dan centang beranimasi di momen berhasil. Semua animasi mati kalau "kurangi animasi" aktif di HP. |
| 5. Transaksi | Itinerary tidak lagi dijual, semua gratis. Yang bisa dibeli hanya tiket masuk tempat wisata, dengan tanggal berlaku. Sewa, pemandu, dan souvenir tidak jadi transaksi; ditulis di halaman tempat sebagai "Juga ada di sini" tanpa harga. Pembayaran masih simulasi. |
| 6. Data tempat wisata | `lib/data/places.dart`: 26 tempat, masing-masing dengan alamat, jam buka, deskripsi, tiket (`offers`, 15 tempat), dan keterangan lain (`extras`). |
| 7. Batasan wilayah dan hari | Hanya peringatan, tidak memblokir: tempat yang belum buka atau sudah tutup di jam jadwal, tempat yang jauh dari tempat lain di hari yang sama, dan jeda yang terlalu pendek untuk jarak perjalanannya. Tanggal tiket mengikuti hari kunjungan di trip. |

### Perlu dicek tim

- **Harga tiket, jam buka, alamat, dan keterangan di katalog** (`places.dart`) masih data contoh yang disusun dari informasi umum. Mohon dicek dan disesuaikan sebelum dipakai untuk demo. Di aplikasi sudah tertulis "Harga dari katalog NgikutAja. Pembayaran masih simulasi."
- **Pelabuhan Ajibata belum punya titik peta**, jadi tidak ikut peringatan jarak dan check-in di sana manual.
- **Privasi nomor HP.** Nomor disimpan sebagai hash SHA-256 di `phoneIndex`, bukan teks biasa, dan tidak tampil di profil. Karena jumlah nomor HP terbatas, hash ini masih bisa ditebak dengan mencoba semua nomor. Untuk tugas kuliah cukup, tapi jangan dianggap enkripsi.

### Pembayaran Midtrans sandbox (8 Desember)

Backend pembayaran ada di [`backend/`](backend/README.md) (Vercel). Panduan lengkap memasang, mengisi kunci, dan mencoba di sandbox ada di `backend/README.md`.

- Aplikasi memakai Midtrans kalau dibuild dengan `--dart-define=PAYMENT_API=<alamat Vercel>`. Tanpa itu tetap simulasi.
- Server Key Midtrans dan kunci service account Firebase hanya disimpan di Vercel, tidak di aplikasi atau repo.
- Status pesanan Midtrans hanya diubah backend setelah dicek ke API status Midtrans. `firestore.rules` menolak aplikasi menandai pesanan Midtrans lunas sendiri.
- Diuji: tes backend (`npm test`, 12 tes), tes aplikasi untuk alur Midtrans (7 tes), rules di emulator (123 dari 123), dan pembuatan transaksi Snap sungguhan di sandbox Midtrans dengan Server Key akun tim (berhasil, HTTP 201).
- Backend sudah terpasang di `https://ngikutaja-payment.vercel.app`.
- Diuji di HP Samsung (8 Desember): beli 1 tiket Istana Maimun, halaman Midtrans sandbox terbuka, bayar dengan kartu uji, lalu status di aplikasi berubah sendiri menjadi berhasil dengan metode "Kartu". Notifikasi saat itu dikirim manual ke `/api/notify` karena Payment Notification URL di dashboard Midtrans belum diisi; isinya tetap dicek ulang ke API status Midtrans.
- Bug yang ketemu dan sudah diperbaiki: aplikasi membaca dokumen pesanan sebelum membuatnya, dan rules menolak membaca dokumen yang belum ada. Sekarang aplikasi langsung menulis, dan rules mengizinkan pembeli membaca dokumen pesanan yang belum ada.
- Payment Notification URL sudah diisi dan rules sudah dipasang. Uji kedua (beli tiket Tjong A Fie Mansion, bayar kartu uji) berubah menjadi berhasil di aplikasi secara otomatis begitu halaman Midtrans ditutup, tanpa bantuan manual.
- Perbaikan dari uji ini: banner "Anda kembali online" tidak lagi muncul setiap kembali dari halaman Midtrans (atau aplikasi lain). Saat aplikasi di belakang, Android membatasi jaringannya sehingga cek koneksi gagal palsu; sekarang status koneksi tidak diubah selama aplikasi di belakang dan dicek ulang saat kembali.

### API pihak ketiga (8 Desember)

| API | Di aplikasi | Status |
|---|---|---|
| Nominatim | Pemilih titik peta (tambah atau ubah stop): kolom cari nama tempat, hasil di bawah kolom, peta pindah ke tempat yang dipilih. Kalau nama stop sudah diisi, langsung dicari sekali saat halaman dibuka. | Jalan, diuji di emulator |
| OSRM | Kartu "Berikutnya" di Travel Mode (jarak dan waktu dari stop sebelumnya) dan halaman Navigasi (dari posisi HP, atau dari stop sebelumnya kalau posisi belum terbaca). Kalau OSRM gagal, tampil perkiraan "sekitar X km". | Jalan, diuji di emulator |
| Open-Meteo | Kartu "Prakiraan cuaca" di detail trip (trip diadopsi atau berjalan) dan "Cuaca hari ini" di Travel Mode. Hanya 16 hari ke depan; di luar itu ada keterangan. Sumber data ditulis di kartu. | Jalan, diuji di emulator |
| FCM | Token HP disimpan di `users/{uid}.fcmTokens`. Backend `/api/push` mengirim notifikasi like, komentar, dan pengikut baru (hanya kalau "Interaksi sosial" di Pengaturan aktif), dan `/api/notify` mengirim "Pembayaran berhasil". Token dihapus saat keluar akun. | Jalan, diuji di emulator dan HP Samsung |
| Cloudinary | Foto baru diunggah ke Cloudinary lewat tanda tangan dari backend `/api/upload-sign`, lalu alamat fotonya menggantikan foto lokal di itinerary dan trip. Foto ditampilkan dengan ukuran yang diperkecil otomatis. | Jalan, diuji di emulator |

Nominatim, OSRM, dan Open-Meteo gratis tanpa kunci, dan hanya dipanggil saat aplikasi berjalan sungguhan (tidak saat tes). FCM dan Cloudinary hanya aktif kalau aplikasi dibuild dengan `PAYMENT_API`. Cara memasang ada di [`backend/README.md`](backend/README.md).

Uji di emulator (trip "3 Hari Kuliner dan Sejarah di Medan" berangkat 8 Desember, GPS emulator diarahkan ke Medan):

- Detail trip: prakiraan Hari 1 sampai 3 dari Open-Meteo (badai petir dan hujan sedang, 24 sampai 32°C).
- Navigasi ke Soto Kesawan dari Lapangan Merdeka: 1,9 km lewat jalan, sekitar 4 menit.
- Check-in Soto Kesawan lalu Istana Maimun: kartu "Berikutnya" menampilkan 3,1 km dan 4 menit ke Istana Maimun, lalu 618 m dan 1 menit ke Masjid Raya.
- Cari "Merdeka Walk" di pemilih titik: hasil "Merdeka Walk Skatepark, Kesawan", peta pindah ke Lapangan Merdeka.
- Tambah foto di Travel Mode (dari galeri): foto terunggah ke Cloudinary di folder `ngikutaja/<uid>`, alamatnya menggantikan foto lokal di trip, dan foto masih ada setelah aplikasi ditutup paksa lalu dibuka lagi. Versi yang diperkecil (`f_auto,q_auto,w_1120`) dikirim sebagai WebP.
- Beli 1 tiket Tjong A Fie Mansion lewat Midtrans sandbox (kartu uji): notifikasi "Pembayaran berhasil" masuk ke HP lewat FCM beberapa detik setelah bayar, lengkap dengan nama tiket dan kode pesanan. Di emulator, Android sempat menutup aplikasi selama halaman Midtrans terbuka; setelah dibuka lagi, status pesanan tetap "Berhasil" karena dibaca dari server.

Bug yang ketemu dan sudah diperbaiki: setelah check-in, kartu "Berikutnya" tetap menampilkan perkiraan dan tidak meminta rute jalan ke stop baru, karena widgetnya dipakai ulang. Sekarang rute diminta lagi setiap pasangan stopnya berganti (ada tes di `test/open_apis_test.dart`).

Uji dua akun (8 Desember): HP Samsung dengan akun `@privatevitt` ("Interaksi sosial" dinyalakan), emulator dengan akun `@medanvisitof`.

- Follow dari emulator saat aplikasi di Samsung terbuka: banner "Pengikut baru: tesakun mulai mengikutimu." muncul (ditampilkan aplikasi sendiri).
- Like dan komentar di itinerary "iya" saat aplikasi Samsung di belakang: notifikasi "Suka baru" dan "Komentar baru" (dengan isi komentarnya) dikirim sistem lewat FCM, dikelompokkan jadi satu.
- Permintaan teman dari emulator lewat username: di Samsung langsung muncul "1 permintaan baru", diterima, lalu kedua akun saling ada di daftar Teman.
- Chat dua arah: pesan dari Samsung muncul di emulator dan balasannya muncul di Samsung tanpa perlu dimuat ulang.

Belum diuji: cari teman dari kontak HP (butuh nomor HP salah satu akun tersimpan di kontak HP lainnya).

**Push untuk chat (ditambahkan setelah uji ini).** Setiap pesan ke teman dikabarkan lewat `/api/push` (jenis `chat`): backend memastikan kedua akun berteman dan pesannya memang dikirim pengirim, lalu mengirim notifikasi berjudul nama pengirim dengan potongan pesannya. Pesan beruntun dari satu teman menggantikan notifikasi sebelumnya, dan tidak muncul kalau chat dengan teman itu sedang dibuka. Pilihan baru di Pengaturan: "Pesan dari teman" (bawaan nyala). Kode dan tes selesai (backend 27 tes); perlu `npx vercel --prod` sebelum bisa dicoba di HP.

### Tampilan baru gaya feed (8 Desember)

Masukan: tampilan terasa numpuk. Pola tata letak diambil dari rekaman TikTok dan Instagram (pencarian, feed, kotak masuk, profil), warna dan huruf NgikutAja tetap.

| Layar | Perubahan |
|---|---|
| Explore | Tab teks bergaris bawah. Kota populer jadi deretan lingkaran (plus "Semua kota"). Feed jadi grid dua kolom foto tegak: kota dan jumlah suka di atas foto, judul dan creator di bawahnya. Kotak "Tempat wisata" pindah ke Cari. |
| Detail itinerary | Ketuk dua kali foto untuk suka (hati besar muncul lalu memudar; tidak pernah membatalkan suka). Baris ikon suka, komentar, bagikan, simpan di bawah foto. Rating, tagar, dan ringkasan (hari, tempat, biaya, adopsi) masing-masing satu baris. Satu pemilih hari untuk peta dan jadwal. Baris tautan "Info tempat/Tiket masuk" dihapus: stop diketuk langsung, dan stop yang menjual tiket bertulisan "Tiket Rp...". |
| Detail trip | Satu tombol utama (Buka Travel Mode saat berjalan, Customize sebelum itu), Customize dan Anggota sebagai tombol ikon. Fitur perjalanan jadi deretan ikon bulat yang bisa digeser, keterangannya dibacakan pembaca layar. Akses halaman tempat pindah ke lembar stop. |
| Profil | Menu (Teman, Creator dashboard, Pesanan, Pengaturan) di ikon menu kanan atas. Tombol Edit profil dan Teman bersebelahan. Grid tiga kolom dengan tab Itinerary saya dan Disimpan. Profil creator lain memakai grid yang sama. |
| Pesan | Kotak masuk dengan tab Pesan dan Permintaan. Setiap baris: pesan terakhir (dari ringkasan di dokumen pertemanan, tanpa membuka chat), waktu, dan titik teal kalau belum dibaca. Ikon chat di Explore diberi titik kalau ada pesan belum dibaca atau permintaan teman. |
| Detail kecil | Angka ringkas (1,2 rb), getar halus saat menyukai, hati membesar sebentar saat disukai, kotak hari tanpa bingkai, tab yang sama di Cari, Trip Saya, dan ulasan. Semua animasi mati kalau "kurangi animasi" aktif. |

Diuji di emulator (Explore, detail itinerary, ketuk dua kali, detail trip, profil, menu, kotak masuk). Tes otomatis 301 lolos, termasuk tes baru di `test/social_ui_test.dart`.

### Chat, komentar, Cari akun, bagikan, dan notifikasi (8 Desember)

Masukan: chat seperti DM (contoh foto di `assets/`), komentar bisa disukai dan diedit, Cari bisa mencari orang, dan pola dari rekaman Instagram (bagikan ke teman, notifikasi). Video call dan voice call ditunda.

| Fitur | Isi |
|---|---|
| Chat | Tampilan seperti DM: avatar dan nama di tengah atas, gelembung bulat, pemisah waktu, kolom pesan berbentuk pil dengan tombol + dan mikrofon. "Mengirim...", "Terkirim", "Dilihat", atau "Gagal terkirim" di bawah pesan terakhir sendiri. |
| Isi pesan | Foto (tombol +, diunggah ke Cloudinary), pesan suara sampai 2 menit (tekan mikrofon, kirim atau buang), balasan dengan kutipan, reaksi emoji (tekan lama, atau ketuk dua kali untuk hati), salin teks, kirim ulang yang gagal, hapus pesan sendiri untuk kedua orang. |
| Teman | Tanda "sedang mengetik..." (titik bergerak di chat dan di kotak masuk), status aktif: titik hijau saat online, "Aktif 5 menit yang lalu" saat tidak. Bisa dimatikan di Pengaturan, bagian Privasi. |
| Komentar | Hati untuk menyukai komentar (dengan jumlahnya), komentar sendiri bisa diedit dan ditandai "(diedit)". |
| Cari | Tab Akun: cari creator atau pengguna dari nama atau username, lalu Ikuti langsung dari hasil. |
| Bagikan | Tombol bagikan di itinerary membuka lembar: cari teman, pilih beberapa, tulis pesan, kirim. Itinerary muncul sebagai kartu di chat dan bisa diketuk. Juga ke aplikasi lain dan salin teks. |
| Notifikasi | Data asli dari server (dibuat backend saat ada suka, komentar, pengikut baru, dan pembayaran), dikelompokkan Hari ini, Kemarin, 7 hari terakhir, Sebelumnya. Suka di itinerary yang sama digabung ("Ani, Budi, dan 3 lainnya"), sampul itinerary di kanan, pengikut baru dengan tombol Ikuti balik. |

Struktur data baru: pesan chat boleh berisi `photo`, `audio`, `duration`, `replyTo`, `itinerary`, `reactions`; dokumen pertemanan menyimpan `seen` dan `typing`; `presence/{uid}` (hanya teman yang bisa membaca); `users/{uid}/notifications` (hanya dibuat backend); komentar menyimpan `likedBy` dan `editedAt`. Rules diuji di emulator: 169 dari 169.

Diuji di emulator dan HP Samsung (8 Desember, setelah rules dan backend dipasang): status aktif (titik hijau dan "Aktif sekarang" di kedua HP), "sedang mengetik..." dengan titik bergerak, "Dilihat", reaksi ❤️ terlihat di HP lain, foto chat terunggah ("Mengirim..." lalu "Dilihat"), pesan suara dua arah (bug: setelah pesan baru masuk, keadaan pemutar sempat pindah ke gelembung lain; sudah diperbaiki dengan kunci per pesan), dan kartu itinerary yang dibagikan dari HP lain.

### Beranda dan cerita (8 Desember)

- **Explore jadi beranda**: deretan cerita (Cerita Anda, lalu teman dan akun yang diikuti; cincin teal = belum dilihat), lalu postingan itinerary dari teman, yang diikuti, dan milik sendiri (kepala creator, foto besar yang bisa diketuk dua kali untuk suka, baris aksi, judul). Belum mengikuti siapa pun: ajakan "Cari creator" dan "Tambah teman" plus itinerary populer.
- **Cari jadi jelajah**: kota populer, tempat wisata, dan grid Trending yang dulu di Explore. Tab Kota/Itinerary/Akun dan riwayat pencarian muncul saat kolom cari diketuk.
- **Cerita**: foto (kamera atau galeri) dengan teks pendek, berlaku 24 jam (`stories/{id}`, foto di Cloudinary). Pemutar layar penuh: garis kemajuan, ketuk kanan/kiri, tahan untuk jeda, geser ke bawah untuk menutup, balas teman lewat chat (berkutipan "Cerita") atau kirim hati, hapus cerita sendiri. Rules diuji di emulator: 179 dari 179.

**Editor cerita seperti contoh video** (rekaman Instagram di `assets/`):

- Mulai dari kamera, galeri, atau "Teks saja" di atas latar warna (ganti warna dengan ikon palet).
- Teks (Aa) dengan tujuh warna dan latar teks; semua hiasan bisa digeser, dicubit untuk memperbesar atau memutar, dan diseret ke tempat sampah.
- Laci stiker dengan kolom cari: Lokasi, Sebut (@teman), Itinerary (kartu yang bisa diketuk penonton), Pertanyaan, Polling, Slider emoji, Hitung mundur, Cuaca (Open-Meteo dari lokasi HP), Jam, Tagar, Emoji.
- Keterangan, lalu bagikan ke **Cerita Anda** (teman dan pengikut) atau **Teman Dekat** (hanya teman; koleksi `closeStories`, rules menolak akun lain). Keluar dari editor yang berisi meminta konfirmasi.
- Pemutar: penonton memilih di polling (lalu melihat persentase), menggeser slider, menjawab pertanyaan (hanya pemilik yang melihat jawabannya), dan mengetuk stiker lokasi, tagar, sebut, atau itinerary. Pemilik melihat "Dilihat oleh", hasil polling, rata-rata slider, dan jawaban.
- Tidak dibuat: musik (butuh sumber lagu berlisensi) dan GIF (butuh kunci layanan GIF).

Rules diuji di emulator: 200 dari 200. Tes otomatis: 333.

Perlu dipasang: `firebase deploy --only firestore:rules --project ngikutaja-f9341` (rules cerita dan Teman Dekat belum ada di server) dan `npx vercel --prod` di `backend/` kalau belum. Sebelum itu, server menolak reaksi, dilihat, mengetik, status aktif, foto, suara, dan notifikasi (aplikasi tetap jalan, fitur itu belum tersimpan).

### Halaman postingan dan peta rute asli (8 Desember)

- **Postingan dulu, baru detail**: mengetuk postingan di Explore (foto, judul, atau kartu itinerary populer) membuka halaman Postingan (`post_page.dart`): kepala creator dengan tombol Ikuti, foto (ketuk dua kali untuk suka), bilah **Adopt itinerary** tepat di bawah foto, baris aksi, judul dan deskripsi, "Lihat jadwal dan rute", pratinjau dua komentar, "Tulis komentar", dan tanggal. Tamu boleh melihat postingan; adopt dan jadwal lengkap meminta masuk.
- **Peta rute asli** menggantikan gambar "Peta sementara" di detail itinerary (per hari) dan di rekap trip: peta OpenStreetMap, garis rute mengikuti jalan (OSRM, kalau gagal jadi garis lurus), penanda bernomor sesuai urutan. Ketuk peta untuk membukanya layar penuh (bisa digeser dan dicubit). Tempat tanpa titik lokasi tidak digambar dan disebut jumlahnya; hari tanpa titik sama sekali menampilkan catatan, bukan peta palsu.

Diuji di emulator: postingan "iya" (bilah adopt, jadwal), peta Hari 1 "3 Hari Kuliner dan Sejarah di Medan" dan layar penuhnya. Tes otomatis: 333.

### Postingan layar penuh, video itinerary, dan musik cerita (8 Desember)

- **Postingan layar penuh seperti Reels** (`post_page.dart`): mengetuk postingan di Explore membuka foto atau video selayar penuh. Geser ke atas untuk postingan berikutnya; setelah postingan dari lingkaran akun habis, itinerary populer lain menyusul dengan keterangan "Disarankan untukmu", lalu halaman akhir dengan tombol ke Cari. Aksi di kanan (suka, komentar, kirim, simpan), creator dan tombol Ikuti di kiri bawah, lalu tombol **Jadwal dan rute** dan **Adopt itinerary**. Ketuk dua kali untuk suka; ketuk video untuk jeda.
- **Bingkai mengikuti foto atau video**: di feed, bingkai postingan memakai bentuk foto aslinya (lanskap tetap lanskap, sampai 1,91:1; potret paling tinggi 4:5 seperti Instagram). Di layar penuh, foto dan video tampil utuh tanpa dipotong. Pratinjau di form Buat Itinerary memakai bingkai yang sama dengan feed.
- **Video itinerary**: sampul bisa foto atau video (rekam atau dari galeri, paling lama 60 detik dan 40 MB). Video diunggah ke Cloudinary di latar belakang; tanpa foto sampul, bingkai pertama video jadi sampulnya. Publish menunggu unggahan video paling lama 5 menit; kalau belum selesai, itinerary dipublish dulu dan alamat videonya ditulis ke server begitu unggahan selesai. Grid, profil, dan feed memberi tanda video. Field baru `video` di `itineraries` dan draft (rules tidak perlu diubah).
- **Musik cerita dari link YouTube** (`story_music.dart`): tombol musik di editor cerita (atau stiker "Musik"). Tempel link (youtu.be, watch, shorts, music.youtube.com; `t=` dipakai sebagai awal), judul dibaca dari oEmbed YouTube, lalu pilih panjang bagian (5, 10, atau 15 detik) dan titik mulai dengan slider, dengarkan dulu, lalu pakai. Satu cerita satu lagu; cerita bermusik berjalan sepanjang bagian lagunya. Lagu diputar lewat pemutar resmi YouTube yang tampil di stiker (minimal 200 x 200, sesuai aturan YouTube: suara tidak boleh dipisah dari video atau diputar tersembunyi). Di editor, stiker tampil kecil seperti stiker musik Instagram (gambar video, judul, channel) dan bisa dicubit untuk diperbesar atau diperkecil. Begitu cerita dibuka penonton, stiker langsung menjadi pemutar YouTube (minimal 200 x 200 di layar, berapa pun ukuran stikernya) dan lagu diputar sendiri (diuji di emulator: berbunyi tanpa diketuk). Selama pemutar dimuat, waktu cerita berhenti; begitu lagu berjalan, hitungan cerita mulai dari awal supaya seluruh bagian lagu terdengar. Menahan cerita menjeda lagu, dan menjeda lewat tombol YouTube ikut menahan cerita. Kalau perangkat menolak putar otomatis, tombol putar YouTube tampil dan cukup ditekan sekali. Video yang pemiliknya melarang disematkan ditolak dengan pesan.

Diuji di emulator: geser postingan layar penuh dan saran, foto lanskap tampil utuh, pilih video dari galeri lalu pratinjau, unggah video ke Cloudinary dan sampul dari bingkai pertama (draft "Uji video itinerary" milik akun uji), pemilih musik (Big Buck Bunny dari Blender, mulai 1:00 dari `t=60`, putar bagian), stiker musik di editor, dan lagu berjalan di cerita Teman Dekat setelah tombol putar ditekan (cerita uji sudah dihapus). Tes otomatis: 367.

- **Musik postingan dari Jamendo** (`post_music_picker.dart`, `music_api.dart`): di Buat itinerary ada baris "Tambah musik". Creator mencari lagu (kosong = populer minggu ini), mendengarkan pratinjau, memilih bagian 15 atau 30 detik dengan slider, lalu memakainya. Di postingan layar penuh, baris "♪ judul, artis" tampil di bawah nama creator dan lagunya berputar otomatis di latar selama postingan tampil (bagian lagu diulang); berhenti saat digeser ke postingan lain atau aplikasi ditutup. Ketuk baris itu untuk info lagu: pencipta, keterangan "Lagu dari Jamendo, berlisensi Creative Commons", tautan lisensi, tautan ke halaman lagu di Jamendo (syarat API Jamendo), dan tombol matikan musik. Itinerary bervideo yang bermusik memutar videonya tanpa suara. Kartu feed menampilkan baris lagu kecil di bawah nama creator. Field baru `music` di `itineraries` dan draft (rules tidak perlu diubah).
- Musik postingan butuh client id Jamendo milik tim (daftar gratis di devportal.jamendo.com, hanya untuk pemakaian non-komersial). Tanpa itu, pemilih lagu menampilkan cara mengaktifkannya. Diuji di emulator dengan build yang memakai client id tim: daftar lagu populer tampil, pratinjau lagu berbunyi (track audio aktif), pilih bagian 30 detik, dan baris musik muncul di form.
- **Perbaikan 8 Desember malam**: (1) saat aplikasi dibuka dengan akun yang sudah login, beranda tidak lagi sempat menampilkan data contoh akun demo (Dinda Saragi); layar pembuka tetap tampil sampai data akun terpasang (paling lama 6 detik menunggu profil). (2) Musik postingan dan pratinjau lagu memakai just_audio (ExoPlayer) dan streaming mp31; sebelumnya pemutar bawaan Android menyerah setelah 30 detik menyiapkan lagu sehingga musik tidak bunyi. (3) Notifikasi: ketuk notif suka membuka postingannya (layar penuh), ketuk notif komentar membuka komentar dan langsung menggulir serta menyorot komentar yang dimaksud. (4) Pratinjau lagu tidak lagi menampilkan "Lagu ini belum bisa diputar" saat pemuatan dibatalkan oleh ketukan lain (pilih lagu, Dengarkan lagi); memilih lagu yang sedang diputar tidak menghentikan pratinjaunya; potongan lagu dimuat sekali jalan. Diuji di Samsung (log "Connection aborted") lalu di emulator setelah perbaikan.
- **Perbaikan 9 Desember (daftar dari tester)**: (1) PERMISSION_DENIED saat memuat trip dan riwayat pembelian kosong setelah login ulang: sinkronisasi hanya berjalan untuk akun Firebase yang sedang aktif, bacaan yang ditolak dicoba lagi sebentar (tepat setelah login), hasil yang selesai setelah logout atau ganti akun dibuang, dan kalau tetap gagal data yang ada tidak diganti daftar kosong (muncul pesan dengan Coba lagi). (2) Customize trip hanya punya satu tombol simpan ("Simpan perubahan" di bawah). (3) Login dengan email yang tidak terdaftar atau akun yang sudah dihapus: Firebase (perlindungan enumerasi email) menjawab sama seperti password salah, jadi pesannya kini "Email atau password salah, atau akun belum terdaftar" beserta arahan daftar ulang; kalau Firebase menjawab user-not-found, muncul "Akun belum terdaftar". (4) Daftar akun menerima semua email yang formatnya benar (Gmail, email kampus USU, dan lainnya); halaman Syarat ikut diubah.
- **Suara postingan seperti Instagram**: video di feed Explore berputar sendiri saat postingannya paling terlihat (tanpa suara), dan berhenti saat pindah tab atau membuka halaman lain. Tombol speaker di pojok kanan bawah postingan bervideo atau bermusik menyalakan suara video dan musiknya; pilihannya berlaku untuk semua postingan, termasuk postingan layar penuh (tombol speaker di kolom aksi kanan). Musik feed ikut berhenti saat aplikasi ditutup. Teks kota yang kosong tidak lagi menampilkan koma di depan.
- **Cara build dengan semua layanan**: salin `dart_defines.example.json` menjadi `dart_defines.json` (file ini diabaikan git), isi client id Jamendo, lalu `flutter build apk --dart-define-from-file=dart_defines.json` (atau `flutter run --dart-define-from-file=dart_defines.json`).

Build untuk mencoba unggah video, push, dan pembayaran harus memakai `--dart-define=PAYMENT_API=https://ngikutaja-payment.vercel.app`; tanpa itu pengunggah mati tanpa pesan.

### Maskot Tunas dan chatbot (9 Desember)

- **Maskot Tunas** (`widgets/mascot.dart`): tunas teal berdaun kuning, digambar dengan kode (bukan gambar) jadi tetap tajam di semua ukuran. Punya 10 ekspresi (diam, senang, bicara, berpikir, melambai, mengedip, kaget, sedih, cinta, bersorak), berkedip dan melirik sendiri, dan melompat kegirangan saat diketuk. Gerak berjalan 5 detik setiap Tunas muncul, diketuk, atau berganti ekspresi, lalu diam (aturan aksesibilitas WCAG 2.2.2: gerak otomatis lebih dari 5 detik harus bisa dihentikan; sekaligus beranda tidak menggambar ulang terus). Gerakannya berhenti total kalau pengaturan "kurangi gerakan" di HP aktif. Animasi di tab yang sedang tidak tampil dihentikan (`TickerMode` di `home_shell.dart`) supaya tidak menghabiskan baterai.
- **Layar pembuka**: Tunas muncul dan melambai dulu, lalu logo NgikutAja tumbuh di bawahnya.
- **Ikon aplikasi** Android, iOS, dan web diganti wajah Tunas. Sketsa dan berkas sumbernya ada di `C:\TubesPemob\assets\maskot\sketsa` (di luar git).
- **Chatbot Tunas** (`features/tunas/`): tombol Tunas di kepala Explore membuka "Tanya Tunas". Tunas memakai Gemini lewat Firebase AI Logic dan membaca data aplikasi lewat pemanggilan fungsi: cari itinerary (kota, kata kunci, jumlah hari, budget), jadwal lengkap satu itinerary, tempat wisata (jam buka, harga tiket), dan trip milik pengguna. Itinerary dan tempat yang disebut tampil sebagai kartu yang bisa diketuk. Ekspresi Tunas mengikuti percakapan: berpikir saat menunggu, bicara saat jawaban muncul, sedih saat gagal. Ada saran pertanyaan, "Coba lagi", dan "Mulai obrolan baru". Model bisa diganti saat build lewat `GEMINI_MODEL`.
- **Syarat Tunas bisa menjawab** (dikerjakan pemilik project Firebase): (1) Firebase Console, AI Logic, Get started, pilih Gemini Developer API. (2) Sejak November 2026 Firebase mewajibkan App Check untuk AI Logic. Daftarkan token debug: Security, App Check, tab Apps, menu titik tiga di aplikasi Android, Manage debug tokens, Add debug token, lalu isi dengan nilai `APP_CHECK_DEBUG_TOKEN` dari `dart_defines.json`. Selama APK dibagikan langsung (bukan lewat Play Store), token ini juga dipakai build rilis; kalau bocor, cabut di halaman yang sama lalu buat token baru. App Check baru dinyalakan saat Tunas pertama kali ditanya, jadi feed dan bagian lain tidak ikut menunggu kalau token bermasalah. Di web Tunas belum bisa dipakai (App Check web butuh kunci reCAPTCHA).

Diuji di emulator: maskot di layar pembuka, ikon launcher, tombol Tunas di Explore, halaman Tanya Tunas, pesan App Check saat token belum terdaftar, serta "Coba lagi" (mengganti gelembung kendala, pertanyaan tidak diulang) dan "Mulai obrolan baru". Jawaban Gemini belum bisa diuji karena AI Logic dan token debug belum diaktifkan. Tes otomatis: 379.

### Itinerary berbayar dan kembali dari Midtrans (16 Desember)

- **Itinerary berbayar**: di halaman Publish creator memilih Gratis atau Berbayar (Rp5.000 sampai Rp1.000.000, minimal 2 hari). Itinerary hasil adaptasi (basedOn) hanya bisa gratis. Orang lain melihat Hari 1 lengkap; hari lain tampil terkunci dengan jumlah aktivitasnya, dan tombol Adopt diganti "Beli". Pembelian lewat Midtrans (halaman Beli itinerary, status "Pembayaran berhasil! Itinerary sudah terbuka", tombol "Adopt sekarang"). Riwayat ada di Pesanan saya dengan tombol "Buka itinerary". Pencarian punya filter Harga (Semua, Gratis, Berbayar), kartu feed dan wishlist menampilkan harga, Tunas tahu harganya.
- **Data**: dokumen `itineraries/{id}` berisi `price`, `lockedStops` (jumlah aktivitas terkunci per hari), `estimate`, `places`, dan `plan` yang hanya memuat Hari 1. Jadwal lengkap ada di `itineraries/{id}/paid/full`, hanya bisa dibaca creator dan pembeli. Tanda sudah membeli: `users/{uid}/unlocked/{id}`, hanya ditulis backend setelah Midtrans mengonfirmasi (rules menolak tulisan dari aplikasi). Pesanan itinerary: `purchases/{id}` dengan `kind: 'itinerary'` dan `itineraryId` (tanpa `placeId`); rules mewajibkan gateway Midtrans, harga sama dengan harga itinerary, dan bukan itinerary milik sendiri.
- **Kembali dari Midtrans**: dulu Midtrans mengarahkan ke example.com (Finish Redirect URL bawaan dashboard). Sekarang `/api/snap` mengirim `callbacks.finish` ke `/api/finish` di backend yang sama, dan halaman itu membuka aplikasi lewat `ngikutaja://bayar-selesai`. Android: MainActivity `singleTask` (halaman Midtrans di atasnya ikut tertutup) dan intent filter skema `ngikutaja`.
- **Perlu dipasang**: rules (`firebase deploy --only firestore:rules,firestore:indexes`) dan backend (Vercel) baru, sebelum itinerary berbayar bisa diterbitkan dan dibeli.
- Tes: Flutter `test/paid_itinerary_test.dart`, backend `node --test` (36), rules di emulator (124).

### Uji di HP Samsung dengan akun (8 Desember)

Build debug di Samsung SM-S908E, setelah `firestore.rules` terbaru dipasang. Semua lolos, tanpa error di log:

- Profil termuat dari akun (itinerary, teman, wishlist, pesanan).
- Teman: halaman kosong, Tambah teman, cari username (membaca profil publik tanpa ditolak server).
- Detail itinerary terbuka untuk akun yang login; status bar berubah krem saat digulir; tautan "Tiket masuk" dan "Info tempat" per stop.
- Adopt itinerary (pengingat dimatikan agar tidak ada notifikasi uji), lalu dari jadwal trip beli 2 tiket Istana Maimun. Tanggal tiket otomatis 15 Desember (Hari 1 trip), bayar QRIS simulasi berhasil.
- Aplikasi ditutup paksa lalu dibuka lagi: pesanan (status Berhasil) dan trip hasil adopt dimuat dari server.

Belum diuji karena butuh akun kedua atau trip yang sedang berjalan: terima permintaan teman, chat, cari dari kontak HP, dan check-in. Perbaikan kecil dari uji ini: kalimat kosong di halaman Teman tidak lagi menjanjikan "diajak ke trip" (undangan trip masih lewat username di halaman Anggota), titik setelah "Berangkat N hari lagi", dan bio kosong tidak menyisakan ruang di profil.

### Uji di emulator Android (7 Desember)

Emulator Android 17 (API 37), build debug. Yang dicoba: buka pertama kali (splash, onboarding, login), masuk sebagai tamu, ketuk itinerary dan tab Trip Saya sebagai tamu (sheet "Masuk dulu" muncul), katalog tiket dan halaman tempat. Temuan yang sudah diperbaiki:

- **Splash bawaan Android 12+ memotong logo.** Android memasang ikon splash di dalam masker lingkaran, jadi "Aja" dan tagline terpotong, lalu splash Flutter muncul dengan ukuran berbeda. Sekarang splash bawaan hanya warna tinta, lalu logo dan garis rute digambar Flutter. Pengaturannya di `flutter_native_splash` (`pubspec.yaml`); kalau diubah, jalankan `dart run flutter_native_splash:create`.
- **Pesan error teknis tampil ke pengguna**, misalnya "TimeoutException after 0:00:15". Sekarang pesannya kalimat biasa dengan tombol "Coba lagi". Detail teknisnya tetap masuk log.
- **Muatan pertama dari Firestore setelah instal** di emulator lebih dari 15 detik. Percobaan kedua langsung berhasil. Sekarang pengguna bisa menekan "Coba lagi".
- **Teks lewat di bawah jam status bar** di halaman berfoto besar (detail itinerary, detail trip, tempat wisata, stop Travel Mode) saat digulir. Sekarang status bar diberi latar krem dan ikon gelap begitu halaman mulai digulir (`HeroScrim`).
- **Kolom tanggal kunjungan langsung merah** begitu tiket dipilih, sebelum pengguna sempat memilih tanggal. Sekarang kolomnya netral, dan keterangan di sebelah tombol "Lanjut" menulis "Pilih tanggal kunjungan dulu".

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

Rules untuk semua koleksi ada di [`firestore.rules`](firestore.rules), dan `firebase.json` sudah menunjuk ke file itu. Versi terbaru (dengan koleksi `profiles`, `phoneIndex`, `friendRequests`, `friendships` beserta `messages`, dan aturan pembelian tiket) sudah dipasang di proyek `ngikutaja-f9341` pada 7 Desember. Pemasangan harus memakai akun ngikutajaofficial; akun lain ditolak dengan error 403. Kalau `firestore.rules` diubah lagi, pasang ulang dari folder `NgikutAja` (file ini menggantikan rules di console Firebase):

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

- Uji cari teman dari kontak HP.
- Cek harga dan jam buka di katalog tempat.
