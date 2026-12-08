import 'package:flutter/material.dart';

import '../core/colors.dart';
import '../core/icons.dart';
import '../core/nav.dart';
import '../core/text.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import 'layout.dart';
import 'live_map.dart';

/// Peta rute untuk daftar stop: penanda bernomor di titik asli dan garis rute. Diketuk untuk membuka
/// peta layar penuh. Stop tanpa titik lokasi tidak bisa digambar, dan disebutkan di bawah peta.
class StopsMapCard extends StatelessWidget {
  const StopsMapCard({super.key, required this.stops, required this.title, this.height = 180});
  final List<Stop> stops;

  /// Judul peta layar penuh, misalnya "Rute Hari 1".
  final String title;
  final double height;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final points = [
      for (var i = 0; i < stops.length; i++)
        if (stops[i].hasPoint) (i + 1, LatLng(stops[i].lat!, stops[i].lng!)),
    ];
    final missing = stops.length - points.length;
    if (points.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(AppRadius.card)),
        child: Row(
          children: [
            const AppIcon('map', color: AppColors.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                stops.isEmpty ? 'Belum ada tempat di hari ini.' : 'Titik lokasi tempat di hari ini belum diisi, jadi rutenya belum bisa digambar di peta.',
                style: AppText.small.muted,
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: 'Peta $title, ${points.length} tempat. Ketuk untuk membuka peta penuh.',
          child: GestureDetector(
            onTap: () => push(
              context,
              Scaffold(
                appBar: NgAppBar(title: title),
                body: RouteMap(stops: points, interactive: true, roads: app.liveApis),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.card),
              child: SizedBox(
                height: height,
                // Pratinjau diam: halaman tetap bisa digulir di atas peta.
                child: AbsorbPointer(child: RouteMap(stops: points, roads: app.liveApis)),
              ),
            ),
          ),
        ),
        if (missing > 0) ...[
          const SizedBox(height: 6),
          Text('$missing tempat belum punya titik peta, jadi tidak tampil di rute.', style: AppText.small.muted),
        ],
      ],
    );
  }
}
