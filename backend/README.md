# Backend NgikutAja (Midtrans, notifikasi push, foto)

Backend kecil di Vercel (gratis, tanpa kartu kredit) untuk tiga hal yang butuh kunci rahasia, jadi tidak boleh ada di aplikasi:

| Endpoint | Fungsi |
|---|---|
| `/api/snap`, `/api/notify` | Pembayaran tiket dan itinerary berbayar lewat Midtrans Snap (lihat di bawah) |
| `/api/finish` | Halaman setelah bayar di Midtrans: membuka aplikasi lagi (`ngikutaja://bayar-selesai`) |
| `/api/push` | Notifikasi push FCM untuk like, komentar, pengikut baru, dan pesan dari teman |
| `/api/upload-sign` | Tanda tangan unggah foto ke Cloudinary |

Kunci-kunci ini hanya disimpan di environment variables Vercel. Jangan ditaruh di aplikasi atau di repo.

## Cara kerjanya

1. Pengguna menekan "Bayar" di aplikasi. Aplikasi menyimpan pesanan `pending` di Firestore (`purchases/{id}`, field `gateway: 'midtrans'`), lalu memanggil `POST /api/snap`.
2. `/api/snap` memeriksa token login Firebase pembeli, membaca pesanan, menghitung ulang total dari rincian tiket, lalu membuat transaksi Snap di Midtrans. Order ID Midtrans sama dengan id dokumen pesanan. Alamat halaman bayar disimpan di pesanan (`payUrl`).
3. Aplikasi membuka halaman pembayaran Midtrans di dalam aplikasi.
4. Midtrans mengirim notifikasi ke `POST /api/notify`. Backend mengecek status transaksi ke API status Midtrans memakai Server Key, lalu mengubah status pesanan menjadi `berhasil` atau `gagal`. Notifikasi palsu tidak bisa menandai pesanan lunas, karena statusnya selalu dicek ulang ke Midtrans.
5. Halaman status di aplikasi mengikuti dokumen pesanan di Firestore, jadi berubah sendiri.
6. Selesai di Midtrans, halaman bayar diarahkan ke `/api/finish` (dikirim sebagai `callbacks.finish`, dari host backend ini), yang membuka aplikasi lagi. Tanpa ini Midtrans memakai Finish Redirect URL di dashboard. Alamat lain bisa dipaksa lewat env `PUBLIC_BASE_URL`.

Itinerary berbayar (`kind: 'itinerary'`): `/api/snap` mengecek harga ke `itineraries/{id}`, lalu saat pembayaran berhasil `/api/notify` menulis `users/{pembeli}/unlocked/{id}`. Setelah itu pembeli bisa membaca jadwal lengkap di `itineraries/{id}/paid/full`.

Aplikasi tidak bisa menandai pesanan Midtrans lunas sendiri: `firestore.rules` menolaknya. Hanya backend (Firebase Admin SDK) yang bisa.

## Yang perlu disiapkan

| Variabel | Isi | Wajib |
|---|---|---|
| `MIDTRANS_SERVER_KEY` | Server Key dari dashboard Midtrans, mode Sandbox (diawali `SB-Mid-server-`) | Ya |
| `FIREBASE_SERVICE_ACCOUNT` | Isi file JSON dari Firebase Console > Project settings > Service accounts > Generate new private key | Ya |
| `MIDTRANS_SIGNATURE_KEY` | Signature Secret Key dari dashboard Midtrans. Hanya untuk mencatat di log kalau tanda tangan notifikasi tidak cocok | Tidak |
| `MIDTRANS_IS_PRODUCTION` | `false` untuk sandbox. Isi `true` hanya saat memakai kunci produksi | Tidak (bawaan sandbox) |
| `CLOUDINARY_CLOUD_NAME` | Cloud name dari dashboard Cloudinary | Untuk foto |
| `CLOUDINARY_API_KEY` | API Key dari dashboard Cloudinary | Untuk foto |
| `CLOUDINARY_API_SECRET` | API Secret dari dashboard Cloudinary (rahasia) | Untuk foto |

Notifikasi push memakai `FIREBASE_SERVICE_ACCOUNT` yang sama, tanpa variabel tambahan. Tanpa tiga variabel Cloudinary, `/api/upload-sign` membalas 501 dan aplikasi tetap menyimpan foto dengan cara lama (di dalam dokumen Firestore).

Client Key dan Merchant ID tidak dipakai, karena aplikasi membuka halaman Snap lewat alamatnya, bukan lewat Snap.js.

Server Key dan file JSON service account adalah rahasia. Jangan di-commit, jangan dikirim lewat chat. File JSON sudah dicegah masuk repo oleh `backend/.gitignore`, tapi lebih aman simpan di luar folder repo.

## Memasang di Vercel

Dari folder `backend`, jalankan satu per satu (beberapa perintah menunggu jawaban):

```
npm install
npx vercel login
npx vercel
```

`npx vercel` pertama kali bertanya: setup and deploy (Y), link to existing project (N), nama project (misalnya `ngikutaja-payment`), directory (Enter), override settings (N). Lalu isi environment variables:

```
npx vercel env add MIDTRANS_SERVER_KEY production
npx vercel env add MIDTRANS_IS_PRODUCTION production
```

Tempel Server Key sandbox saat diminta, lalu ketik `false` untuk `MIDTRANS_IS_PRODUCTION`. Untuk kunci admin Firebase, ganti lokasi file dengan lokasi file JSON-mu.

PowerShell (Windows):

```
Get-Content "C:\lokasi\file-firebase-adminsdk.json" -Raw | npx vercel env add FIREBASE_SERVICE_ACCOUNT production
```

Bash (Git Bash, macOS, Linux):

```
npx vercel env add FIREBASE_SERVICE_ACCOUNT production < /lokasi/file-firebase-adminsdk.json
```

Atau lewat dashboard Vercel: project > Settings > Environment Variables, tambah `FIREBASE_SERVICE_ACCOUNT` untuk Production, lalu tempel seluruh isi file JSON. Setelah itu pasang versi produksi:

```
npx vercel --prod
```

Catat alamat Production yang muncul, misalnya `https://ngikutaja-payment.vercel.app`. Pakai alamat Production ini, bukan alamat preview yang berisi kode acak: alamat preview dilindungi login Vercel, jadi Midtrans tidak bisa mengirim notifikasi ke sana.

Variabel juga bisa diisi lewat dashboard Vercel: project > Settings > Environment Variables. Setiap kali variabel diubah, jalankan `npx vercel --prod` lagi.

## Mengatur Midtrans

Di dashboard Midtrans (mode Sandbox), buka menu Settings, cari Payment Notification URL (di dokumentasi Midtrans tertulis di SETTINGS > CONFIGURATION; namanya bisa sedikit beda di dashboard baru), lalu isi:

```
https://ALAMAT-PRODUCTION-KAMU.vercel.app/api/notify
```

Tombol kirim notifikasi uji di dashboard boleh dicoba: backend membalas 200 dan mengabaikannya, karena order ID ujinya tidak ada di Firestore.

## Menyambungkan aplikasi

Alamat backend diberikan saat build (alamatnya bukan rahasia):

```
flutter run --dart-define=PAYMENT_API=https://ALAMAT-PRODUCTION-KAMU.vercel.app
flutter build apk --release --dart-define=PAYMENT_API=https://ALAMAT-PRODUCTION-KAMU.vercel.app
```

Tanpa `PAYMENT_API`, aplikasi tetap memakai pembayaran simulasi seperti sebelumnya. Supaya tidak perlu mengetik ini setiap build, alamatnya boleh dijadikan nilai bawaan di `lib/features/service/payment_api.dart` (`String.fromEnvironment('PAYMENT_API', defaultValue: '...')`).

`firestore.rules` ikut berubah (pesanan Midtrans hanya diubah backend). Pasang ulang dengan akun ngikutajaofficial:

```
firebase deploy --only firestore:rules --project ngikutaja-f9341
```

## Mencoba di sandbox

Tidak ada uang sungguhan yang berpindah di sandbox.

1. Di aplikasi, pilih tiket lalu tekan "Bayar". Halaman Midtrans terbuka.
2. Pilih metode lalu bayar dengan simulator Midtrans:
   - QRIS: salin alamat gambar QR, lalu tempel di QRIS simulator (https://simulator.sandbox.midtrans.com).
   - Virtual account (misalnya BCA): salin nomor VA, buka simulator bank itu, lalu bayar.
   - Kartu: `4811 1111 1111 1114`, CVV `123`, tanggal kedaluwarsa kapan saja di masa depan, OTP `112233`.
3. Tutup halaman Midtrans. Dalam beberapa detik status di aplikasi menjadi "Pembayaran berhasil".

Nomor uji di atas dari dokumentasi Midtrans per Desember 2026. Kalau ditolak, cek halaman "Testing Payment on Sandbox" di dokumentasi Midtrans.

Kalau status tidak berubah, lihat log di dashboard Vercel (project > Logs) untuk `/api/notify`, dan riwayat notifikasi di dashboard Midtrans.

## Notifikasi push (FCM)

1. Setelah login, aplikasi meminta izin notifikasi (Android 13 ke atas), lalu menyimpan token HP di `users/{uid}.fcmTokens` dan pilihan notifikasi di `users/{uid}.pushPrefs` (dari Pengaturan: "Interaksi sosial" bawaan mati, "Pesan dari teman" dan "Status transaksi" bawaan nyala).
2. Saat pengguna me-like, berkomentar, atau mengikuti, aplikasi memanggil `POST /api/push`. Backend memeriksa kejadiannya benar ada di Firestore dan dibuat oleh pengguna itu, lalu mengirim push ke penerimanya kalau pilihan notifikasinya mengizinkan. Kejadian yang sama dalam 10 menit hanya dikabarkan sekali.
3. Setiap pesan chat juga dikabarkan lewat `/api/push`, setelah backend memastikan kedua akun berteman dan pesan itu memang dikirim pengirimnya. Judul notifikasi berisi nama pengirim dan isinya potongan pesan. Pesan beruntun dari satu teman menggantikan notifikasi sebelumnya, dan tidak muncul kalau chat dengan teman itu sedang dibuka.
4. Setiap like, komentar, pengikut baru, dan pembayaran juga disimpan di `users/{uid}/notifications` penerimanya (walau push dimatikan), untuk halaman Notifikasi di aplikasi. Hanya backend yang bisa membuat dokumen ini; pemiliknya hanya bisa membaca, menandai dibaca, dan menghapus. Chat tidak dicatat di sini.
5. Saat Midtrans melaporkan pembayaran berhasil atau gagal, `/api/notify` mengirim push ke pembeli.

Token HP yang sudah tidak berlaku dihapus otomatis. Saat keluar akun, token HP itu dilepas dari akun.

## Foto (Cloudinary)

1. Buat akun gratis di cloudinary.com. Di dashboard (Settings, API Keys) catat Cloud name, API Key, dan API Secret.
2. Isi `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, dan `CLOUDINARY_API_SECRET` di Vercel (API Secret pilih Secret/Sensitive), lalu `npx vercel --prod`.
3. Aplikasi meminta tanda tangan ke `/api/upload-sign`, lalu mengunggah foto langsung ke Cloudinary di folder `ngikutaja/{uid}`. Dokumen Firestore hanya menyimpan alamat foto, jadi foto tidak lagi dibatasi 400 KB, dan foto kenangan, struk, serta jurnal ikut tersimpan.

## Tes

```
npm test
```

Tes tidak memakai jaringan maupun Firebase sungguhan.

## Catatan untuk produksi

- Harga tiket saat ini ikut dikirim aplikasi (dicek hanya totalnya cocok dengan rincian). Untuk uang sungguhan, daftar harga sebaiknya disimpan di server (misalnya koleksi Firestore yang hanya bisa ditulis admin) dan dipakai `/api/snap`.
- Ganti ke kunci produksi dan `MIDTRANS_IS_PRODUCTION=true` hanya setelah akun Midtrans lolos verifikasi bisnis.
- Pembayaran simulasi di aplikasi sebaiknya dimatikan di versi produksi, karena pesanan simulasi bisa ditandai berhasil oleh pembeli sendiri.
