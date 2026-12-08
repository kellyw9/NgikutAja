import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../friends/friends_pages.dart';
import '../notifications/notifications_page.dart';
import '../search/search_page.dart';
import '../shell/home_shell.dart';
import 'itinerary_detail_page.dart';

/// 2.1 Explore / Feed.
class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  String tab = 'Trending';
  bool loading = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await AppScope.read(context).loadFeed();
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => loading = false);
  }

  void _switch(String t) {
    if (t == tab) return;
    setState(() => tab = t);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final items = switch (tab) {
      'Terbaru' => app.latest().where((x) => x.creator != app.me).toList(),
      'Following' => app.fromFollowing(),
      _ => app.trending(),
    };

    Widget feed() {
      if (loading) {
        return const Padding(
          padding: EdgeInsets.symmetric(horizontal: kMargin),
          child: Column(children: [TileGridSkeleton(), SizedBox(height: 20), TileGridSkeleton()]),
        );
      }
      if (error != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: ErrorBlock('Feed Explore tidak bisa dimuat. Tarik ke bawah atau coba lagi.', onRetry: _load),
        );
      }

      if (items.isEmpty && tab != 'Following') {
        return const Padding(
          padding: EdgeInsets.symmetric(horizontal: kMargin),
          child: EmptyState(
            icon: 'map',
            title: 'Belum ada itinerary',
            text: 'Itinerary yang diterbitkan creator akan muncul di sini. Tarik ke bawah untuk memuat ulang.',
            height: 300,
          ),
        );
      }

      if (items.isEmpty && tab == 'Following') {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: EmptyState(
            icon: 'person_add',
            title: 'Belum mengikuti creator',
            text: 'Ikuti creator dari halaman itinerary. Itinerary terbaru mereka akan muncul di sini.',
            action: NgButton('Lihat yang trending', kind: BtnKind.secondary, size: BtnSize.md, onPressed: () => _switch('Trending')),
            height: 300,
          ),
        );
      }
      // Grid dua kolom: lebih banyak itinerary terlihat sekaligus, fotonya yang bicara.
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: TileGrid(items, onTap: (it) => openItinerary(context, it)),
      );
    }

    return Column(
      children: [
        TabHeader(
          'Explore',
          actions: [
            Bell(
              icon: 'chat_bubble',
              label: 'Pesan',
              dot: app.requestsIn.isNotEmpty || app.unreadChats > 0,
              onTap: () {
                if (requireLogin(context)) push(context, const ChatListPage());
              },
            ),
            Bell(onTap: () => push(context, const NotificationsPage())),
          ],
        ),
        TabStrip(items: const ['Trending', 'Terbaru', 'Following'], active: tab, onChanged: _switch),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.ink,
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.only(top: 16, bottom: 24),
              children: [
                if (tab == 'Trending' && !loading) ...[
                  // Kota populer sebagai deretan lingkaran: ringkas, satu baris, langsung ke hasil Cari.
                  SizedBox(
                    height: 96,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: AppState.cities.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 4),
                      itemBuilder: (_, i) {
                        if (i == AppState.cities.length) {
                          return StoryCircle(label: 'Semua kota', icon: 'search', onTap: () => goSearch(context, ''));
                        }
                        final c = AppState.cities[i];
                        final n = app.cityCount(c);
                        return StoryCircle(
                          label: c.name,
                          photo: c.photo,
                          semantic: '${c.name}, ${n == 0 ? 'belum ada itinerary' : '$n itinerary'}',
                          onTap: () => goSearch(context, c.name),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                feed(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lonceng notifikasi dengan titik merah saat ada yang belum dibaca.
class Bell extends StatelessWidget {
  const Bell({super.key, required this.onTap, this.icon = 'notifications', this.label = 'Notifikasi', this.dot});
  final VoidCallback onTap;
  final String icon;
  final String label;

  /// Titik merah. Null = ikut notifikasi yang belum dibaca.
  final bool? dot;

  @override
  Widget build(BuildContext context) {
    final unread = dot ?? AppScope.of(context).hasUnread;
    return Stack(
      children: [
        IconBtn(icon, label: unread ? '$label, ada yang baru' : label, onTap: onTap),
        if (unread)
          Positioned(
            left: 25,
            top: 9,
            child: IgnorePointer(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: AppColors.negative,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.ground, width: 2),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Buka tab Cari, langsung dengan kata kunci (kosong = halaman awal Cari).
void goSearch(BuildContext context, String query) {
  searchRequest.value = SearchRequest(query);
  goTab(context, tabSearch);
}
