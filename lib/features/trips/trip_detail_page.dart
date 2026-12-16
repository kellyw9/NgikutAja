import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../create/create_itinerary_page.dart';
import '../explore/itinerary_detail_page.dart';
import '../extras/journal_page.dart';
import '../places/place_page.dart';
import '../extras/memory_pages.dart';
import '../extras/packing_page.dart';
import '../extras/recap_page.dart';
import '../extras/split_budget_page.dart';
import '../extras/tips_page.dart';
import '../travel/offline_page.dart';
import '../travel/travel_mode_page.dart';
import 'customize_page.dart';
import 'members_page.dart';
import 'schedule_logic.dart';
import 'trip_delete.dart';
import 'trip_weather.dart';

/// 5.3 Detail Trip.
class TripDetailPage extends StatefulWidget {
  const TripDetailPage({super.key, required this.trip});
  final Trip trip;

  @override
  State<TripDetailPage> createState() => _TripDetailPageState();
}

class _TripDetailPageState extends State<TripDetailPage> {
  int? _day;

  bool _adapting = false;

  /// "Terbitkan sebagai itinerary": buat (atau buka lagi) draft dari trip ini lalu masuk alur Create.
  /// Itinerary asal milik sendiri yang masih ada langsung dibuka di mode ubah.
  /// Draft lama sementara trip sudah berubah: tanya lanjutkan atau buat ulang. Itinerary asal milik
  /// sendiri yang jadwalnya berbeda dari trip: tanya pakai jadwal trip atau ubah apa adanya.
  /// Dialog ditutup di luar tombol = batal, tidak membuka apa pun.
  Future<void> _adapt() async {
    if (_adapting) return;
    _adapting = true;
    try {
      await _adaptNow();
    } finally {
      _adapting = false;
    }
  }

  Future<void> _adaptNow() async {
    final app = AppScope.read(context);
    final t = widget.trip;
    final r = await app.draftFromTrip(t);
    if (!mounted) return;
    if (r.error case final e?) {
      showNgSnack(context, e, kind: SnackKind.error);
    } else if (r.own case final own?) {
      if (!app.canEditItinerary(own)) return openItinerary(context, own);
      var useTrip = false;
      if (r.differs) {
        final c = await showNgDialog(
          context,
          icon: 'sync',
          title: 'Perbarui itinerary aslimu?',
          body: 'Trip ini diadopsi dari itinerary milikmu sendiri, jadi yang diterbitkan adalah pembaruan itinerary itu, '
              'bukan itinerary baru. Jadwal trip ini (termasuk hasil Customize) berbeda dari itinerary aslinya. '
              'Pakai jadwal yang mana?',
          actions: const [
            DialogAction('Pakai jadwal trip (hasil Customize)', kind: BtnKind.primary, value: true),
            DialogAction('Ubah itinerary asal apa adanya', value: false),
          ],
        );
        if (c is! bool || !mounted) return;
        useTrip = c;
      }
      showNgSnack(context, 'Kamu memperbarui itinerary aslimu. Simpan perubahan untuk menerbitkannya.');
      final copy = own.copyForEdit();
      if (useTrip) app.takeTripSchedule(copy, t);
      app.editing = copy;
      push(context, CreateItineraryPage(draft: copy, editOf: own), fullscreen: true);
    } else if (r.draft case final d?) {
      if (r.stale) {
        final c = await showNgDialog(
          context,
          icon: 'sync',
          title: 'Trip sudah berubah',
          body: 'Ada draft dari trip ini, tapi trip sudah diubah sejak draft dibuat.',
          actions: const [
            DialogAction('Lanjutkan draft lama', kind: BtnKind.primary, value: false),
            DialogAction('Buat ulang dari trip terbaru', value: true),
          ],
        );
        if (c is! bool || !mounted) return;
        if (c) {
          final e = await app.redoDraftFromTrip(d, t);
          if (!mounted) return;
          if (e != null) return showNgSnack(context, e, kind: SnackKind.error);
          showNgSnack(context, 'Jadwal draft diambil ulang dari trip.');
        }
      }
      if (r.plain) showNgSnack(context, 'Itinerary asalmu sudah dihapus, jadi trip ini dibuat jadi draft biasa.');
      push(context, CreateItineraryPage(draft: d), fullscreen: true);
    }
  }

  void _menu() => showNgSheet<void>(
    context,
    title: widget.trip.title,
    builder: (ctx) => Column(
      children: [
        // Viewer (Hanya lihat) tidak bisa mengubah trip.
        if (AppScope.read(context).canEdit(widget.trip))
          ListRow(
            icon: 'edit',
            title: 'Edit informasi trip',
            padH: 0,
            onTap: () {
              Navigator.pop(ctx);
              push(context, EditTripInfoPage(trip: widget.trip), fullscreen: true);
            },
          ),
        // Hanya pemilik trip, dan hanya trip hasil adopt.
        if (AppScope.read(context).isOwner(widget.trip) && (widget.trip.origin ?? widget.trip.fromId ?? widget.trip.from) != null) ...[
          const NgDivider(inset: 36, color: AppColors.line),
          ListRow(
            icon: 'public',
            title: 'Terbitkan sebagai itinerary',
            padH: 0,
            onTap: () {
              Navigator.pop(ctx);
              _adapt();
            },
          ),
        ],
        if (AppScope.read(context).canEdit(widget.trip)) const NgDivider(inset: 36, color: AppColors.line),
        ListRow(
          icon: 'download_for_offline',
          title: 'Data offline',
          padH: 0,
          onTap: () {
            Navigator.pop(ctx);
            push(context, const OfflinePage());
          },
        ),
        const NgDivider(inset: 36, color: AppColors.line),
        ListRow(
          icon: 'share',
          title: 'Bagikan trip',
          padH: 0,
          trailing: null,
          onTap: () {
            Navigator.pop(ctx);
            shareText('Trip "${widget.trip.title}" ${widget.trip.dates ?? ''} di ${widget.trip.city}. Dibuat dengan NgikutAja.');
          },
        ),
        const NgDivider(inset: 36, color: AppColors.line),
        // Pemilik menghapus trip; editor dan viewer hanya bisa keluar.
        if (AppScope.read(context).isOwner(widget.trip))
          ListRow(
            icon: 'delete',
            title: 'Hapus trip',
            danger: true,
            trailing: null,
            padH: 0,
            onTap: () {
              Navigator.pop(ctx);
              deleteTripFlow(context, widget.trip);
            },
          )
        else
          ListRow(
            icon: 'logout',
            title: 'Keluar dari trip',
            danger: true,
            trailing: null,
            padH: 0,
            onTap: () {
              Navigator.pop(ctx);
              leaveTripFlow(context, widget.trip);
            },
          ),
      ],
    ),
  );

  void _stopSheet(Trip t, int day, int i) {
    final st = t.plan[day][i];
    showNgSheet<void>(
      context,
      scroll: true,
      builder: (ctx) => Gap(
        16,
        children: [
          if (st.photo != null) Photo(st.photo, height: 180, radius: AppRadius.card, semantic: st.name),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(st.name, style: AppText.h2),
              const SizedBox(height: 4),
              MetaRow([(st.cat.icon, st.cat.label), ('schedule', '${st.start}–${st.end}'), ('payments', st.cost > 0 ? rp(st.cost) : 'Gratis')]),
            ],
          ),
          if (st.desc != null) Text(st.desc!, style: AppText.body),
          if (st.note != null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.yellowPale, borderRadius: BorderRadius.circular(AppRadius.card)),
              child: Row(
                children: [
                  const AppIcon('lightbulb', size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(st.note!, style: AppText.body)),
                ],
              ),
            ),
          if (placeTap(context, st, trip: t, day: day) case final open?)
            NgButton(
              sellsTickets(st) ? 'Tiket masuk' : 'Info tempat',
              kind: BtnKind.secondary,
              icon: sellsTickets(st) ? 'local_activity' : 'info',
              expand: true,
              onPressed: () {
                Navigator.pop(ctx);
                open();
              },
            ),
          Row(
            children: [
              if (AppScope.read(context).canEdit(t)) ...[
                Expanded(
                  child: NgButton(
                    'Edit',
                    kind: BtnKind.secondary,
                    icon: 'edit',
                    expand: true,
                    onPressed: () {
                      Navigator.pop(ctx);
                      push(context, CustomizePage(trip: t, initialDay: day));
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: NgButton(
                  'Buka di peta',
                  icon: 'map',
                  expand: true,
                  onPressed: () {
                    openMaps('${st.name}, ${st.address ?? t.region}', lat: st.lat, lng: st.lng);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Itinerary asal yang tidak ada di feed: diambil per id. Kalau sudah dihapus, beri tahu.
  Future<void> _openOrigin(TripOrigin o) async {
    final Itinerary? it;
    try {
      it = await AppScope.read(context).itineraryById(o.itineraryId);
    } catch (_) {
      if (mounted) showNgSnack(context, 'Itinerary asal belum bisa dibuka. Periksa koneksi lalu coba lagi.', kind: SnackKind.error);
      return;
    }
    if (!mounted) return;
    if (it == null) {
      showNgSnack(context, 'Itinerary asal sudah tidak tersedia');
      return;
    }
    openItinerary(context, it);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = widget.trip;
    final status = app.statusOf(t);
    final day = (_day ?? (status == TripStatus.berjalan ? app.currentDay(t) : 0)).clamp(0, t.days - 1);
    final stops = t.plan[day];
    final warns = dayWarnings(stops);
    final it = t.from;
    final tips = app.seed.tips[t.city] ?? const [];
    final next = status == TripStatus.berjalan ? app.nextIndex(t, day) : null;
    final canEdit = app.canEdit(t);

    String toolSub(String key) => switch (key) {
      'split' => () {
        final book = SplitBook.of(t);
        return book.expenses.isEmpty ? 'Belum ada pengeluaran' : '${book.expenses.length} pengeluaran, ${rp(book.total)}';
      }(),
      'pack' =>
        // Centang milik akun ini saja (lihat Trip.packChecked).
        t.packCount == 0 ? 'Belum ada barang' : '${t.packedCount} dari ${t.packCount} barang siap',
      'tips' => tips.isEmpty ? 'Belum ada tips untuk ${t.city}' : '${tips.length} tips untuk ${t.city}',
      'journal' => t.journal.isEmpty ? 'Ditulis saat trip berjalan' : '${t.journal.length} catatan harian',
      'photo' => t.photos.isEmpty ? 'Belum ada foto' : '${t.photos.length} foto',
      _ => status == TripStatus.selesai ? 'Ringkasan trip sudah siap' : 'Tersedia setelah ${t.end != null ? dateRange(t.end!, t.end!) : 'trip selesai'}',
    };

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const HeroScrim(),
      extendBodyBehindAppBar: true,
      body: ListView(
        padding: withNavInset(context, EdgeInsets.zero),
        children: [
          HeroPhoto(
            t.cover,
            height: 220,
            semantic: 'Foto sampul ${t.title}',
            right: [IconBtn('more_vert', label: 'Menu trip', bg: AppColors.surface, size: 40, onTap: _menu)],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
            child: Gap(
              14,
              children: [
                Row(
                  children: [
                    Pill(status.label, kind: tripPill(status)),
                    const SizedBox(width: 8),
                    if (app.countdown(t) != null) Text(app.countdown(t)!, style: AppText.small.muted),
                    if (status == TripStatus.berjalan) Text('Hari ${app.currentDay(t) + 1} dari ${t.days}', style: AppText.small.muted),
                  ],
                ),
                Text(t.title, style: AppText.h1),
                MetaRow([('location_on', t.city), ('calendar_month', t.dates ?? 'Tanggal belum diatur'), ('schedule', '${t.days} hari')]),
                if (!canEdit) const NgBanner(kind: BannerKind.info, icon: 'info', text: AppState.viewOnlyText),
                if (it != null || t.origin != null)
                  Tap(
                    onTap: () => it != null ? openItinerary(context, it) : _openOrigin(t.origin!),
                    radius: 4,
                    child: Row(
                      children: [
                        Avatar(it?.creator.name ?? t.origin!.creatorName, size: 20, tint: it?.creator.tint ?? t.origin!.creatorTint, uid: it?.creator.id ?? t.origin!.creatorId),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              style: AppText.small,
                              children: [
                                TextSpan(text: 'Diadopsi dari itinerary ', style: AppText.small.muted),
                                TextSpan(
                                  text: it != null
                                      ? handleOrName(it.creator.id, it.creator.handle, it.creator.name)
                                      : handleOrName(t.origin!.creatorId, t.origin!.creatorHandle, t.origin!.creatorName),
                                  style: AppText.smallStrong,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                // Satu tombol utama sesuai keadaan trip; Customize dan Anggota sebagai tombol ikon di sampingnya.
                Row(
                  children: [
                    Expanded(
                      child: status == TripStatus.berjalan
                          ? NgButton('Buka Travel Mode', icon: 'near_me', expand: true, onPressed: () => push(context, TravelModePage(trip: t), fullscreen: true))
                          : !canEdit
                          // Viewer: tanpa Customize; Anggota jadi tombol utama (di sana ada Keluar dari trip).
                          ? NgButton('Anggota trip', kind: BtnKind.secondary, icon: 'group', expand: true, onPressed: () => push(context, MembersPage(trip: t)))
                          : NgButton(
                              'Customize',
                              icon: 'edit',
                              expand: true,
                              onPressed: status == TripStatus.selesai ? null : () => push(context, CustomizePage(trip: t, initialDay: day)),
                            ),
                    ),
                    if (status == TripStatus.berjalan && canEdit) ...[
                      const SizedBox(width: 8),
                      IconBtn('edit', label: 'Customize', bg: AppColors.sunk, size: 48, onTap: () => push(context, CustomizePage(trip: t, initialDay: day))),
                    ],
                    if (canEdit || status == TripStatus.berjalan) ...[
                      const SizedBox(width: 8),
                      IconBtn('group', label: 'Anggota', bg: AppColors.sunk, size: 48, onTap: () => push(context, MembersPage(trip: t))),
                    ],
                  ],
                ),
                if (status == TripStatus.diadopsi && t.start != null)
                  Row(
                    children: [
                      const AppIcon('near_me', size: 16, color: AppColors.muted),
                      const SizedBox(width: 6),
                      Expanded(child: Text('Travel Mode aktif mulai ${dateLong(t.start!)}.', style: AppText.small.muted)),
                    ],
                  ),
                // Cuaca hanya untuk trip yang belum lewat; tes otomatis tidak memanggil internet.
                if (app.liveApis && (status == TripStatus.diadopsi || status == TripStatus.berjalan)) TripWeather(trip: t),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Fitur perjalanan sebagai deretan ikon yang bisa digeser, menggantikan enam baris daftar.
          SizedBox(
            height: 104,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final (icon, title, key) in const [
                  ('call_split', 'Split budget', 'split'),
                  ('backpack', 'Packing list', 'pack'),
                  ('lightbulb', 'Local tips', 'tips'),
                  ('menu_book', 'Trip journal', 'journal'),
                  ('photo_library', 'Photo memory', 'photo'),
                  ('flag', 'Trip recap', 'recap'),
                ])
                  _ToolButton(
                    icon: icon,
                    title: title,
                    detail: toolSub(key),
                    dimmed: key == 'recap' && status != TripStatus.selesai,
                    onTap: () => switch (key) {
                      'split' => push(context, SplitBudgetPage(trip: t)),
                      'pack' => push(context, PackingPage(trip: t)),
                      'tips' => push(context, TipsPage(trip: t)),
                      'journal' => push(context, JournalPage(trip: t)),
                      'photo' => push(context, PhotoMemoryPage(trip: t)),
                      _ =>
                        status == TripStatus.selesai
                            ? push(context, RecapPage(trip: t))
                            : Future.sync(() => showNgSnack(context, 'Trip recap tersedia setelah trip selesai.')),
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const SectionHead('Jadwal harian'),
          const SizedBox(height: 8),
          DayStrip(
            days: [
              for (var d = 0; d < t.days; d++)
                DayItem('Hari ${d + 1}', date: t.dayDate(d) == null ? null : dateShort(t.dayDate(d)!), sub: '${t.plan[d].length} tempat'),
            ],
            active: day,
            today: status == TripStatus.berjalan ? app.currentDay(t) : null,
            onTap: (d) => setState(() => _day = d),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 24),
            child: stops.isEmpty
                ? Text('Belum ada aktivitas di Hari ${day + 1}.${canEdit ? ' Tambahkan lewat Customize.' : ''}', style: AppText.body.muted)
                : Column(
                    children: [
                      for (var i = 0; i < stops.length; i++)
                        StopRow(
                          stops[i],
                          n: i + 1,
                          last: i == stops.length - 1,
                          note: false,
                          state: t.isChecked(day, i) ? MarkerState.done : (i == next ? MarkerState.next : MarkerState.todo),
                          onTap: () => _stopSheet(t, day, i),
                          ticket: sellsTickets(stops[i]),
                          extra: warns[i] == null ? null : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final w in warns[i]!) WarningNote(w)]),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Pintasan fitur perjalanan: lingkaran ikon dengan nama di bawahnya. Keterangan (misalnya
/// "3 foto") dibacakan pembaca layar dan muncul saat ditekan lama.
class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.title, required this.detail, required this.onTap, this.dimmed = false});
  final String icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  final bool dimmed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: detail,
    excludeFromSemantics: true,
    child: Tap(
      onTap: onTap,
      radius: 8,
      label: '$title, $detail',
      child: SizedBox(
        width: 80,
        child: Column(
          children: [
            const SizedBox(height: 4),
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
              child: AppIcon(icon, color: dimmed ? AppColors.control : AppColors.ink),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              style: AppText.small.c(dimmed ? AppColors.muted : AppColors.ink),
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ),
  );
}
