import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../explore/review_sheet.dart';
import 'memory_pages.dart';

/// 7.6 Trip Recap.
class RecapPage extends StatefulWidget {
  const RecapPage({super.key, required this.trip});
  final Trip trip;

  @override
  State<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends State<RecapPage> {
  Trip get trip => widget.trip;

  @override
  void initState() {
    super.initState();
    // Muat ulasan itinerary asal supaya tombol tahu apakah ulasan sudah pernah ditulis.
    final source = trip.from;
    if (source != null) {
      AppScope.read(context).openItinerary(source, view: false);
    } else if ((trip.origin?.itineraryId ?? trip.fromId) case final id?) {
      _fetchOrigin(id);
    }
  }

  /// Itinerary asal yang tidak ada di feed, diambil per id dari [Trip.origin] atau [Trip.fromId] supaya tombol ulasan tetap ada.
  Itinerary? _fetched;

  void _fetchOrigin(String id) {
    final app = AppScope.read(context);
    app.itineraryById(id).then((it) {
      if (it == null || !mounted) return;
      app.openItinerary(it, view: false);
      setState(() => _fetched = it);
    }, onError: (Object _) {});
  }

  String _summary(Trip t) =>
      'Recap trip "${t.title}" (${t.dates ?? ''}): ${t.visited()} dari ${t.places()} tempat dikunjungi, '
      'total pengeluaran ${rp(t.spending())}, ${t.photos.length} foto memori. Dicatat dengan NgikutAja.';

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final names = [
      for (final d in t.plan)
        for (final s in d) s.name,
    ];
    final others = t.places() - names.length;
    final allStops = [for (final d in t.plan) ...d];
    final visitedStops = [
      for (var d = 0; d < t.plan.length; d++)
        for (var i = 0; i < t.plan[d].length; i++)
          if (t.isChecked(d, i)) t.plan[d][i],
    ];
    final photos = t.photos;
    final app = AppScope.of(context);
    final source = t.from ?? _fetched;
    final reviewed = source != null && app.myReview(source) != null;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: 'Trip recap',
        actions: [IconBtn('share', label: 'Bagikan recap', onTap: () => shareText(_summary(t)))],
      ),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title, style: AppText.h1),
                  const SizedBox(height: 4),
                  MetaRow([('calendar_month', t.dates ?? 'Tanggal belum diatur'), ('schedule', '${t.days} hari')]),
                ],
              ),
              FactStrip([
                ('Tempat dikunjungi', '${t.visited()} dari ${t.places()}'),
                ('Pengeluaran', rp(t.spending())),
                ('Foto memori', '${photos.length} foto'),
              ]),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Destinasi yang dikunjungi', style: AppText.h2),
                  const SizedBox(height: 8),
                  // Tempat yang di-check-in, urut per hari; kalau belum ada, seluruh rute trip.
                  StopsMapCard(stops: visitedStops.isEmpty ? allStops : visitedStops, title: 'Rute ${t.title}', height: 170),
                  const SizedBox(height: 8),
                  if (names.isNotEmpty)
                    Text(others > 0 ? '${names.take(4).join(', ')}, dan $others tempat lainnya.' : '${names.join(', ')}.', style: AppText.body.muted),
                ],
              ),
              if (photos.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Foto dan kenangan', style: AppText.h2),
                    const SizedBox(height: 8),
                    Tap(
                      onTap: () => push(context, PhotoMemoryPage(trip: t)),
                      radius: AppRadius.inner,
                      label: 'Buka Photo memory',
                      child: SizedBox(
                        height: 216,
                        child: Row(
                          children: [
                            Expanded(flex: 5, child: Photo(photos.last.src, height: 216, radius: AppRadius.inner)),
                            if (photos.length > 1) ...[
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 3,
                                child: Column(
                                  children: [
                                    Expanded(child: Photo(photos[0].src, radius: AppRadius.inner)),
                                    if (photos.length > 2) ...[
                                      const SizedBox(height: 6),
                                      Expanded(child: Photo(photos[2].src, radius: AppRadius.inner)),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              if (t.recapNote != null)
                NgCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Dari catatan Hari ${t.recapNote!.$1}', style: AppText.smallStrong.muted),
                      const SizedBox(height: 4),
                      Text(t.recapNote!.$2, style: AppText.body),
                    ],
                  ),
                ),
              // Ulasan untuk itinerary asal: dorong pengguna memberi rating setelah trip selesai.
              if (source != null && source.creator.id != app.me.id)
                NgButton(
                  reviewed ? 'Ubah ulasan itinerary' : 'Tulis ulasan itinerary',
                  kind: BtnKind.secondary,
                  icon: 'rate_review',
                  expand: true,
                  onPressed: () => showReviewSheet(context, source),
                ),
              NgButton('Bagikan recap', icon: 'share', expand: true, onPressed: () => shareText(_summary(t))),
            ],
          ),
        ],
      ),
    );
  }
}
