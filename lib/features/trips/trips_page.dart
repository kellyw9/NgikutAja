import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../create/create_itinerary_page.dart';
import '../extras/memory_pages.dart';
import '../extras/recap_page.dart';
import '../shell/home_shell.dart';
import '../travel/travel_mode_page.dart';
import 'trip_delete.dart';
import 'trip_detail_page.dart';

/// 5.1 Daftar Trip: Draft, Diadopsi, Berjalan, Selesai.
class TripsPage extends StatelessWidget {
  const TripsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<TripStatus>(
      valueListenable: tripsTab,
      builder: (context, tab, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const TabHeader('Trip Saya'),
          TabStrip(
            items: [for (final s in TripStatus.values) s.label],
            active: tab.label,
            onChanged: (l) => tripsTab.value = TripStatus.values.firstWhere((s) => s.label == l),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 24),
              children: switch (tab) {
                TripStatus.draft => _drafts(context, app),
                _ => _trips(context, app, tab),
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _drafts(BuildContext context, AppState app) {
    if (app.drafts.isEmpty) {
      return [
        EmptyState(
          icon: 'edit_note',
          title: 'Belum ada draft',
          text: 'Itinerary yang kamu simpan sebagai draft muncul di sini sampai diterbitkan.',
          action: NgButton(
            'Buat itinerary',
            kind: BtnKind.secondary,
            size: BtnSize.md,
            onPressed: () => push(context, const CreateItineraryPage(), fullscreen: true),
          ),
        ),
      ];
    }
    return [
      for (final d in app.drafts) ...[
        TripCard(
          status: TripStatus.draft,
          title: d.title,
          city: d.city,
          days: d.days,
          cover: d.cover,
          onTap: () => push(context, CreateItineraryPage(draft: d), fullscreen: true),
          menuLabel: 'Menu draft',
          onMenu: () => showDraftMenu(context, d, onOpen: () => push(context, CreateItineraryPage(draft: d), fullscreen: true)),
        ),
        const SizedBox(height: 12),
      ],
    ];
  }

  List<Widget> _trips(BuildContext context, AppState app, TripStatus tab) {
    final list = app.tripsWith(tab);
    if (list.isEmpty) {
      final (icon, title, text) = switch (tab) {
        TripStatus.diadopsi => ('luggage', 'Belum ada trip yang diadopsi', 'Adopt itinerary dari tab Explore. Trip pilihanmu akan muncul di sini.'),
        TripStatus.berjalan => ('near_me', 'Tidak ada trip yang berjalan', 'Trip yang diadopsi pindah ke sini pada hari keberangkatan.'),
        _ => ('flag', 'Belum ada trip selesai', 'Recap dan foto perjalanan tersimpan di sini setelah trip selesai.'),
      };
      return [
        EmptyState(
          icon: icon,
          title: title,
          text: text,
          action: NgButton('Cari itinerary', kind: BtnKind.secondary, size: BtnSize.md, onPressed: () => goTab(context, tabExplore)),
        ),
      ];
    }
    return [
      for (final t in list) ...[
        TripCard(
          status: tab,
          title: t.title,
          city: t.city,
          days: t.days,
          dates: t.dates,
          cover: t.cover,
          onTap: () => push(context, TripDetailPage(trip: t)),
          onMenu: () => showTripMenu(context, t),
          extra: switch (tab) {
            TripStatus.berjalan => _running(context, app, t),
            TripStatus.diadopsi => Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: AppColors.ground, borderRadius: BorderRadius.circular(AppRadius.inner)),
              child: Row(
                children: [
                  const AppIcon('event', size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(app.countdown(t) ?? '', style: AppText.bodyStrong)),
                ],
              ),
            ),
            _ => Row(
              children: [
                Expanded(
                  child: NgButton(
                    'Lihat recap',
                    kind: BtnKind.secondary,
                    size: BtnSize.md,
                    expand: true,
                    onPressed: () => push(context, RecapPage(trip: t)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: NgButton(
                    'Photo memory',
                    kind: BtnKind.ghost,
                    size: BtnSize.md,
                    expand: true,
                    onPressed: () => push(context, PhotoMemoryPage(trip: t)),
                  ),
                ),
              ],
            ),
          },
        ),
        const SizedBox(height: 12),
      ],
    ];
  }

  Widget _running(BuildContext context, AppState app, Trip t) {
    final d = app.currentDay(t);
    return Column(
      children: [
        Row(
          children: [
            Text('Hari ${d + 1} dari ${t.days}', style: AppText.small.muted),
            const Spacer(),
            Text('${t.visited()} dari ${t.places()} tempat', style: AppText.small.muted),
          ],
        ),
        const SizedBox(height: 8),
        Progress(t.places() == 0 ? 0 : t.visited() / t.places()),
        const SizedBox(height: 8),
        NgButton(
          'Buka Travel Mode',
          icon: 'near_me',
          expand: true,
          onPressed: () => push(context, TravelModePage(trip: t), fullscreen: true),
        ),
      ],
    );
  }
}
