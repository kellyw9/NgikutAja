import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../explore/creator_profile_page.dart';
import '../explore/explore_page.dart' show Bell;
import '../explore/itinerary_detail_page.dart';
import '../friends/friends_pages.dart';
import '../purchase/purchase_pages.dart';
import 'dashboard_page.dart';
import 'edit_profile_page.dart';
import 'people_page.dart';
import 'settings_page.dart';

/// 9.1 Profil Saya (tab). Isi utamanya grid itinerary; menu lain di ikon kanan atas.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool saved = false;

  void _menu() {
    final app = AppScope.read(context);
    void go(BuildContext ctx, Widget page) {
      Navigator.pop(ctx);
      push(context, page);
    }

    showNgSheet<void>(
      context,
      title: 'Menu',
      builder: (ctx) => Column(
        children: [
          ListRow(
            icon: 'group',
            title: 'Teman',
            sub: app.requestsIn.isEmpty ? '${app.friends.length} teman' : '${app.friends.length} teman, ${app.requestsIn.length} permintaan baru',
            padH: 0,
            onTap: () => go(ctx, FriendsPage(requests: app.requestsIn.isNotEmpty)),
          ),
          const NgDivider(inset: 36, color: AppColors.line),
          ListRow(
            icon: 'bar_chart',
            title: 'Creator dashboard',
            sub: '${thousands(app.totalAdopt)} adopsi dari ${app.mine.length} itinerary',
            padH: 0,
            onTap: () => go(ctx, const DashboardPage()),
          ),
          const NgDivider(inset: 36, color: AppColors.line),
          ListRow(
            icon: 'local_activity',
            title: 'Pesanan saya',
            sub: '${app.transactions.length} pesanan tiket',
            padH: 0,
            onTap: () => go(ctx, const PurchaseHistoryPage()),
          ),
          const NgDivider(inset: 36, color: AppColors.line),
          ListRow(icon: 'settings', title: 'Pengaturan', padH: 0, onTap: () => go(ctx, const SettingsPage())),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final mine = app.mine;
    final wished = app.itineraries.where((x) => app.wishlist.contains(x.id)).toList();
    final items = saved ? wished : mine;
    final friendsLabel = app.requestsIn.isEmpty ? 'Teman' : 'Teman (${app.requestsIn.length} baru)';
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        TabHeader(
          'Profil',
          actions: [
            Bell(icon: 'menu', label: 'Menu profil', dot: app.requestsIn.isNotEmpty, onTap: _menu),
          ],
        ),
        ProfileHead(
          p: app.me,
          itins: mine.length,
          onFollowers: () => push(context, const PeoplePage(followers: true)),
          onFollowing: () => push(context, const PeoplePage(followers: false)),
          action: Row(
            children: [
              Expanded(
                child: NgButton(
                  'Edit profil',
                  kind: BtnKind.ghost,
                  size: BtnSize.md,
                  expand: true,
                  onPressed: () => push(context, const EditProfilePage(), fullscreen: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: NgButton(
                  friendsLabel,
                  kind: BtnKind.ghost,
                  size: BtnSize.md,
                  expand: true,
                  onPressed: () => push(context, FriendsPage(requests: app.requestsIn.isNotEmpty)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _GridTabs(saved: saved, onChanged: (v) => setState(() => saved = v)),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 32, kMargin, 0),
            child: Text(
              saved ? 'Itinerary yang kamu simpan muncul di sini.' : 'Belum ada itinerary yang terbit. Buat lewat tombol Create.',
              style: AppText.body.muted,
              textAlign: TextAlign.center,
            ),
          )
        else
          ProfileGrid(items, onTap: (it) => openItinerary(context, it)),
      ],
    );
  }
}

/// Dua tab ikon di atas grid: itinerary milik sendiri dan yang disimpan.
class _GridTabs extends StatelessWidget {
  const _GridTabs({required this.saved, required this.onChanged});
  final bool saved;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget tab(String icon, String label, bool value) {
      final on = saved == value;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          label: label,
          child: InkWell(
            onTap: () => onChanged(value),
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? AppColors.teal : AppColors.rule, width: on ? 2 : 1))),
              child: AppIcon(icon, color: on ? AppColors.ink : AppColors.muted, filled: on),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(children: [tab('grid_view', 'Itinerary saya', false), tab('bookmark', 'Disimpan', true)]),
    );
  }
}

/// Buka profil creator lain (dipakai dari daftar orang).
void openCreator(BuildContext context, Creator c) => push(context, CreatorProfilePage(c: c));
