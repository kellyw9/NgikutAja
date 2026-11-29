import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

const _starLabels = ['Pilih 1 sampai 5 bintang', 'Buruk', 'Kurang', 'Cukup', 'Bagus', 'Sangat bagus'];

/// Tulis atau ubah ulasan untuk [it]. Hanya untuk akun yang sudah menjalankan trip dari itinerary ini.
Future<void> showReviewSheet(BuildContext context, Itinerary it) async {
  final app = AppScope.read(context);
  final access = app.reviewAccess(it);
  if (!access.allowed) {
    showNgSnack(context, access.reason ?? 'Belum bisa menulis ulasan.');
    return;
  }
  final old = app.myReview(it);
  var stars = old?.stars ?? 0;
  final text = TextEditingController(text: old?.text ?? '');
  String? starErr, textErr;

  final saved = await showNgSheet<bool>(
    context,
    title: old == null ? 'Tulis ulasan' : 'Ubah ulasan',
    sub: it.title,
    scroll: true,
    dispose: [text],
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Gap(
        16,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Rating', style: AppText.bodyStrong),
              const SizedBox(height: 4),
              Row(
                children: [
                  for (var k = 1; k <= 5; k++)
                    IconBtn(
                      'star',
                      label: 'Beri $k bintang',
                      filled: k <= stars,
                      color: k <= stars ? AppColors.ink : AppColors.control,
                      iconSize: 32,
                      onTap: () => set(() {
                        stars = k;
                        starErr = null;
                      }),
                    ),
                ],
              ),
              Text(starErr ?? _starLabels[stars], style: AppText.small.c(starErr != null ? AppColors.negative : AppColors.muted)),
            ],
          ),
          NgField(
            label: 'Ceritakan pengalamanmu',
            controller: text,
            area: true,
            maxLength: 500,
            hint: 'Misal: urutannya pas, tapi hari kedua agak padat kalau bawa anak kecil.',
            error: textErr,
            onChanged: (_) {
              if (textErr != null) set(() => textErr = null);
            },
          ),
          NgBanner(
            kind: access.verified ? BannerKind.success : BannerKind.info,
            icon: access.verified ? 'verified' : 'info',
            text: access.verified
                ? 'Ulasanmu dapat label Terverifikasi karena kamu check-in di ${access.visited} dari ${access.places} tempat.'
                : 'Baru check-in di ${access.visited} dari ${access.places} tempat. Label Terverifikasi muncul setelah check-in di lebih dari separuh tempat.',
          ),
          NgButton(
            old == null ? 'Kirim ulasan' : 'Simpan ulasan',
            expand: true,
            onPressed: () {
              final t = text.text.trim();
              set(() {
                starErr = stars == 0 ? 'Pilih rating dulu' : null;
                textErr = t.length < 10 ? 'Tulis minimal 10 karakter' : null;
              });
              if (starErr != null || textErr != null) return;
              app.saveReview(it, stars, t);
              Navigator.pop(ctx, true);
            },
          ),
        ],
      ),
    ),
  );
  if (saved == true && context.mounted) {
    showNgSnack(context, old == null ? 'Ulasan terkirim. Terima kasih!' : 'Ulasan diperbarui.', kind: SnackKind.success);
  }
}

/// Hapus ulasan milik akun ini setelah dikonfirmasi.
Future<void> confirmDeleteReview(BuildContext context, Itinerary it) async {
  final r = await showNgDialog(
    context,
    icon: 'delete',
    title: 'Hapus ulasanmu?',
    body: 'Rating dan ulasan untuk "${it.title}" dihapus. Kamu bisa menulis ulasan baru kapan saja.',
    actions: const [
      DialogAction('Hapus ulasan', kind: BtnKind.danger, value: true),
      DialogAction('Batal'),
    ],
  );
  if (r == true && context.mounted) {
    AppScope.read(context).deleteReview(it);
    showNgSnack(context, 'Ulasan dihapus.');
  }
}
