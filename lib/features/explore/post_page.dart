import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/ui.dart';
import '../friends/share_sheet.dart';
import '../service/clip_player.dart';
import 'creator_profile_page.dart';
import 'explore_page.dart' show goSearch;
import 'itinerary_detail_page.dart';
import 'post_sound.dart';
import 'reviews_page.dart';

/// Buka postingan layar penuh. Geser ke atas untuk postingan berikutnya di [list]
/// (urutan yang sama dengan feed tempat postingan diketuk). Setelah [list] habis, itinerary
/// populer lain menyusul sebagai saran, jadi feed yang masih sedikit tetap bisa digeser.
void openPost(BuildContext context, Itinerary it, {List<Itinerary>? list}) {
  final own = list == null || !list.contains(it) ? [it] : List<Itinerary>.of(list);
  final more = AppScope.read(context).trending().where((x) => !own.contains(x)).toList();
  Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'post'),
      builder: (_) => PostPage(items: [...own, ...more], start: own.indexOf(it), suggestedFrom: own.length),
    ),
  );
}

/// Postingan itinerary layar penuh seperti Reels: foto atau video memenuhi layar, aksi di kanan,
/// creator dan keterangan di kiri bawah, lalu tombol jadwal dan adopt. Tamu boleh melihat;
/// adopt dan jadwal lengkap meminta masuk.
class PostPage extends StatefulWidget {
  const PostPage({super.key, required this.items, this.start = 0, this.suggestedFrom});
  final List<Itinerary> items;
  final int start;

  /// Postingan mulai indeks ini adalah saran (bukan dari feed asal). Null = tidak ada saran.
  final int? suggestedFrom;

  @override
  State<PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<PostPage> {
  late final _pages = PageController(initialPage: widget.start);
  late int page = widget.start;

  @override
  void initState() {
    super.initState();
    _opened(widget.start);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Hitung dilihat dan muat komentar. Kalau itinerary sudah dihapus, lewati ke berikutnya.
  void _opened(int i) {
    if (i >= widget.items.length) return;
    final app = AppScope.read(context);
    final it = widget.items[i];
    app.openItinerary(it);
    app.refreshItinerary(it).then((ada) {
      if (ada || !mounted) return;
      setState(() => widget.items.remove(it));
      if (widget.items.isEmpty) Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Postingan ini sudah tidak tersedia.')));
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            PageView.builder(
              controller: _pages,
              scrollDirection: Axis.vertical,
              itemCount: items.length + 1,
              onPageChanged: (i) {
                setState(() => page = i);
                _opened(i);
              },
              itemBuilder: (_, i) => i < items.length
                  ? _Reel(
                      items[i],
                      key: ValueKey(items[i].id),
                      active: i == page,
                      suggested: widget.suggestedFrom != null && i >= widget.suggestedFrom! && widget.suggestedFrom! > 0,
                    )
                  : const _End(),
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, kMargin, 0),
                child: Row(
                  children: [
                    IconBtn('arrow_back', label: 'Kembali', color: AppColors.white, onTap: () => Navigator.maybePop(context)),
                    const SizedBox(width: 4),
                    Semantics(header: true, child: Text('Postingan', style: AppText.h2.c(AppColors.white))),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bayangan teks di atas foto atau video.
const _shade = [Shadow(color: Color(0x99000000), blurRadius: 6)];

class _Reel extends StatefulWidget {
  const _Reel(this.it, {super.key, required this.active, this.suggested = false});
  final Itinerary it;

  /// Saran di luar feed asal: diberi keterangan kecil di atas nama creator.
  final bool suggested;

  /// Halaman yang sedang tampil: hanya video halaman ini yang diputar.
  final bool active;

  @override
  State<_Reel> createState() => _ReelState();
}

class _ReelState extends State<_Reel> {
  bool paused = false;
  bool more = false;

  final _music = ClipPlayer();
  late final AppLifecycleListener _life = AppLifecycleListener(onHide: () => _music.pause(), onShow: _syncMusic);

  @override
  void initState() {
    super.initState();
    _life;
    postSound.addListener(_onSound);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMusic());
  }

  void _onSound() {
    if (mounted) setState(() {});
    _syncMusic();
  }

  @override
  void didUpdateWidget(_Reel old) {
    super.didUpdateWidget(old);
    // Kembali ke halaman ini: video diputar lagi.
    if (widget.active && !old.active) paused = false;
    if (widget.active != old.active) _syncMusic();
  }

  @override
  void dispose() {
    postSound.removeListener(_onSound);
    _life.dispose();
    _music.dispose();
    super.dispose();
  }

  /// Musik berputar hanya di postingan yang sedang tampil, tidak dijeda, dan tidak dimatikan.
  /// Bagian [PostMusic.start] sampai [PostMusic.end] diulang terus.
  Future<void> _syncMusic() async {
    final m = widget.it.music;
    if (m == null || !mounted || !AppScope.read(context).liveApis) return;
    try {
      // Suara postingan mati (bawaan, seperti Instagram): lagu tidak diputar sama sekali.
      if (!widget.active || paused || !postSound.value) {
        await _music.pause();
        return;
      }
      await _music.play(m.audio, start: m.start, end: m.end);
    } catch (e) {
      debugPrint('Musik postingan tidak bisa diputar: $e');
    }
  }

  void _toggleMute() => postSound.value = !postSound.value;

  /// Info lagu: pencipta, Jamendo sebagai penyedia, lisensi, dan tautan ke halaman lagunya.
  Future<void> _musicInfo(PostMusic m) => showNgSheet<void>(
    context,
    title: m.title,
    sub: m.artist.isEmpty ? null : 'Pencipta: ${m.artist}',
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Lagu dari Jamendo, berlisensi Creative Commons.', style: AppText.body.muted),
        if (m.license.isNotEmpty) Align(alignment: Alignment.centerLeft, child: TextLink('Lihat lisensinya', onTap: () => openLink(m.license))),
        const SizedBox(height: 4),
        if (m.url.isNotEmpty) ListRow(icon: 'north_east', title: 'Buka halaman lagu di Jamendo', padH: 0, onTap: () => openLink(m.url)),
        ListRow(
          icon: 'music_note',
          title: postSound.value ? 'Matikan suara' : 'Nyalakan suara',
          padH: 0,
          trailing: null,
          onTap: () {
            Navigator.pop(ctx);
            _toggleMute();
          },
        ),
      ],
    ),
  );

  void _adopt() => startAdopt(context, widget.it);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final it = widget.it;
    final c = it.creator;
    final mine = c == app.me;
    final following = app.isFollowing(c);
    final liked = app.loggedIn && app.liked.contains(it.id);
    final saved = app.loggedIn && app.wishlist.contains(it.id);
    final comments = app.commentsOf(it).length;
    final white = AppText.body.copyWith(color: AppColors.white, shadows: _shade);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    const bar = 72.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        DoubleTapLike(
          onLike: () {
            if (!requireLogin(context)) return false;
            if (!app.liked.contains(it.id)) app.toggleLike(it);
            return true;
          },
          child: GestureDetector(
            onTap: it.hasVideo
                ? () {
                    setState(() => paused = !paused);
                    _syncMusic();
                  }
                : null,
            child: Semantics(
              label: it.hasVideo
                  ? 'Video ${it.title}. ${paused ? 'Dijeda, ketuk untuk memutar' : 'Ketuk untuk menjeda'}, ketuk dua kali untuk menyukai.'
                  : 'Foto ${it.title}. Ketuk dua kali untuk menyukai.',
              child: SizedBox.expand(
                // Seluruh foto atau video tampil (tidak dipotong); sisanya hitam.
                child: it.hasVideo
                    // Postingan bermusik: suara video dimatikan supaya tidak bertabrakan dengan lagunya.
                    ? ItineraryVideo(
                        src: it.video!,
                        poster: it.cover,
                        playing: widget.active && !paused,
                        progress: true,
                        fit: BoxFit.contain,
                        muted: it.music != null || !postSound.value,
                      )
                    : Photo(it.cover, placeholderIcon: 'landscape', fit: BoxFit.contain),
              ),
            ),
          ),
        ),
        if (paused)
          const IgnorePointer(
            child: Center(child: VideoBadge(size: 72)),
          ),
        // Gradasi atas dan bawah supaya tombol dan teks putih tetap terbaca di foto terang.
        const Positioned(left: 0, right: 0, top: 0, height: 140, child: IgnorePointer(child: _Fade(top: true))),
        const Positioned(left: 0, right: 0, bottom: 0, height: 380, child: IgnorePointer(child: _Fade(top: false))),
        Positioned(
          right: 4,
          bottom: bar + bottomInset + 8,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Suara video dan musik, sama dengan tombol di feed (pilihannya berlaku untuk semua postingan).
              if (it.hasVideo || it.music != null) const Padding(padding: EdgeInsets.only(bottom: 4), child: SoundToggle(size: 40)),
              _Side(
                icon: HeartIcon(on: liked, size: 30, color: AppColors.white),
                count: compactCount(it.likes),
                label: liked ? 'Batal suka, ${it.likes} suka' : 'Suka, ${it.likes} suka',
                onTap: () {
                  if (!requireLogin(context)) return;
                  if (!liked) HapticFeedback.lightImpact();
                  app.toggleLike(it);
                },
              ),
              _Side(
                icon: const AppIcon('chat_bubble', size: 30, color: AppColors.white),
                count: compactCount(comments),
                label: '$comments komentar, buka komentar',
                onTap: () => push(context, ReviewsPage(it: it, comments: true)),
              ),
              _Side(
                icon: const AppIcon('share', size: 30, color: AppColors.white),
                count: 'Kirim',
                label: 'Bagikan ke teman atau aplikasi lain',
                onTap: () => showShareSheet(context, it),
              ),
              _Side(
                icon: AppIcon('bookmark', size: 30, filled: saved, color: AppColors.white),
                count: saved ? 'Tersimpan' : 'Simpan',
                label: saved ? 'Hapus dari Wishlist' : 'Simpan ke Wishlist',
                onTap: () => requireLogin(context) ? app.toggleWish(it.id) : null,
              ),
            ],
          ),
        ),
        Positioned(
          left: kMargin,
          right: 84,
          bottom: bar + bottomInset + 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.suggested)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('Disarankan untukmu', style: AppText.smallStrong.copyWith(color: AppColors.white, shadows: _shade)),
                ),
              Row(
                children: [
                  Flexible(
                    child: Tap(
                      onTap: () => push(context, CreatorProfilePage(c: c)),
                      radius: 22,
                      label: 'Profil ${c.name}',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Avatar(c.name, size: 36, tint: c.tint, photo: c.photo, uid: c.id),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                handleOrName(c.id, c.handle, c.name),
                                style: AppText.bodyStrong.copyWith(color: AppColors.white, shadows: _shade),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Akun yang sudah dihapus: tanpa tombol Ikuti.
                  if (!mine && !accountDeleted(c.id)) ...[
                    const SizedBox(width: 10),
                    _Outline(
                      following ? 'Mengikuti' : 'Ikuti',
                      small: true,
                      onTap: () => requireLogin(context) ? app.toggleFollow(c) : null,
                    ),
                  ],
                ],
              ),
              if (it.music != null)
                Tap(
                  onTap: () => _musicInfo(it.music!),
                  radius: 6,
                  label: 'Musik: ${it.music!.title}, oleh ${it.music!.artist}. Ketuk untuk info lagu',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const AppIcon('music_note', size: 16, color: AppColors.white),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            [it.music!.title, if (it.music!.artist.isNotEmpty) it.music!.artist].join(', '),
                            style: AppText.smallStrong.copyWith(color: AppColors.white, shadows: _shade),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(it.title, style: AppText.title.copyWith(color: AppColors.white, shadows: _shade), maxLines: 2, overflow: TextOverflow.ellipsis),
              if (it.desc.isNotEmpty)
                Tap(
                  onTap: () => setState(() => more = !more),
                  radius: 6,
                  label: more ? 'Tutup deskripsi' : 'Baca deskripsi lengkap',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: ConstrainedBox(
                      // Deskripsi panjang digulir di tempat, tidak menutupi seluruh foto.
                      constraints: BoxConstraints(maxHeight: more ? 200 : 44),
                      child: SingleChildScrollView(
                        physics: more ? null : const NeverScrollableScrollPhysics(),
                        child: Text(it.desc, style: white, maxLines: more ? null : 2, overflow: more ? null : TextOverflow.ellipsis),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  if (it.city.isNotEmpty || it.region.isNotEmpty) _Meta('location_on', it.city.isEmpty ? it.region : it.city),
                  if (it.isPaid) _Meta('sell', rp(it.price)),
                  _Meta('schedule', '${it.days} hari'),
                  _Meta('pin_drop', '${it.places} tempat'),
                  if (it.estimate != null && it.estimate! > 0) _Meta('payments', rp(it.estimate!)),
                ],
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Padding(
            padding: EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12 + bottomInset),
            child: Row(
              children: [
                Expanded(child: _Outline('Jadwal dan rute', icon: 'map', onTap: () => openItinerary(context, it))),
                const SizedBox(width: 10),
                Expanded(
                  child: it.isPaid && !app.canOpen(it)
                      ? NgButton('Beli ${rp(it.price)}', icon: 'lock', kind: BtnKind.secondary, expand: true, onPressed: _adopt)
                      : NgButton('Adopt itinerary', icon: 'luggage', kind: BtnKind.secondary, expand: true, onPressed: _adopt),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Gradasi hitam ke transparan.
class _Fade extends StatelessWidget {
  const _Fade({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: top ? Alignment.topCenter : Alignment.bottomCenter,
        end: top ? Alignment.bottomCenter : Alignment.topCenter,
        colors: top ? const [Color(0x8C000000), Color(0x00000000)] : const [Color(0xCC000000), Color(0x80000000), Color(0x00000000)],
      ),
    ),
  );
}

/// Aksi di sisi kanan: ikon besar dengan angka atau label kecil di bawahnya.
class _Side extends StatelessWidget {
  const _Side({required this.icon, required this.count, required this.label, required this.onTap});
  final Widget icon;
  final String count;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(32),
      focusColor: AppColors.white.withValues(alpha: .2),
      child: SizedBox(
        width: 64,
        height: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 12)]),
              child: icon,
            ),
            const SizedBox(height: 2),
            Text(count, style: AppText.smallStrong.copyWith(color: AppColors.white, shadows: _shade), maxLines: 1),
          ],
        ),
      ),
    ),
  );
}

/// Tombol bergaris putih di atas foto atau video.
class _Outline extends StatelessWidget {
  const _Outline(this.label, {required this.onTap, this.icon, this.small = false});
  final String label;
  final VoidCallback onTap;
  final String? icon;
  final bool small;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: const Color(0x33000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        side: const BorderSide(color: AppColors.white),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        focusColor: AppColors.white.withValues(alpha: .2),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: small ? 36 : 48, minWidth: 44),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16),
            child: Row(
              mainAxisSize: small ? MainAxisSize.min : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[AppIcon(icon!, size: 20, color: AppColors.white), const SizedBox(width: 8)],
                Flexible(
                  child: Text(label, style: (small ? AppText.smallStrong : AppText.button).c(AppColors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Meta extends StatelessWidget {
  const _Meta(this.icon, this.text);
  final String icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppIcon(icon, size: 16, color: AppColors.white),
      const SizedBox(width: 4),
      Text(text, style: AppText.small.copyWith(color: AppColors.white, shadows: _shade)),
    ],
  );
}

/// Halaman terakhir setelah postingan habis.
class _End extends StatelessWidget {
  const _End();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon('check_circle', size: 48, color: AppColors.white),
          const SizedBox(height: 12),
          Text('Sudah sampai postingan terakhir', style: AppText.h2.c(AppColors.white), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(
            'Cari itinerary per kota, tema, atau akun creator di tab Cari.',
            style: AppText.body.c(AppColors.white.withValues(alpha: .8)),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          NgButton(
            'Cari itinerary lain',
            kind: BtnKind.secondary,
            onPressed: () => goSearch(context, ''),
          ),
        ],
      ),
    ),
  );
}
