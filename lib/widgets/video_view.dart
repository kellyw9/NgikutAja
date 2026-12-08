import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/colors.dart';
import '../core/icons.dart';
import '../data/app_state.dart';
import 'basics.dart';

/// Video itinerary. Sampul [poster] tampil selama video dimuat, kalau gagal, dan di tes
/// (tanpa API sungguhan). [src]: `vid:<path>` untuk berkas di HP, atau alamat https.
class ItineraryVideo extends StatefulWidget {
  const ItineraryVideo({
    super.key,
    required this.src,
    this.poster,
    this.playing = true,
    this.fit = BoxFit.cover,
    this.progress = false,
    this.muted = false,
    this.onDuration,
  });
  final String src;
  final String? poster;

  /// Diputar (berulang) saat true, dijeda saat false.
  final bool playing;
  final BoxFit fit;

  /// Garis kemajuan tipis di bawah.
  final bool progress;

  /// Tanpa suara (pratinjau di form, feed tanpa suara, atau postingan bermusik). Bisa berubah.
  final bool muted;

  /// Dipanggil sekali setelah durasi video diketahui.
  final ValueChanged<Duration>? onDuration;

  @override
  State<ItineraryVideo> createState() => _ItineraryVideoState();
}

class _ItineraryVideoState extends State<ItineraryVideo> {
  VideoPlayerController? _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (AppScope.read(context).liveApis) _open();
  }

  @override
  void didUpdateWidget(ItineraryVideo old) {
    super.didUpdateWidget(old);
    if (old.src != widget.src) {
      _close();
      _failed = false;
      if (AppScope.read(context).liveApis) _open();
    } else {
      if (old.muted != widget.muted) _c?.setVolume(widget.muted ? 0 : 1);
      _sync();
    }
  }

  Future<void> _open() async {
    final src = widget.src;
    final c = src.startsWith('vid:') ? VideoPlayerController.file(File(src.substring(4))) : VideoPlayerController.networkUrl(Uri.parse(src));
    _c = c;
    try {
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(widget.muted ? 0 : 1);
      if (!mounted || _c != c) return;
      widget.onDuration?.call(c.value.duration);
      setState(() {});
      _sync();
    } catch (e) {
      debugPrint('Video tidak bisa diputar: $e');
      if (mounted && _c == c) setState(() => _failed = true);
    }
  }

  void _sync() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    widget.playing ? c.play() : c.pause();
  }

  void _close() {
    _c?.dispose();
    _c = null;
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized && !_failed;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!ready) Photo(widget.poster, placeholderIcon: 'landscape', fit: widget.fit),
        if (ready)
          ClipRect(
            child: FittedBox(
              fit: widget.fit,
              child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
            ),
          ),
        if (ready && widget.progress)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(
              c,
              allowScrubbing: false,
              padding: EdgeInsets.zero,
              colors: VideoProgressColors(
                playedColor: AppColors.white,
                bufferedColor: AppColors.white.withValues(alpha: .35),
                backgroundColor: AppColors.white.withValues(alpha: .15),
              ),
            ),
          ),
      ],
    );
  }
}

/// Tanda kecil "video" di pojok foto sampul (grid dan feed).
class VideoBadge extends StatelessWidget {
  const VideoBadge({super.key, this.size = 28});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: Color(0x990C4A57), shape: BoxShape.circle),
      child: AppIcon('play_arrow', size: size * .64, filled: true, color: AppColors.white),
    ),
  );
}
