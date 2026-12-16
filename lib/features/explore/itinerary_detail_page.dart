import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../create/create_itinerary_page.dart';
import '../friends/share_sheet.dart';
import '../places/place_page.dart';
import '../purchase/purchase_pages.dart';
import '../trips/schedule_logic.dart';
import '../trips/adopt_page.dart';
import 'creator_profile_page.dart';
import 'reviews_page.dart';

/// Buka halaman detail itinerary. Tamu boleh melihat daftar itinerary, tapi detailnya
/// (jadwal per jam, peta, adopt) baru terbuka setelah masuk.
void openItinerary(BuildContext context, Itinerary it) {
  if (!requireLogin(
    context,
    reason: 'Jadwal lengkap, peta rute, dan adopt itinerary bisa dibuka setelah kamu masuk. Daftar itinerary tetap bisa dilihat tanpa akun.',
  )) {
    return;
  }
  pushItinerary(Navigator.of(context), AppScope.read(context), it);
}

/// Adopt dari halaman mana pun. Itinerary berbayar yang belum dibeli membuka halaman beli dulu;
/// yang sudah dibeli tapi jadwal lengkapnya belum termuat, dimuat dulu.
Future<void> startAdopt(BuildContext context, Itinerary it) async {
  if (!requireLogin(context, reason: 'Masuk dulu untuk menyalin itinerary ini ke trip kamu.')) return;
  final app = AppScope.read(context);
  if (!app.canOpen(it)) {
    push(context, ItineraryCheckoutPage(it: it));
    return;
  }
  if (it.locked) {
    await app.refreshItinerary(it);
    if (!context.mounted) return;
    if (it.locked) {
      showNgSnack(context, 'Jadwal lengkap belum termuat. Periksa koneksi lalu coba lagi.', kind: SnackKind.error);
      return;
    }
  }
  push(context, AdoptPage(it: it), fullscreen: true);
}

/// Label harga itinerary berbayar: "Rp25.000" dengan ikon label harga.
class PriceTag extends StatelessWidget {
  const PriceTag(this.price, {super.key});
  final int price;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Berbayar ${rp(price)}',
    child: ExcludeSemantics(child: Pill(rp(price), kind: PillKind.warning, icon: 'sell')),
  );
}

/// Hari yang terkunci di itinerary berbayar yang belum dibeli.
class LockedDayCard extends StatelessWidget {
  const LockedDayCard({super.key, required this.it, required this.day});
  final Itinerary it;
  final int day;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final n = it.lockedOn(day);
    final bought = app.canOpen(it);
    return NgCard(
      padding: const EdgeInsets.all(16),
      border: AppColors.ink,
      borderWidth: 1.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIcon('lock'),
              const SizedBox(width: 10),
              Expanded(child: Text('$n aktivitas di Hari ${day + 1} terkunci', style: AppText.title)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            bought
                ? 'Kamu sudah membeli itinerary ini. Jadwal lengkapnya belum termuat.'
                : 'Bayar sekali ${rp(it.price)} untuk membuka ${it.places} tempat dalam ${it.days} hari, peta rute, dan catatan creator. Setelah itu bisa langsung diadopsi.',
            style: AppText.body.muted,
          ),
          const SizedBox(height: 14),
          if (bought)
            NgButton('Muat ulang', kind: BtnKind.secondary, icon: 'sync', onPressed: () => app.refreshItinerary(it))
          else
            NgButton('Beli ${rp(it.price)}', icon: 'lock', onPressed: () => startAdopt(context, it)),
        ],
      ),
    );
  }
}

/// Rute itinerary diberi nama 'itinerary'.
void pushItinerary(NavigatorState nav, AppState app, Itinerary it) => nav.push(
  MaterialPageRoute(
    settings: const RouteSettings(name: 'itinerary'),
    builder: (_) => ItineraryDetailPage(it: it),
  ),
);

/// 2.2 Detail Itinerary.
class ItineraryDetailPage extends StatefulWidget {
  const ItineraryDetailPage({super.key, required this.it});
  final Itinerary it;

  @override
  State<ItineraryDetailPage> createState() => _ItineraryDetailPageState();
}

class _ItineraryDetailPageState extends State<ItineraryDetailPage> {
  int day = 0;
  bool more = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    // Hitung dilihat (untuk Creator dashboard) dan mulai muat komentar serta ulasan.
    app.openItinerary(widget.it);
    // Segarkan isi itinerary dari sumber data; kalau sudah dihapus, kembali ke halaman sebelumnya.
    app.refreshItinerary(widget.it).then((ada) {
      if (!ada && mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Itinerary ini sudah tidak tersedia.')));
      }
    });
  }

  /// Ubah itinerary sendiri: editor bekerja pada salinan; aslinya baru berubah setelah tersimpan di server.
  void _edit(Itinerary it) {
    final copy = it.copyForEdit();
    AppScope.read(context).editing = copy;
    push(context, CreateItineraryPage(draft: copy, editOf: it), fullscreen: true);
  }

  /// Buka itinerary asal dari baris kredit. Sudah dihapus = pesan; kreditnya tetap tampil.
  Future<void> _openSource(ItineraryCredit b) async {
    final Itinerary? src;
    try {
      src = await AppScope.read(context).itineraryById(b.itineraryId);
    } catch (_) {
      if (mounted) showNgSnack(context, 'Itinerary asal belum bisa dibuka. Periksa koneksi lalu coba lagi.', kind: SnackKind.error);
      return;
    }
    if (!mounted) return;
    if (src == null) return showNgSnack(context, 'Itinerary asal sudah dihapus pembuatnya.');
    openItinerary(context, src);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final it = widget.it;
    final dayStops = day < it.plan.length ? it.plan[day] : <Stop>[];
    final dayLocked = it.lockedOn(day) > 0;
    final open = app.canOpen(it);
    final warns = dayWarnings(dayStops);
    final comments = app.commentsOf(it).length;

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const HeroScrim(),
      extendBodyBehindAppBar: true,
      body: SingleChildScrollView(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Ketuk dua kali di foto untuk menyukai. Foto hanya memuat tombol kembali; aksi lain di bawahnya.
            DoubleTapLike(
              onLike: () {
                if (!requireLogin(context)) return false;
                if (!app.liked.contains(it.id)) app.toggleLike(it);
                return true;
              },
              child: HeroPhoto(it.cover, right: [if (app.canEditItinerary(it)) IconBtn('edit', label: 'Ubah itinerary', bg: AppColors.surface, size: 40, onTap: () => _edit(it))], semantic: 'Foto sampul ${it.title}. Ketuk dua kali untuk menyukai.'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 4, 0),
              child: Row(
                children: [
                  LikeButton(it, onGuest: () => requireLogin(context)),
                  ActionIcon(
                    icon: const AppIcon('chat_bubble', size: 24),
                    count: compactCount(comments),
                    label: '$comments komentar, buka komentar',
                    onTap: () => push(context, ReviewsPage(it: it, comments: true)),
                  ),
                  ActionIcon(icon: const AppIcon('share', size: 24), label: 'Bagikan ke teman atau aplikasi lain', onTap: () => showShareSheet(context, it)),
                  const Spacer(),
                  WishButton(it, boxed: false, onGuest: () => requireLogin(context)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (it.isPaid) ...[Align(alignment: Alignment.centerLeft, child: PriceTag(it.price)), const SizedBox(height: 8)],
                  Text(it.title, style: AppText.h1),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Meta('location_on', it.region),
                      if (it.updatedAt != null) Meta('edit', 'Diperbarui ${dateLong(it.updatedAt!)}'),
                      if (it.rating != null)
                        Tap(
                          onTap: () => push(context, ReviewsPage(it: it)),
                          radius: 6,
                          label: 'Rating ${decimal(it.rating!)}, ${it.reviews ?? 0} ulasan, buka ulasan',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const AppIcon('star', size: 16, filled: true),
                                const SizedBox(width: 3),
                                Text(decimal(it.rating!), style: AppText.smallStrong),
                                const SizedBox(width: 3),
                                Text('${it.reviews ?? 0} ulasan', style: AppText.small.c(AppColors.primaryStrong)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (it.basedOn case final b?)
                    Tap(
                      onTap: () => _openSource(b),
                      radius: 4,
                      label: 'Diadaptasi dari ${b.title} oleh ${handleOrName(b.creatorId, b.handle, b.name)}, buka itinerary asal',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            const AppIcon('call_split', size: 16),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  style: AppText.small.muted,
                                  children: [
                                    const TextSpan(text: 'Diadaptasi dari '),
                                    TextSpan(text: b.title, style: AppText.smallStrong),
                                    const TextSpan(text: ' oleh '),
                                    TextSpan(text: handleOrName(b.creatorId, b.handle, b.name), style: AppText.smallStrong),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (it.tags.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(it.tags.map((t) => '#${t.toLowerCase().replaceAll(' ', '')}').join('  '), style: AppText.smallStrong.c(AppColors.primaryStrong)),
                  ],
                  const SizedBox(height: 12),
                  // Ringkasan dalam satu baris, menggantikan tiga kotak angka.
                  MetaRow([
                    ('schedule', '${it.days} hari'),
                    ('pin_drop', '${it.places} tempat'),
                    if (it.estimate != null) ('payments', '${rp(it.estimate!)} per orang'),
                    ('luggage', '${compactCount(it.adopted)} adopsi'),
                  ], color: AppColors.ink),
                  const SizedBox(height: 12),
                  CreatorRow(
                    it.creator,
                    onTap: () => push(context, CreatorProfilePage(c: it.creator)),
                    onGuest: () => requireLogin(context),
                  ),
                  Text(
                    it.desc.isEmpty ? 'Creator belum menulis deskripsi.' : it.desc,
                    style: it.desc.isEmpty ? AppText.body.muted : AppText.body,
                    maxLines: more ? null : 3,
                    overflow: more ? null : TextOverflow.ellipsis,
                  ),
                  if (it.desc.length > 120) TextLink(more ? 'Tutup' : 'Selengkapnya', onTap: () => setState(() => more = !more)),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const SectionHead('Jadwal dan rute'),
            const SizedBox(height: 12),
            // Satu pemilih hari untuk peta dan jadwal sekaligus.
            DayStrip(
              days: [
                for (var d = 0; d < it.days; d++)
                  DayItem('Hari ${d + 1}', sub: it.lockedOn(d) > 0 ? 'Terkunci' : '${d < it.plan.length ? it.plan[d].length : 0} tempat'),
              ],
              active: day,
              onTap: (d) => setState(() => day = d),
            ),
            if (!dayLocked)
              Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 0),
                child: StopsMapCard(key: ValueKey('rute-$day'), stops: dayStops, title: 'Rute Hari ${day + 1}'),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(it.dayTitle(day), style: AppText.title),
                  const SizedBox(height: 4),
                  if (dayLocked)
                    MetaRow([('pin_drop', '${it.lockedOn(day)} tempat')])
                  else
                    MetaRow([('pin_drop', '${dayStops.length} tempat'), ('payments', rp(it.dayCost(day)))]),
                  const SizedBox(height: 18),
                  if (dayLocked)
                    LockedDayCard(it: it, day: day)
                  else if (dayStops.isEmpty)
                    Text('Creator belum menulis jadwal untuk hari ini.', style: AppText.body.muted)
                  else
                    for (var i = 0; i < dayStops.length; i++)
                      StopRow(
                        dayStops[i],
                        n: i + 1,
                        last: i == dayStops.length - 1,
                        // Stop yang ada di katalog bisa diketuk langsung untuk info dan tiket.
                        onTap: placeTap(context, dayStops[i]),
                        ticket: sellsTickets(dayStops[i]),
                        extra: warns[i] == null ? null : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final w in warns[i]!) WarningNote(w)]),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomBar(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.isPaid && !open ? rp(it.price) : '${it.places} tempat', style: AppText.h2),
                const SizedBox(height: 2),
                Text(
                  !it.isPaid
                      ? '${it.days} hari, gratis diadopsi'
                      : !open
                      ? 'Sekali bayar, akses selamanya'
                      : it.creator.id == app.me.id
                      ? '${it.days} hari, dijual ${rp(it.price)}'
                      : '${it.days} hari, sudah kamu beli',
                  style: AppText.small.muted,
                ),
              ],
            ),
          ),
          if (it.isPaid && !open)
            NgButton('Beli', icon: 'lock', onPressed: () => startAdopt(context, it))
          else
            NgButton('Adopt itinerary', icon: 'luggage', onPressed: () => startAdopt(context, it)),
        ],
      ),
    );
  }
}
