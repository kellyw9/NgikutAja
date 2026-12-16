import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../explore/itinerary_detail_page.dart';
import '../service/data_service.dart' show itineraryFits;
import '../trips/schedule_logic.dart';
import 'create_itinerary_page.dart';

/// Syarat terbit / simpan perubahan: (label, terpenuhi). Dipakai halaman Publish dan
/// "Simpan dan keluar" di langkah 1 mode ubah, supaya syaratnya tidak ditulis dua kali.
/// [editOf] null = terbit pertama; syarat "ada kegiatan yang diubah" hanya untuk draft dari trip hasil adopt.
/// Syarat ukuran ([kSizeCheckLabel]) menghitung map yang sama dengan yang dikirim publish / updateItinerary
/// (itineraryDoc, termasuk foto base64 sesuai PhotoBudget).
List<(String, bool)> publishChecks(Itinerary d, {required AppState app, Itinerary? editOf}) {
  final adapted = editOf == null ? d.basedOn : null;
  return [
    ('Judul terisi', d.title.trim().isNotEmpty),
    ('Semua hari memiliki stop', d.plan.every((x) => x.isNotEmpty)),
    ('Jam tidak bentrok', d.plan.every((x) => conflictsIn(x).isEmpty)),
    if (d.isPaid) ...[
      ('Berbayar: minimal 2 hari', d.plan.length >= 2),
      ('Harga $kPriceRange', d.price >= kMinPrice && d.price <= kMaxPrice),
    ],
    if (adapted != null) ('Ada kegiatan yang diubah dari itinerary asal', d.baseline != null && stopsChanged(d.baseline!, d.plan)),
    (kSizeCheckLabel, itineraryFits(d, creatorId: app.uid ?? '', creator: editOf != null ? app.me : d.creator)),
  ];
}

/// Label syarat ukuran di [publishChecks]; gagal = tampilkan [DocumentTooLargeException.message].
const kSizeCheckLabel = 'Ukuran itinerary muat (maks ±1 MB)';

/// Batas harga itinerary berbayar (sama dengan priceOk di firestore.rules).
const kMinPrice = 5000, kMaxPrice = 1000000;
const kPriceRange = 'Rp5.000 sampai Rp1.000.000';

/// Langkah 5: Publish Itinerary.
class PublishPage extends StatefulWidget {
  const PublishPage({super.key, required this.d, this.editOf});
  final Itinerary d;

  /// Mode ubah (lihat CreateItineraryPage.editOf): tombol akhir "Simpan perubahan", bukan Publish.
  final Itinerary? editOf;

  @override
  State<PublishPage> createState() => _PublishPageState();
}

class _PublishPageState extends State<PublishPage> {
  late final d = widget.d;
  bool saving = false;

  /// Harga terakhir yang diketik, supaya tidak hilang kalau sempat pindah ke Gratis.
  late final price = TextEditingController(text: thousands(d.isPaid ? d.price : 25000));

  @override
  void dispose() {
    price.dispose();
    super.dispose();
  }

  void _setPaid(bool paid) => setState(() => d.price = paid ? parseRupiah(price.text) : 0);

  /// Tipe publikasi: kartu pilihan Gratis atau Berbayar.
  Widget _typeCard({required bool paid, required String title, required String text, bool enabled = true}) {
    final on = d.isPaid == paid;
    return Expanded(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        enabled: enabled,
        child: Opacity(
          opacity: enabled ? 1 : .5,
          child: NgCard(
            padding: const EdgeInsets.all(14),
            border: on ? AppColors.ink : AppColors.line,
            borderWidth: on ? 2 : 1,
            onTap: enabled && !on ? () => _setPaid(paid) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: AppText.bodyStrong)),
                    RadioMark(on),
                  ],
                ),
                const SizedBox(height: 6),
                Text(text, style: AppText.small.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Mode ubah: simpan ke server dulu, lalu kembali ke detail itinerary. Gagal atau offline: tetap di sini,
  /// perubahan masih ada di salinan dan bisa dicoba lagi.
  Future<void> _saveEdit(Itinerary original) async {
    if (!mounted) return;
    setState(() => saving = true);
    try {
      await AppScope.read(context).saveItineraryEdit(original, d);
    } catch (e) {
      debugPrint('Gagal menyimpan perubahan itinerary: $e');
      if (!mounted) return;
      setState(() => saving = false);
      showNgSnack(
        context,
        e is OfflineException
            ? 'Tidak ada koneksi. Perubahan belum disimpan dan masih ada di layar.'
            : e is DocumentTooLargeException
                ? 'Perubahan belum tersimpan. ${DocumentTooLargeException.message}'
                : 'Gagal menyimpan. Perubahanmu masih ada di layar.',
        kind: SnackKind.error,
        // Terlalu besar: mencoba lagi tanpa mengurangi isi tetap gagal.
        action: e is DocumentTooLargeException ? null : 'Coba lagi',
        onAction: e is DocumentTooLargeException ? null : () => _saveEdit(original),
      );
      return;
    }
    if (!mounted) return;
    showNgSnack(context, 'Perubahan itinerary tersimpan.', kind: SnackKind.success);
    Navigator.of(context).popUntil((r) => r.settings.name == 'itinerary' || r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final adapted = widget.editOf == null ? d.basedOn : null;
    final changed = d.baseline != null && stopsChanged(d.baseline!, d.plan);
    final checks = publishChecks(d, app: app, editOf: widget.editOf);
    final ready = checks.every((c) => c.$2);
    final tooLarge = checks.any((c) => c.$1 == kSizeCheckLabel && !c.$2);
    final total = d.plan.fold<int>(0, (a, x) => a + x.fold(0, (b, s) => b + s.cost));

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: widget.editOf != null ? 'Simpan perubahan' : 'Publish itinerary'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24),
        children: [
          Gap(
            16,
            children: [
              NgCard(
                child: Row(
                  children: [
                    SizedBox(
                      width: 80,
                      height: 80,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Photo(d.cover, radius: AppRadius.card, placeholderIcon: d.hasVideo ? 'videocam' : 'add_a_photo'),
                          if (d.hasVideo) const Positioned(right: 6, bottom: 6, child: VideoBadge(size: 22)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 4),
                          Meta('person', '${app.me.name} (${app.me.handle})'),
                          const SizedBox(height: 6),
                          MetaRow([('schedule', '${d.plan.length} hari'), ('pin_drop', '${d.stopCount} stop'), ('payments', rp(total))]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Text('Tipe publikasi', style: AppText.h2),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _typeCard(paid: false, title: 'Gratis', text: 'Siapa saja bisa melihat semua hari dan mengadopsinya.'),
                    const SizedBox(width: 12),
                    _typeCard(
                      paid: true,
                      title: 'Berbayar',
                      text: d.basedOn != null ? 'Hanya untuk itinerary buatanmu sendiri, bukan hasil adaptasi.' : 'Hari 1 terlihat gratis. Hari lain terbuka setelah dibeli.',
                      enabled: d.basedOn == null || d.isPaid,
                    ),
                  ],
                ),
              ),
              if (d.isPaid)
                NgField(
                  label: 'Harga sekali bayar',
                  controller: price,
                  prefixText: 'Rp',
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsFormatter()],
                  onChanged: (v) => setState(() => d.price = parseRupiah(v)),
                  helper: '$kPriceRange. Pembeli membayar lewat Midtrans, lalu semua hari terbuka selamanya.',
                  error: d.price < kMinPrice || d.price > kMaxPrice ? 'Harga harus $kPriceRange.' : null,
                ),
              NgBanner(
                kind: BannerKind.info,
                icon: 'info',
                text: widget.editOf != null
                    ? 'Perubahan langsung terlihat oleh semua orang. Trip yang sudah diadopsi orang lain tidak ikut berubah.'
                    : d.isPaid
                    ? 'Semua orang bisa melihat Hari 1. Hari lain dan tombol adopt terbuka setelah dibeli.'
                    : 'Itinerary yang dipublish bisa dilihat dan diadopsi siapa saja secara gratis.',
              ),
              if (adapted != null)
                const NgBanner(
                  kind: BannerKind.warning,
                  icon: 'info',
                  text: 'Catatan dan deskripsi dari trip-mu ikut terbit. Periksa dulu kalau ada catatan pribadi atau tambahan dari anggota lain. Foto boleh diganti.',
                ),
              Text('Kesiapan itinerary', style: AppText.h2),
              BoxList(
                inset: 14,
                children: [
                  for (final (label, ok) in checks)
                    SizedBox(
                      height: 52,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            IconTile(
                              ok ? 'check' : 'close',
                              size: 28,
                              iconSize: 18,
                              fill: ok ? AppColors.positivePale : AppColors.negativePale,
                              color: ok ? AppColors.positiveInk : AppColors.negativeInk,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text(label, style: AppText.body)),
                            Text(ok ? 'Selesai' : 'Belum', style: AppText.smallStrong.c(ok ? AppColors.positive : AppColors.negative)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              if (tooLarge) Text(DocumentTooLargeException.message, style: AppText.small.c(AppColors.negative)),
              if (adapted != null && !changed)
                Text(
                  d.baseline == null
                      ? 'Data itinerary asal di draft ini tidak lengkap, jadi perubahanmu tidak bisa dicek.'
                      : 'Tambah, hapus, atau ganti minimal 1 kegiatan dibanding itinerary "${adapted.title}". Mengubah jam, biaya, catatan, atau urutan saja belum dihitung.',
                  style: AppText.small.muted,
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
          child: Gap(
            12,
            children: [
              if (widget.editOf case final original?)
                NgButton(
                  saving ? 'Menyimpan...' : 'Simpan perubahan',
                  expand: true,
                  loading: saving,
                  onPressed: ready && !saving && contentKey(d) != contentKey(original) ? () => _saveEdit(original) : null,
                )
              else ...[
              NgButton(
                'Publish sekarang',
                trailingIcon: 'arrow_forward',
                expand: true,
                onPressed: ready
                    ? () {
                        app.publish(d);
                        Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => PublishedPage(d: d)), (r) => r.isFirst);
                      }
                    : null,
              ),
              NgButton('Simpan sebagai draft', kind: BtnKind.secondary, expand: true, onPressed: () => saveDraftAndClose(context, d)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Langkah 6: Berhasil Publish.
class PublishedPage extends StatelessWidget {
  const PublishedPage({super.key, required this.d});
  final Itinerary d;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(back: null, actions: [_CloseBtn()]),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight - 24),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Spacer(),
                    Center(
                      child: PopIn(
                        child: Container(
                          width: 72,
                          height: 72,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: AppColors.positivePale, borderRadius: BorderRadius.circular(AppRadius.card)),
                          child: const DrawnCheck(size: 40, color: AppColors.positiveInk, delay: Duration(milliseconds: 260)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Entrance(
                      delay: const Duration(milliseconds: 120),
                      child: Semantics(
                        liveRegion: true,
                        child: Text('Itinerary berhasil dipublish!', style: AppText.h1, textAlign: TextAlign.center),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Entrance(
                      delay: const Duration(milliseconds: 190),
                      child: Text('Itinerary kamu sekarang bisa ditemukan di Explore.', style: AppText.body.muted, textAlign: TextAlign.center),
                    ),
                    const SizedBox(height: 24),
                    Entrance(
                      delay: const Duration(milliseconds: 260),
                      child: NgCard(
                        onTap: () => openItinerary(context, d),
                        child: Row(
                          children: [
                            SizedBox(
                      width: 88,
                      height: 88,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Photo(d.cover, radius: AppRadius.card, placeholderIcon: d.hasVideo ? 'videocam' : 'add_a_photo'),
                          if (d.hasVideo) const Positioned(right: 6, bottom: 6, child: VideoBadge(size: 22)),
                        ],
                      ),
                    ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Pill('Live di Explore', kind: PillKind.positive, icon: 'check_circle'),
                                  const SizedBox(height: 8),
                                  Text(d.title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 2),
                                  Text('${app.me.name} (${app.me.handle})', style: AppText.small.muted),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(height: 24),
                    NgButton(
                      'Lihat itinerary',
                      expand: true,
                      onPressed: () {
                        final nav = Navigator.of(context);
                        nav.pop();
                        pushItinerary(nav, app, d);
                      },
                    ),
                    const SizedBox(height: 12),
                    NgButton(
                      'Buat itinerary lain',
                      kind: BtnKind.secondary,
                      expand: true,
                      onPressed: () =>
                          Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CreateItineraryPage(), fullscreenDialog: true)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseBtn extends StatelessWidget {
  const _CloseBtn();
  @override
  Widget build(BuildContext context) => IconBtn('close', label: 'Tutup', onTap: () => Navigator.pop(context));
}
