# Backend pembayaran NgikutAja (Midtrans Snap)

Backend kecil untuk membayar tiket tempat wisata lewat Midtrans. Dipasang di Vercel (gratis, tanpa kartu kredit). Server Key Midtrans hanya disimpan di sini. Jangan ditaruh di aplikasi atau di repo.

## Cara kerjanya

1. Pengguna menekan "Bayar" di aplikasi. Aplikasi menyimpan pesanan `pending` di Firestore (`purchases/{id}`, field `gateway: 'midtrans'`), lalu memanggil `POST /api/snap`.
2. `/api/snap` memeriksa token login Firebase pembeli, membaca pesanan, menghitung ulang total dari rincian tiket, lalu membuat transaksi Snap di Midtrans. Order ID Midtrans sama dengan id dokumen pesanan. Alamat halaman bayar disimpan di pesanan (`payUrl`).
3. Aplikasi membuka halaman pembayaran Midtrans di dalam aplikasi.
4. Midtrans mengirim notifikasi ke `POST /api/notify`. Backend mengecek status transaksi ke API status Midtrans memakai Server Key, lalu mengubah status pesanan menjadi `berhasil` atau `gagal`. Notifikasi palsu tidak bisa menandai pesanan lunas, karena statusnya selalu dicek ulang ke Midtrans.
5. Halaman status di aplikasi mengikuti dokumen pesanan di Firestore, jadi berubah sendiri.

Aplikasi tidak bisa menandai pesanan Midtrans lunas sendiri: `firestore.rules` menolaknya. Hanya backend (Firebase Admin SDK) yang bisa.

## Yang perlu disiapkan

| Variabel | Isi | Wajib |
|---|---|---|
| `MIDTRANS_SERVER_KEY` | Server Key dari dashboard Midtrans, mode Sandbox (diawali `SB-Mid-server-`) | Ya |
| `FIREBASE_SERVICE_ACCOUNT` | Isi file JSON dari Firebase Console > Project settings > Service accounts > Generate new private key | Ya |
| `MIDTRANS_SIGNATURE_KEY` | Signature Secret Key dari dashboard Midtrans. Hanya untuk mencatat di log kalau tanda tangan notifikasi tidak cocok | Tidak |
| `MIDTRANS_IS_PRODUCTION` | `false` untuk sandbox. Isi `true` hanya saat memakai kunci produksi | Tidak (bawaan sandbox) |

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

## Tes

```
npm test
```

Tes tidak memakai jaringan maupun Firebase sungguhan.

## Catatan untuk produksi

- Harga tiket saat ini ikut dikirim aplikasi (dicek hanya totalnya cocok dengan rincian). Untuk uang sungguhan, daftar harga sebaiknya disimpan di server (misalnya koleksi Firestore yang hanya bisa ditulis admin) dan dipakai `/api/snap`.
- Ganti ke kunci produksi dan `MIDTRANS_IS_PRODUCTION=true` hanya setelah akun Midtrans lolos verifikasi bisnis.
- Pembayaran simulasi di aplikasi sebaiknya dimatikan di versi produksi, karena pesanan simulasi bisa ditandai berhasil oleh pembeli sendiri.
