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
    final app = AppScope.read(context);
    app.completeProfile(c);
    // Foto dan tanda "akun dihapus" terbaru dari profiles/{uid}.
    if (!app.seed.creators.containsKey(c.id) && c.id != app.me.id) Profiles.instance.refresh(c.id);
  }

  /// Daftar pengikut atau mengikuti akun ini. Tamu diminta masuk dulu.
  void _people(bool followers) {
    if (!requireLogin(context)) return;
    push(context, PeoplePage(followers: followers, of: c == AppScope.read(context).me ? null : c));
  }

  /// Akun contoh tidak punya daftar di server: beri tahu, jangan diam saja.
  void _demoOnly() => showNgSnack(context, 'Daftar pengikut hanya tersedia untuk akun asli.');

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Profiles.instance, builder: (context, _) => _page(context));

  Widget _page(BuildContext context) {
    final app = AppScope.of(context);
    final all = app.byCreator(c).where((x) => !x.isDraft).toList();
    final following = app.isFollowing(c);
    // Akun yang dihapus: itinerary-nya tetap bisa dilihat dan diadopsi, tapi tidak bisa diikuti atau diajak berteman.
    final deleted = c != app.me && Profiles.instance.isDeleted(c.id);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        actions: [
          if (!deleted)
            IconBtn('share', label: 'Bagikan profil', onTap: () => shareText('${c.name} (${c.handle}) menulis ${all.length} itinerary di NgikutAja.')),
        ],
      ),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.only(bottom: 24)),
        children: [
          ProfileHead(
            p: c,
            deleted: deleted,
            itins: all.length,
            // Creator contoh (tidak ada di server): angkanya bawaan seed, diketuk hanya memberi pesan.
            onFollowers: app.seed.creators.containsKey(c.id) ? _demoOnly : () => _people(true),
            onFollowing: app.seed.creators.containsKey(c.id) ? _demoOnly : () => _people(false),
            action: c == app.me
                ? const SizedBox()
                : deleted
                ? (following
                      ? NgButton('Berhenti mengikuti', kind: BtnKind.ghost, size: BtnSize.md, expand: true, onPressed: () => app.toggleFollow(c))
                      : const SizedBox())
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
