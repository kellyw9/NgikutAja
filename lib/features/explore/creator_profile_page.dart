import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../friends/friends_pages.dart';
import 'itinerary_detail_page.dart';

/// 2.4 Profil Creator.
class CreatorProfilePage extends StatelessWidget {
  const CreatorProfilePage({super.key, required this.c});
  final Creator c;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final all = app.byCreator(c).where((x) => !x.isDraft).toList();
    final following = app.isFollowing(c);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        actions: [
          IconBtn('share', label: 'Bagikan profil', onTap: () => shareText('${c.name} (${c.handle}) menulis ${all.length} itinerary di NgikutAja.')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          ProfileHead(
            p: c,
            itins: all.length,
            action: c == app.me
                ? const SizedBox()
                : Row(
                    children: [
                      Expanded(
                        child: NgButton(
                          following ? 'Mengikuti' : 'Ikuti',
                          kind: following ? BtnKind.ghost : BtnKind.primary,
                          size: BtnSize.md,
                          expand: true,
                          icon: following ? 'check' : null,
                          onPressed: () => requireLogin(context) ? app.toggleFollow(c) : null,
                        ),
                      ),
                      // Creator contoh bawaan bukan akun sungguhan: tidak bisa dijadikan teman setelah login ke server.
                      if (app.uid == null || !app.seed.creators.containsKey(c.id)) ...[
                        const SizedBox(width: 10),
                        Expanded(child: FriendButton(Person(c.name, c.handle, c.tint, c.id), expand: true)),
                      ],
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 20, kMargin, 0),
            child: Column(
              children: [
                Align(alignment: Alignment.centerLeft, child: Text('Itinerary', style: AppText.h2)),
                const SizedBox(height: 14),
                if (all.isEmpty)
                  const EmptyState(icon: 'map', title: 'Belum ada itinerary', text: 'Creator ini belum mempublish itinerary.', height: 200)
                else
                  Grid2(all, onTap: (it) => openItinerary(context, it), onGuest: () => requireLogin(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
