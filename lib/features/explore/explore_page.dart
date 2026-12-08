import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../friends/friends_pages.dart';
import '../notifications/notifications_page.dart';
import '../search/search_page.dart';
import '../shell/home_shell.dart';
import '../friends/share_sheet.dart';
import '../stories/story_pages.dart';
import 'creator_profile_page.dart';
import 'post_page.dart';
import 'reviews_page.dart';

/// 2.1 Explore: beranda. Cerita teman dan akun yang diikuti di atas, lalu itinerary mereka.
/// Jelajah (kota, trending, tempat wisata) ada di tab Cari.
class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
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

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final items = app.homeFeed();

    List<Widget> feed() {
      if (loading) {
        return const [Padding(padding: EdgeInsets.symmetric(horizontal: kMargin), child: TileGridSkeleton())];
      }
      if (error != null) {
        return [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: ErrorBlock('Explore tidak bisa dimuat. Tarik ke bawah atau coba lagi.', onRetry: _load),
          ),
        ];
      }
      if (items.isEmpty) {
        // Belum mengikuti siapa pun: ajak mencari teman dan creator, sambil menampilkan yang populer.
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ikuti teman dan creator', style: AppText.h2),
                const SizedBox(height: 4),
                Text('Cerita dan itinerary mereka akan muncul di sini.', style: AppText.body.muted),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: NgButton(
                        'Cari creator',
                        kind: BtnKind.secondary,
                        size: BtnSize.md,
                        expand: true,
                        onPressed: () => goSearch(context, '', mode: 'Akun'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: NgButton(
                        'Tambah teman',
                        kind: BtnKind.secondary,
                        size: BtnSize.md,
                        expand: true,
                        onPressed: () => requireLogin(context) ? push(context, const AddFriendPage()) : null,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const SectionHead('Itinerary populer'),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: Builder(
              builder: (context) {
                final popular = app.trending().take(6).toList();
                return TileGrid(popular, onTap: (it) => openPost(context, it, list: popular));
              },
            ),
          ),
        ];
      }
      return [
        for (final it in items) PostCard(it, onOpen: () => openPost(context, it, list: items)),
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 0),
          child: Center(child: TextLink('Jelajahi itinerary lain di Cari', onTap: () => goSearch(context, ''))),
        ),
      ];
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
        Expanded(
          child: RefreshIndicator(
            color: AppColors.ink,
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                const StoryRow(),
                Container(height: 1, color: AppColors.rule, margin: const EdgeInsets.only(top: 4, bottom: 8)),
                ...feed(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Postingan itinerary di beranda: kepala creator, foto besar (ketuk dua kali untuk suka),
/// baris aksi, lalu judul dan ringkasan.
class PostCard extends StatelessWidget {
  const PostCard(this.it, {super.key, required this.onOpen});
  final Itinerary it;

  /// Buka postingan layar penuh (bisa digeser ke postingan berikutnya).
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = it.creator;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tap(
            onTap: () => push(context, CreatorProfilePage(c: c)),
            label: 'Profil ${c.name}',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 6, kMargin, 8),
              child: Row(
                children: [
                  Avatar(c.name, size: 36, tint: c.tint, photo: c.photo),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.handle.isEmpty ? c.name : c.handle, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text('${it.city}, ${timeAgo(it.publishedAt, DateTime.now())}', style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (it.music != null)
                          Row(
                            children: [
                              const AppIcon('music_note', size: 13, color: AppColors.muted),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  [it.music!.title, if (it.music!.artist.isNotEmpty) it.music!.artist].join(', '),
                                  style: AppText.small.muted,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          DoubleTapLike(
            onLike: () {
              if (!requireLogin(context)) return false;
              if (!app.liked.contains(it.id)) app.toggleLike(it);
              return true;
            },
            child: GestureDetector(
              onTap: onOpen,
              // Bingkai mengikuti bentuk foto: lanskap tetap lanskap, potret paling tinggi 4:5.
              child: AspectFrame(
                src: it.cover,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Photo(
                      it.cover,
                      placeholderIcon: 'landscape',
                      semantic: '${it.hasVideo ? 'Video' : 'Foto'} ${it.title}. Ketuk untuk membuka, ketuk dua kali untuk menyukai.',
                    ),
                    if (it.hasVideo) const Positioned(top: 12, right: 12, child: VideoBadge(size: 32)),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 4, 0),
            child: Row(
              children: [
                LikeButton(it, onGuest: () => requireLogin(context)),
                ActionIcon(
                  icon: const AppIcon('chat_bubble', size: 24),
                  count: compactCount(app.commentsOf(it).length),
                  label: '${app.commentsOf(it).length} komentar, buka komentar',
                  onTap: () => push(context, ReviewsPage(it: it, comments: true)),
                ),
                ActionIcon(icon: const AppIcon('share', size: 24), label: 'Bagikan ke teman atau aplikasi lain', onTap: () => showShareSheet(context, it)),
                const Spacer(),
                WishButton(it, boxed: false, onGuest: () => requireLogin(context)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: Tap(
              onTap: onOpen,
              label: 'Buka ${it.title}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(it.title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  MetaRow([
                    ('schedule', '${it.days} hari'),
                    ('pin_drop', '${it.places} tempat'),
                    if (it.estimate != null) ('payments', rp(it.estimate!)),
                  ]),
                  if (it.desc.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(it.desc, style: AppText.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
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

/// Buka tab Cari, langsung dengan kata kunci (kosong = halaman awal Cari). [mode]: 'Kota', 'Itinerary', atau 'Akun'.
void goSearch(BuildContext context, String query, {String? mode}) {
  searchRequest.value = SearchRequest(query, mode: mode);
  goTab(context, tabSearch);
}
