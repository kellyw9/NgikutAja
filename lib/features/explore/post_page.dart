import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../friends/share_sheet.dart';
import '../trips/adopt_page.dart';
import 'creator_profile_page.dart';
import 'itinerary_detail_page.dart';
import 'reviews_page.dart';

/// Buka satu postingan dari beranda. Tamu boleh melihat postingan; jadwal lengkap dan adopt minta masuk.
void openPost(BuildContext context, Itinerary it) => Navigator.of(context).push(
  MaterialPageRoute(settings: const RouteSettings(name: 'post'), builder: (_) => PostPage(it: it)),
);

/// Satu postingan itinerary: kepala creator, foto, tombol adopt di bawah foto, aksi, keterangan,
/// pratinjau komentar. Jadwal per jam dan peta ada di halaman detail.
class PostPage extends StatefulWidget {
  const PostPage({super.key, required this.it});
  final Itinerary it;

  @override
  State<PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<PostPage> {
  bool more = false;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    // Hitung dilihat dan muat komentar, sama seperti halaman detail.
    app.openItinerary(widget.it);
    app.refreshItinerary(widget.it).then((ada) {
      if (!ada && mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Postingan ini sudah tidak tersedia.')));
      }
    });
  }

  void _adopt() {
    if (requireLogin(context, reason: 'Masuk dulu untuk menyalin itinerary ini ke trip kamu.')) {
      push(context, AdoptPage(it: widget.it), fullscreen: true);
    }
  }

  void _comments() => push(context, ReviewsPage(it: widget.it, comments: true));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final it = widget.it;
    final c = it.creator;
    final mine = c == app.me;
    final comments = app.commentsOf(it);
    final preview = comments.where((x) => x.replyTo == null).take(2).toList();

    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Postingan'),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 4, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Tap(
                    onTap: () => push(context, CreatorProfilePage(c: c)),
                    radius: 6,
                    label: 'Profil ${c.name}',
                    child: Row(
                      children: [
                        Avatar(c.name, size: 36, tint: c.tint, photo: c.photo),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.handle.isEmpty ? c.name : c.handle, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(it.region.isEmpty ? it.city : it.region, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!mine)
                  NgButton(
                    app.isFollowing(c) ? 'Mengikuti' : 'Ikuti',
                    kind: app.isFollowing(c) ? BtnKind.ghost : BtnKind.text,
                    size: BtnSize.md,
                    onPressed: () => requireLogin(context) ? app.toggleFollow(c) : null,
                  ),
              ],
            ),
          ),
          DoubleTapLike(
            onLike: () {
              if (!requireLogin(context)) return false;
              if (!app.liked.contains(it.id)) app.toggleLike(it);
              return true;
            },
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: Photo(it.cover, placeholderIcon: 'landscape', semantic: 'Foto ${it.title}. Ketuk dua kali untuk menyukai.'),
            ),
          ),
          _AdoptStrip(it, onTap: _adopt),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 4, 0),
            child: Row(
              children: [
                LikeButton(it, onGuest: () => requireLogin(context)),
                ActionIcon(
                  icon: const AppIcon('chat_bubble', size: 24),
                  count: compactCount(comments.length),
                  label: '${comments.length} komentar, buka komentar',
                  onTap: _comments,
                ),
                ActionIcon(icon: const AppIcon('share', size: 24), label: 'Bagikan ke teman atau aplikasi lain', onTap: () => showShareSheet(context, it)),
                const Spacer(),
                WishButton(it, boxed: false, onGuest: () => requireLogin(context)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 2, kMargin, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.title, style: AppText.title),
                const SizedBox(height: 4),
                MetaRow([
                  ('schedule', '${it.days} hari'),
                  ('pin_drop', '${it.places} tempat'),
                  if (it.estimate != null) ('payments', rp(it.estimate!)),
                ]),
                if (it.desc.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(it.desc, style: AppText.body, maxLines: more ? null : 3, overflow: more ? null : TextOverflow.ellipsis),
                  if (it.desc.length > 120) TextLink(more ? 'Tutup' : 'Selengkapnya', onTap: () => setState(() => more = !more)),
                ],
                if (it.tags.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(it.tags.map((t) => '#${t.toLowerCase().replaceAll(' ', '')}').join('  '), style: AppText.smallStrong.c(AppColors.primaryStrong)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          ListRow(
            icon: 'map',
            title: 'Lihat jadwal dan rute',
            sub: 'Jadwal per jam dan peta untuk ${it.days} hari',
            onTap: () => openItinerary(context, it),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Satu area ketuk untuk semua pratinjau komentar, supaya targetnya cukup besar.
                if (comments.isNotEmpty)
                  Tap(
                    onTap: _comments,
                    radius: 6,
                    label: 'Buka ${comments.length} komentar',
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44, minWidth: double.infinity),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (comments.length > preview.length)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text('Lihat semua ${comments.length} komentar', style: AppText.body.muted),
                              ),
                            for (final x in preview)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Text.rich(
                                  TextSpan(children: [TextSpan(text: x.name, style: AppText.bodyStrong), TextSpan(text: '  ${x.text}')]),
                                  style: AppText.body,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Tap(
                  onTap: () => requireLogin(context) ? _comments() : null,
                  radius: 6,
                  label: 'Tulis komentar',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Avatar(app.me.name, size: 28, tint: app.me.tint, photo: app.me.photo),
                        const SizedBox(width: 10),
                        Text('Tulis komentar', style: AppText.body.muted),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(timeAgo(it.publishedAt, DateTime.now()), style: AppText.small.muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bilah adopt tepat di bawah foto, selebar layar.
class _AdoptStrip extends StatelessWidget {
  const _AdoptStrip(this.it, {required this.onTap});
  final Itinerary it;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Adopt itinerary ini, gratis',
    excludeSemantics: true,
    child: Material(
      color: AppColors.ink,
      child: InkWell(
        onTap: onTap,
        focusColor: AppColors.white.withValues(alpha: .2),
        splashColor: AppColors.white.withValues(alpha: .12),
        highlightColor: AppColors.white.withValues(alpha: .08),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 10),
            child: Row(
              children: [
                const AppIcon('luggage', size: 22, color: AppColors.white),
                const SizedBox(width: 12),
                Expanded(child: Text('Adopt itinerary', style: AppText.bodyStrong.c(AppColors.white))),
                Text('Gratis', style: AppText.small.c(AppColors.white)),
                const SizedBox(width: 6),
                const AppIcon('chevron_right', size: 20, color: AppColors.white),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
