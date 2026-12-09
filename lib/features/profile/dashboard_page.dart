import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../explore/itinerary_detail_page.dart';

/// 9.6 Creator Dashboard: angka adopsi, dilihat, suka, dan ulasan untuk itinerary milik akun ini.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // Yang paling sering diadopsi di atas.
    final mine = app.mine..sort((a, b) => b.adopted.compareTo(a.adopted));

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Creator dashboard'),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              FactStrip([
                ('Itinerary terbit', '${mine.length}'),
                ('Total adopsi', thousands(app.totalAdopt)),
                ('Dilihat', thousands(app.totalViews)),
              ]),
              FactStrip([
                ('Disukai', thousands(app.totalLikes)),
                ('Ulasan', thousands(app.totalReviews)),
                ('Rating rata-rata', app.averageRating == null ? 'Belum ada' : decimal(app.averageRating!)),
              ]),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Itinerary yang kamu kelola', style: AppText.h2),
                  const SizedBox(height: 8),
                  if (mine.isEmpty)
                    Text('Belum ada itinerary yang terbit.', style: AppText.body.muted)
                  else
                    BoxList(
                      inset: 78,
                      children: [
                        for (final x in mine)
                          Tap(
                            onTap: () => openItinerary(context, x),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 76),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                child: Row(
                                  children: [
                                    Photo(x.cover, width: 52, height: 52, radius: AppRadius.inner),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(x.title, style: AppText.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
                                          const SizedBox(height: 4),
                                          MetaRow([
                                            ('visibility', '${thousands(x.views)} dilihat'),
                                            ('luggage', '${thousands(x.adopted)} adopsi'),
                                            ('star', x.rating == null ? 'Belum ada rating' : decimal(x.rating!)),
                                          ], gap: 10),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
