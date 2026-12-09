
import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

/// Syarat & Ketentuan. Isinya hanya menjelaskan fitur yang benar-benar ada di aplikasi
/// saat ini; perbarui bagian "Izin akses perangkat" setiap kali fitur baru ditambahkan.
class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  static const _intro =
      'Dengan membuat akun dan memakai NgikutAja, Anda menyatakan telah membaca dan menyetujui syarat dan ketentuan berikut.';

  static const _sections = <_Section>[
    _Section('1. Tentang aplikasi', [
      _P('NgikutAja adalah aplikasi itinerary liburan sosial yang dibuat untuk Tugas Besar Pemrograman Mobile.'),
      _P(
        'Sebagian besar nama, itinerary, ulasan, dan transaksi di aplikasi ini adalah data contoh. '
        'Pembayaran dan lokasi check-in masih berupa simulasi.',
      ),
    ]),
    _Section('2. Akun', [
      _P('Untuk mendaftar, Anda mengisi nama, alamat email yang aktif, dan password. Proses masuk dan pendaftaran dikelola oleh Firebase Authentication.'),
      _P('Anda bertanggung jawab menjaga kerahasiaan password dan seluruh aktivitas yang terjadi melalui akun Anda.'),
      _P('Anda dapat menghapus akun kapan saja melalui Pengaturan, menu Hapus akun.'),
    ]),
    _Section('3. Koneksi internet', [
      _P('Aplikasi membutuhkan koneksi internet untuk mendaftar dan masuk. Izin internet dan izin membaca status jaringan merupakan izin dasar Android yang tidak menampilkan permintaan persetujuan.'),
      _P('Aplikasi memantau ketersediaan koneksi internet. Saat koneksi terputus, aplikasi menampilkan pesan "Anda sedang offline", dan menampilkan "Anda kembali online" ketika koneksi tersedia lagi.'),
    ]),
    _Section('4. Izin akses perangkat', [
      _P(
        'NgikutAja membutuhkan beberapa akses perangkat untuk mendukung penggunaan fitur aplikasi. '
        'Persetujuan Anda atas Syarat & Ketentuan ini bukan pengganti izin Android. '
        'Izin yang memerlukan persetujuan pengguna akan diminta melalui kotak dialog sistem ketika fitur terkait digunakan. '
        'Anda berhak menolak izin tersebut dan dapat mengubah atau mencabutnya kapan saja melalui Pengaturan Android, menu Aplikasi, NgikutAja, Izin.',
      ),
      _Perm(
        'Kamera',
        'digunakan untuk mengambil foto secara langsung melalui fitur yang menyediakan pengambilan foto.',
      ),
      _Perm(
        'Galeri / Foto',
        'digunakan untuk memilih foto yang tersimpan di perangkat ketika Anda ingin mengunggah atau menggunakan foto. Aplikasi hanya mengakses foto yang Anda pilih.',
      ),
      _Perm(
        'Kontak',
        'digunakan untuk mengakses kontak perangkat ketika Anda membuka fitur yang membutuhkan informasi kontak. Izin diminta saat fitur tersebut digunakan.',
      ),
      _Perm(
        'Lokasi',
        'digunakan untuk mengakses lokasi perangkat ketika Anda menggunakan fitur yang membutuhkan informasi lokasi. Izin lokasi dapat mencakup lokasi perkiraan maupun lokasi yang lebih akurat sesuai kebutuhan fitur.',
      ),
      _Perm(
        'Notifikasi',
        'digunakan untuk menampilkan pemberitahuan dan pengingat aplikasi. Pada Android 13 ke atas, izin notifikasi diminta melalui dialog sistem.',
      ),
      _Perm(
        'Internet',
        'digunakan agar aplikasi dapat terhubung dengan layanan online, termasuk Firebase dan layanan aplikasi lainnya. Izin ini tidak memerlukan popup persetujuan.',
      ),
      _Perm(
        'Status jaringan',
        'digunakan untuk mendeteksi apakah perangkat memiliki koneksi internet atau sedang offline sehingga aplikasi dapat menampilkan informasi status koneksi.',
      ),
      _Perm(
        'Berjalan setelah perangkat dinyalakan ulang',
        'dapat digunakan untuk menjalankan proses aplikasi tertentu setelah perangkat dinyalakan kembali apabila fitur tersebut memang diperlukan. Aplikasi tidak otomatis melacak lokasi atau menjalankan aktivitas yang tidak berkaitan dengan kebutuhan aplikasi.',
      ),
    ]),
    _Section('5. Foto yang Anda pilih', [
      _P('Foto yang Anda ambil atau pilih disimpan di memori aplikasi selama aplikasi berjalan.'),
    ]),
    _Section('6. Penggunaan yang wajar', [
      _P('Gunakan aplikasi dengan wajar. Jangan mengunggah foto atau tulisan yang melanggar hukum, menyinggung pihak lain, atau melanggar hak orang lain.'),
    ]),
    _Section('7. Perubahan ketentuan', [
      _P('Syarat dan ketentuan ini dapat diperbarui seiring bertambahnya fitur aplikasi, terutama bagian izin akses perangkat.'),
    ]),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.ground,
    appBar: const NgAppBar(title: 'Syarat & Ketentuan'),
    body: ListView(
      padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 32)),
      children: [
        Gap(
          20,
          children: [
            Text(_intro, style: AppText.body),
            for (final s in _sections)
              Gap(
                8,
                children: [
                  Text(s.title, style: AppText.h2),
                  for (final item in s.items) item.build(),
                ],
              ),
          ],
        ),
      ],
    ),
  );
}

class _Section {
  const _Section(this.title, this.items);
  final String title;
  final List<_Item> items;
}

abstract class _Item {
  const _Item();
  Widget build();
}

/// Paragraf biasa.
class _P extends _Item {
  const _P(this.text);
  final String text;

  @override
  Widget build() => Text(text, style: AppText.body);
}

/// Satu izin: nama tebal diikuti penjelasannya.
class _Perm extends _Item {
  const _Perm(this.name, this.text);
  final String name;
  final String text;

  @override
  Widget build() => Padding(
    padding: const EdgeInsets.only(left: 12),
    child: Text.rich(
      TextSpan(
        style: AppText.body,
        children: [
          TextSpan(text: '$name: ', style: AppText.bodyStrong),
          TextSpan(text: text),
        ],
      ),
    ),
  );
}
