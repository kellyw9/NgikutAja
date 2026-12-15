import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'travel_mode_page.dart' show TravelStopPage;

/// Riwayat check-in satu trip, per hari. Diambil dari halaman riwayat check-in Travel Mode
/// (lib/travel_mode/check_in_history_page.dart), disesuaikan dengan data trip dan desain aplikasi.
class CheckinHistoryPage extends StatelessWidget {
  const CheckinHistoryPage({super.key, required this.trip});
  final Trip trip;

  static String dayLabel(Trip t, int d) {
    final date = t.dayDate(d);
    return 'Hari ${d + 1}${date != null ? ', ${weekdaysLong[date.weekday - 1]} ${date.day} ${monthsShort[date.month - 1]}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    final t = trip;
    final days = [
      for (var d = 0; d < t.plan.length; d++)
        (
          day: d,
          stops: [
            for (var k = 0; k < t.plan[d].length; k++)
              if (t.isChecked(d, k)) k,
          ],
        ),
    ].where((x) => x.stops.isNotEmpty).toList();

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: 'Riwayat check-in', sub: t.title),
      body: days.isEmpty
          ? const EmptyState(
              icon: 'history',
              title: 'Belum ada check-in',
              text: 'Tempat yang sudah kamu check-in akan muncul di sini, lengkap dengan jamnya.',
            )
          : ListView(
              padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
              children: [
                Text('${t.visited()} dari ${t.places()} tempat sudah di-check-in.', style: AppText.body.muted),
                const SizedBox(height: 6),
                Progress(t.places() == 0 ? 0 : t.visited() / t.places()),
                for (final x in days) ...[
                  const SizedBox(height: 18),
                  Semantics(header: true, child: Text(dayLabel(t, x.day), style: AppText.h2)),
                  const SizedBox(height: 8),
                  BoxList(
                    children: [
                      for (final k in x.stops)
                        ListRow(
                          lead: Marker(k + 1, state: MarkerState.done, size: 22),
                          title: t.plan[x.day][k].name,
                          sub: 'Check-in pukul ${t.checkins['${x.day}-$k']}',
                          padH: 14,
                          onTap: () => push(context, TravelStopPage(trip: t, day: x.day, i: k)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}
