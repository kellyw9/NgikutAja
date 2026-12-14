import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/colors.dart';
import '../core/format.dart';
import '../core/icons.dart';
import '../core/text.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../data/profile_directory.dart' show handleOrName;
import 'basics.dart';
import 'motion.dart';
import 'video_view.dart';

/// Hati suka. Saat berubah menjadi disukai, hati membesar sebentar lalu kembali, sebagai tanda
/// bahwa ketukan diterima. Dengan "kurangi gerakan", hati langsung berganti tanpa animasi.
class HeartIcon extends StatefulWidget {
  const HeartIcon({super.key, required this.on, this.size = 26, this.color = AppColors.ink});
  final bool on;
  final double size;
  final Color color;

  @override
  State<HeartIcon> createState() => _HeartIconState();
}

class _HeartIconState extends State<HeartIcon> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween<double>(begin: 1, end: 1.32).chain(CurveTween(curve: Curves.easeOut)), weight: 40),
    TweenSequenceItem(tween: Tween<double>(begin: 1.32, end: .94).chain(CurveTween(curve: Curves.easeInOut)), weight: 30),
    TweenSequenceItem(tween: Tween<double>(begin: .94, end: 1), weight: 30),
  ]).animate(_c);

  @override
  void didUpdateWidget(HeartIcon old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on && !reduceMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
    scale: _scale,
    child: AppIcon('favorite', size: widget.size, filled: widget.on, color: widget.on ? AppColors.negative : widget.color),
  );
}

/// Ikon aksi dengan angka di sampingnya, tanpa bingkai (baris aksi di bawah foto).
class ActionIcon extends StatelessWidget {
  const ActionIcon({super.key, required this.icon, required this.label, required this.onTap, this.count});
  final Widget icon;
  final String label;
  final VoidCallback? onTap;
  final String? count;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      focusColor: AppColors.teal.withValues(alpha: .18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                if (count != null) ...[const SizedBox(width: 6), Text(count!, style: AppText.bodyStrong)],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Tombol suka itinerary dengan jumlahnya. Tamu diarahkan ke login lewat [onGuest].
class LikeButton extends StatelessWidget {
  const LikeButton(this.it, {super.key, required this.onGuest});
  final Itinerary it;
  final VoidCallback onGuest;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final on = app.loggedIn && app.liked.contains(it.id);
    return ActionIcon(
      icon: HeartIcon(on: on),
      count: compactCount(it.likes),
      label: on ? 'Batal suka, ${it.likes} suka' : 'Suka, ${it.likes} suka',
      onTap: () {
        if (!app.loggedIn) return onGuest();
        if (!on) HapticFeedback.lightImpact();
        app.toggleLike(it);
      },
    );
  }
}

/// Ketuk dua kali di foto untuk menyukai: hati besar muncul di tengah lalu memudar.
/// Ketuk dua kali tidak pernah membatalkan suka.
class DoubleTapLike extends StatefulWidget {
  const DoubleTapLike({super.key, required this.child, required this.onLike});
  final Widget child;

  /// Dipanggil setiap ketuk dua kali. Kembalikan false kalau suka belum bisa diberikan (tamu).
  final bool Function() onLike;

  @override
  State<DoubleTapLike> createState() => _DoubleTapLikeState();
}

class _DoubleTapLikeState extends State<DoubleTapLike> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 760));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _double() {
    if (!widget.onLike()) return;
    HapticFeedback.lightImpact();
    if (!reduceMotion(context)) _c.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTap: _double,
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) {
                final t = _c.value;
                if (t == 0 || t == 1) return const SizedBox.shrink();
                // Membesar dengan pantulan di 35% pertama, diam sebentar, lalu memudar.
                final grow = Curves.easeOutBack.transform((t / .35).clamp(0, 1));
                final fade = t < .65 ? 1.0 : 1 - (t - .65) / .35;
                return Center(
                  child: Opacity(
                    opacity: fade.clamp(0, 1),
                    child: Transform.scale(
                      scale: .4 + .6 * grow,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Color(0x400C4A57), blurRadius: 24)],
                        ),
                        child: AppIcon('favorite', size: 96, filled: true, color: AppColors.white),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}

/// Lingkaran foto dengan cincin teal dan nama di bawahnya (deretan kota di Explore).
class StoryCircle extends StatelessWidget {
  const StoryCircle({super.key, required this.label, required this.onTap, this.photo, this.icon, this.semantic});
  final String label;
  final VoidCallback onTap;
  final String? photo;

  /// Ikon pengganti foto (misalnya "Semua kota").
  final String? icon;
  final String? semantic;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    radius: 8,
    label: semantic ?? label,
    child: SizedBox(
      width: 76,
      child: Column(
        children: [
          Container(
            width: 70,
            height: 70,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: photo != null ? AppColors.teal : AppColors.rule, width: 2),
            ),
            child: ClipOval(
              child: photo != null
                  ? Photo(photo, width: 60, height: 60)
                  : Container(color: AppColors.sunk, alignment: Alignment.center, child: AppIcon(icon ?? 'explore', color: AppColors.ink)),
            ),
          ),
          const SizedBox(height: 6),
          Text(label, style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

/// Gradasi tinta di bawah foto, supaya teks putih di atasnya tetap terbaca (kontras minimal 4,5:1).
class _BottomScrim extends StatelessWidget {
  const _BottomScrim({required this.radius, this.height = 84});
  final double radius;
  final double height;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    height: height,
    child: ClipRRect(
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
      child: const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, .35, 1],
            colors: [Color(0x000C4A57), Color(0x8C0C4A57), Color(0xD90C4A57)],
          ),
        ),
      ),
    ),
  );
}

const _onPhoto = [Shadow(color: Color(0x660C4A57), blurRadius: 4)];

/// Kartu itinerary di grid dua kolom: foto tegak dengan kota dan jumlah suka di atas foto,
/// lalu judul dan creator di bawahnya.
class ItineraryTile extends StatelessWidget {
  const ItineraryTile(this.it, {super.key, required this.onTap});
  final Itinerary it;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final white = AppText.smallStrong.copyWith(color: AppColors.white, shadows: _onPhoto);
    // Akun creator yang sudah dihapus: namanya, bukan username lama.
    final by = handleOrName(it.creator.id, it.creator.handle, it.creator.name);
    return Tap(
      onTap: onTap,
      radius: AppRadius.card,
      label: '${it.title}, ${it.city}, ${it.days} hari, ${it.likes} suka, oleh $by${it.hasVideo ? ', ada video' : ''}',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 3 / 4,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Photo(it.cover, radius: AppRadius.card, placeholderIcon: 'landscape'),
                  const _BottomScrim(radius: AppRadius.card),
                  if (it.hasVideo) const Positioned(top: 8, right: 8, child: VideoBadge()),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: Row(
                      children: [
                        const AppIcon('location_on', size: 14, color: AppColors.white),
                        const SizedBox(width: 2),
                        Expanded(child: Text(it.city.isEmpty ? '${it.days} hari' : it.city, style: white, maxLines: 1, overflow: TextOverflow.ellipsis)),
                        const SizedBox(width: 6),
                        const AppIcon('favorite', size: 14, color: AppColors.white, filled: true),
                        const SizedBox(width: 3),
                        Text(compactCount(it.likes), style: white),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(it.title.isEmpty ? 'Tanpa judul' : it.title, style: AppText.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Row(
              children: [
                Avatar(it.creator.name, size: 20, tint: it.creator.tint, photo: it.creator.photo, uid: it.creator.id),
                const SizedBox(width: 6),
                Expanded(child: Text(by, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (it.rating != null) ...[
                  const SizedBox(width: 6),
                  const AppIcon('star', size: 14, filled: true),
                  const SizedBox(width: 2),
                  Text(decimal(it.rating!), style: AppText.smallStrong),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Grid dua kolom [ItineraryTile] (feed Explore).
class TileGrid extends StatelessWidget {
  const TileGrid(this.items, {super.key, required this.onTap});
  final List<Itinerary> items;
  final void Function(Itinerary) onTap;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var r = 0; r < (items.length + 1) ~/ 2; r++) ...[
        if (r > 0) const SizedBox(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: ItineraryTile(items[r * 2], onTap: () => onTap(items[r * 2]))),
            const SizedBox(width: 12),
            Expanded(child: r * 2 + 1 < items.length ? ItineraryTile(items[r * 2 + 1], onTap: () => onTap(items[r * 2 + 1])) : const SizedBox()),
          ],
        ),
      ],
    ],
  );
}

/// Kerangka grid dua kolom selama feed dimuat.
class TileGridSkeleton extends StatelessWidget {
  const TileGridSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget tile() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: DecoratedBox(decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(AppRadius.card))),
        ),
        const SizedBox(height: 8),
        Container(height: 14, width: 120, color: AppColors.sunk),
        const SizedBox(height: 6),
        Container(height: 12, width: 80, color: AppColors.sunk),
      ],
    );
    return Semantics(
      label: 'Memuat feed',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: tile()), const SizedBox(width: 12), Expanded(child: tile())],
      ),
    );
  }
}

/// Grid tiga kolom foto tegak dengan judul di atas foto (profil). Rapat seperti album.
class ProfileGrid extends StatelessWidget {
  const ProfileGrid(this.items, {super.key, required this.onTap});
  final List<Itinerary> items;
  final void Function(Itinerary) onTap;

  @override
  Widget build(BuildContext context) {
    Widget cell(Itinerary it) => Tap(
      onTap: () => onTap(it),
      label: '${it.title}, ${it.days} hari${it.hasVideo ? ', ada video' : ''}',
      child: ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: 3 / 4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Photo(it.cover, placeholderIcon: 'landscape'),
              const _BottomScrim(radius: 0, height: 64),
              if (it.hasVideo) const Positioned(top: 6, right: 6, child: VideoBadge(size: 24)),
              Positioned(
                left: 6,
                right: 6,
                bottom: 6,
                child: Text(
                  it.title.isEmpty ? 'Tanpa judul' : it.title,
                  style: AppText.smallStrong.copyWith(color: AppColors.white, shadows: _onPhoto),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Column(
      children: [
        for (var r = 0; r < (items.length + 2) ~/ 3; r++) ...[
          if (r > 0) const SizedBox(height: 2),
          Row(
            children: [
              for (var c = 0; c < 3; c++) ...[
                if (c > 0) const SizedBox(width: 2),
                Expanded(child: r * 3 + c < items.length ? cell(items[r * 3 + c]) : const SizedBox()),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// Avatar dengan titik hijau di kanan bawah saat teman sedang online.
class OnlineAvatar extends StatelessWidget {
  const OnlineAvatar(this.name, {super.key, this.size = 40, this.tint = 0, this.online = false, this.uid});
  final String name;
  final double size;
  final int tint;
  final bool online;

  /// Akun pemilik avatar, untuk foto profilnya (lihat [Avatar.uid]).
  final String? uid;

  @override
  Widget build(BuildContext context) {
    final dot = size >= 48 ? 14.0 : 12.0;
    return Semantics(
      label: online ? '$name, online' : name,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Avatar(name, size: size, tint: tint, uid: uid),
              if (online)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: dot,
                    height: dot,
                    decoration: BoxDecoration(
                      color: AppColors.online,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.ground, width: 2),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
