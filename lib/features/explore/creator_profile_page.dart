import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../friends/friends_pages.dart';
import '../profile/people_page.dart';
import 'itinerary_detail_page.dart';

/// 2.4 Profil Creator.
class CreatorProfilePage extends StatefulWidget {
  const CreatorProfilePage({super.key, required this.c});
  final Creator c;

  @override
  State<CreatorProfilePage> createState() => _CreatorProfilePageState();
}

class _CreatorProfilePageState extends State<CreatorProfilePage> {
  Creator get c => widget.c;

  @override
  void initState() {
    super.initState();
    // Dibuka dari pencarian atau notifikasi (angka -1): bio dan angka dimuat di latar belakang.
    AppScope.read(context).completeProfile(c);
  }

  /// Daftar pengikut atau mengikuti akun ini. Tamu diminta masuk dulu.
  void _people(bool followers) {
    if (!requireLogin(context)) return;
    push(context, PeoplePage(followers: followers, of: c == AppScope.read(context).me ? null : c));
  }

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
        padding: withNavInset(context, const EdgeInsets.only(bottom: 24)),
        children: [
          ProfileHead(
            p: c,
            itins: all.length,
            // Creator contoh (tidak ada di server): angkanya tampil tapi tidak bisa diketuk.
            onFollowers: app.seed.creators.containsKey(c.id) ? null : () => _people(true),
            onFollowing: app.seed.creators.containsKey(c.id) ? null : () => _people(false),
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
          const SizedBox(height: 16),
          Container(height: 1, color: AppColors.rule),
          const SizedBox(height: 2),
          if (all.isEmpty)
            const EmptyState(icon: 'map', title: 'Belum ada itinerary', text: 'Creator ini belum mempublish itinerary.', height: 200)
          else
            ProfileGrid(all, onTap: (it) => openItinerary(context, it)),
        ],
      ),
    );
  }
}
