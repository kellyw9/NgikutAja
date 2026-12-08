import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../widgets/ui.dart';

/// Musik cerita dari YouTube. Lagu diputar lewat pemutar resmi YouTube yang tampil di cerita
/// (aturan YouTube melarang memisahkan suara dari videonya atau memutarnya tersembunyi),
/// hanya bagian yang dipilih: [musicMin] sampai [musicMax] detik.
const musicMin = 5, musicMax = 15;

/// Sisi pemutar paling kecil yang diizinkan YouTube: 200 x 200.
const musicPlayerMin = 200.0;

/// Id video dari link YouTube (youtu.be, watch?v=, shorts, embed, music.youtube.com) atau id 11 karakter.
String? youtubeId(String input) {
  final s = input.trim();
  final plain = RegExp(r'^[A-Za-z0-9_-]{11}$');
  if (plain.hasMatch(s)) return s;
  final uri = Uri.tryParse(s.contains('://') ? s : 'https://$s');
  if (uri == null) return null;
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
  String? id;
  if (host == 'youtu.be') {
    id = uri.pathSegments.isEmpty ? null : uri.pathSegments.first;
  } else if (host == 'youtube.com' || host == 'music.youtube.com' || host == 'youtube-nocookie.com') {
    id = uri.queryParameters['v'];
    final p = uri.pathSegments;
    if (id == null && p.length >= 2 && const ['shorts', 'embed', 'live', 'v'].contains(p.first)) id = p[1];
  }
  return id != null && plain.hasMatch(id) ? id : null;
}

/// Detik awal dari link (`t=75`, `t=1m15s`, `start=75`), atau 0.
int youtubeStart(String input) {
  final uri = Uri.tryParse(input.trim().contains('://') ? input.trim() : 'https://${input.trim()}');
  final t = uri?.queryParameters['t'] ?? uri?.queryParameters['start'];
  if (t == null) return 0;
  final n = int.tryParse(t.replaceAll('s', ''));
  if (n != null) return n;
  final m = RegExp(r'(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?').firstMatch(t);
  if (m == null) return 0;
  int g(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
  return g(1) * 3600 + g(2) * 60 + g(3);
}

/// Judul dan pemilik video dari oEmbed YouTube (tanpa kunci API).
class YoutubeInfo {
  const YoutubeInfo(this.title, this.author);
  final String title;
  final String author;
}

/// Gagal membaca video: [message] siap ditampilkan.
class YoutubeProblem implements Exception {
  const YoutubeProblem(this.message);
  final String message;
}

Future<YoutubeInfo> fetchYoutubeInfo(String id, {http.Client? client}) async {
  final uri = Uri.https('www.youtube.com', '/oembed', {'url': 'https://www.youtube.com/watch?v=$id', 'format': 'json'});
  final c = client ?? http.Client();
  try {
    final r = await c.get(uri).timeout(const Duration(seconds: 10));
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw const YoutubeProblem('Pemilik video ini tidak mengizinkan videonya diputar di aplikasi lain. Pilih video lain.');
    }
    if (r.statusCode != 200) throw const YoutubeProblem('Video tidak ditemukan. Mungkin dihapus atau bersifat pribadi.');
    final m = jsonDecode(r.body) as Map<String, dynamic>;
    return YoutubeInfo('${m['title'] ?? 'Video YouTube'}', '${m['author_name'] ?? ''}');
  } on YoutubeProblem {
    rethrow;
  } catch (_) {
    throw const YoutubeProblem('Video belum bisa diperiksa. Cek koneksi internet lalu coba lagi.');
  } finally {
    if (client == null) c.close();
  }
}

String clock(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Buka pemilih musik. Mengembalikan stiker musik, atau null kalau batal.
Future<StoryItem?> pickMusic(BuildContext context) =>
    Navigator.of(context).push<StoryItem>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const MusicPickerPage()));

/// Tempel link YouTube, dengarkan, lalu potong bagian yang dipakai.
class MusicPickerPage extends StatefulWidget {
  const MusicPickerPage({super.key});

  @override
  State<MusicPickerPage> createState() => _MusicPickerPageState();
}

class _MusicPickerPageState extends State<MusicPickerPage> {
  final link = TextEditingController();
  String? id;
  YoutubeInfo? info;
  String? problem;
  bool checking = false;
  YoutubePlayerController? player;
  Timer? _durationPoll;

  /// Panjang video dalam detik (0 = belum diketahui).
  int duration = 0;
  int start = 0;
  int length = musicMax;

  int get maxStart => math.max(0, duration - length);

  @override
  void dispose() {
    _durationPoll?.cancel();
    player?.close();
    link.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    link.text = text;
    await _check();
  }

  Future<void> _check() async {
    final raw = link.text;
    final found = youtubeId(raw);
    FocusScope.of(context).unfocus();
    if (found == null) {
      setState(() => problem = 'Ini bukan link video YouTube. Contoh: https://youtu.be/abc123XYZ00');
      return;
    }
    final app = AppScope.read(context);
    setState(() {
      checking = true;
      problem = null;
    });
    try {
      // Di tes tidak ada jaringan: judulnya diisi seadanya.
      final got = app.liveApis ? await fetchYoutubeInfo(found) : const YoutubeInfo('Video YouTube', '');
      if (!mounted) return;
      _durationPoll?.cancel();
      player?.close();
      setState(() {
        id = found;
        info = got;
        duration = app.liveApis ? 0 : 180;
        start = youtubeStart(raw);
        player = app.liveApis
            ? YoutubePlayerController.fromVideoId(
                videoId: found,
                params: const YoutubePlayerParams(showFullscreenButton: false, strictRelatedVideos: true, enableCaption: false),
              )
            : null;
      });
      _readDuration();
    } on YoutubeProblem catch (e) {
      if (mounted) setState(() => problem = e.message);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  /// Panjang video baru diketahui setelah pemutar memuatnya.
  void _readDuration() {
    final p = player;
    if (p == null) return;
    var tries = 0;
    _durationPoll = Timer.periodic(const Duration(milliseconds: 500), (t) async {
      tries++;
      final d = (await p.duration).floor();
      if (!mounted || player != p) return t.cancel();
      if (d > 0) {
        t.cancel();
        setState(() {
          duration = d;
          length = math.min(length, math.max(musicMin, d));
          start = start.clamp(0, maxStart);
        });
      } else if (tries > 40) {
        t.cancel();
        setState(() => problem = 'Panjang video belum terbaca. Putar videonya sebentar, lalu pilih bagiannya.');
      }
    });
  }

  void _playPart() => player?.loadVideoById(videoId: id!, startSeconds: start.toDouble(), endSeconds: (start + length).toDouble());

  void _use() {
    final i = info;
    if (id == null || i == null) return;
    Navigator.pop(
      context,
      StoryItem(type: 'music', data: {'id': id, 'title': i.title, 'author': i.author, 'start': start, 'end': start + length}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = id != null && info != null && duration > 0;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Musik dari YouTube', back: 'close'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 24),
        children: [
          Text('Tempel link lagu dari YouTube, lalu pilih bagian yang diputar di ceritamu ($musicMin sampai $musicMax detik).', style: AppText.body.muted),
          const SizedBox(height: 12),
          NgField(
            controller: link,
            hint: 'https://youtu.be/...',
            icon: 'link',
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _check(),
            error: problem,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: NgButton('Tempel', kind: BtnKind.secondary, icon: 'content_copy', expand: true, onPressed: checking ? null : _paste)),
              const SizedBox(width: 10),
              Expanded(child: NgButton('Cari video', icon: 'search', expand: true, loading: checking, onPressed: _check)),
            ],
          ),
          if (id != null && info != null) ...[
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, box) {
                // Pemutar tidak boleh lebih kecil dari 200 x 200.
                final h = math.max(musicPlayerMin, box.maxWidth * 9 / 16);
                final p = player;
                return ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  child: SizedBox(
                    height: h,
                    child: p != null
                        ? YoutubePlayer(controller: p, aspectRatio: box.maxWidth / h)
                        : ColoredBox(color: Colors.black, child: Center(child: AppIcon('music_note', size: 40, color: AppColors.white))),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Text(info!.title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (info!.author.isNotEmpty) Text(info!.author, style: AppText.small.muted),
            const SizedBox(height: 20),
            Text('Panjang bagian', style: AppText.bodyStrong),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final n in const [musicMin, 10, musicMax])
                  NgChip(
                    '$n detik',
                    selected: length == n,
                    onTap: duration > 0 && n > duration
                        ? null
                        : () => setState(() {
                            length = n;
                            start = start.clamp(0, maxStart);
                          }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('Mulai dari', style: AppText.bodyStrong),
                const Spacer(),
                Text(ready ? '${clock(start)} sampai ${clock(start + length)}' : 'Membaca panjang video', style: AppText.body),
              ],
            ),
            Slider(
              value: start.clamp(0, maxStart).toDouble(),
              max: math.max(1, maxStart).toDouble(),
              divisions: math.max(1, maxStart),
              label: clock(start),
              activeColor: AppColors.teal,
              semanticFormatterCallback: (v) => 'Mulai dari ${clock(v.round())}',
              onChanged: ready && maxStart > 0 ? (v) => setState(() => start = v.round()) : null,
              onChangeEnd: ready ? (_) => _playPart() : null,
            ),
            NgButton('Putar bagian ini', kind: BtnKind.secondary, icon: 'play_arrow', expand: true, onPressed: ready && player != null ? _playPart : null),
          ],
        ],
      ),
      bottomNavigationBar: id == null
          ? null
          : BottomBar(
              children: [
                Expanded(child: NgButton('Pakai bagian ini', icon: 'music_note', expand: true, onPressed: ready ? _use : null)),
              ],
            ),
    );
  }
}

/// Sisi pemutar musik di cerita untuk lebar bingkai [w].
double musicSide(double w) => math.max(musicPlayerMin, w * .56);

/// Stiker musik. Di editor (dan di tes): gambar kecil video. Di pemutar cerita: pemutar YouTube
/// resmi yang memutar bagian terpilih, ikut berhenti saat cerita dijeda ([paused]).
class MusicSticker extends StatefulWidget {
  const MusicSticker(this.item, {super.key, required this.w, this.paused, this.onStart});
  final StoryItem item;
  final double w;

  /// Lagu mulai berjalan (pemutar cerita mengulang hitungan waktunya supaya bagian lagu muat).
  final VoidCallback? onStart;

  /// Null = pratinjau (editor), tanpa pemutar.
  final ValueListenable<bool>? paused;

  @override
  State<MusicSticker> createState() => _MusicStickerState();
}

class _MusicStickerState extends State<MusicSticker> {
  YoutubePlayerController? _player;

  StoryItem get it => widget.item;
  int get start => (it.data['start'] as num?)?.toInt() ?? 0;
  int get end => (it.data['end'] as num?)?.toInt() ?? start + musicMax;

  @override
  void initState() {
    super.initState();
    if (widget.paused != null && AppScope.read(context).liveApis) {
      // YouTube tidak mengizinkan pemutar sematan di HP mulai sendiri; penonton menekan tombol
      // putar YouTube sekali. Kalau perangkat mengizinkan, bagian lagunya langsung diputar.
      _player = YoutubePlayerController.fromVideoId(
        videoId: it.str('id'),
        startSeconds: start.toDouble(),
        endSeconds: end.toDouble(),
        params: const YoutubePlayerParams(showFullscreenButton: false, enableCaption: false, strictRelatedVideos: true),
      );
      widget.paused!.addListener(_sync);
      _states = _player!.stream.listen((v) {
        final st = v.playerState;
        if (!_cued && st == PlayerState.cued) {
          _cued = true;
          if (!widget.paused!.value) _player?.loadVideoById(videoId: it.str('id'), startSeconds: start.toDouble(), endSeconds: end.toDouble());
        }
        if (st == PlayerState.playing && !_playing) {
          _playing = true;
          widget.onStart?.call();
          if (mounted) setState(() {});
        }
      });
    }
  }

  StreamSubscription<YoutubePlayerValue>? _states;
  bool _cued = false;
  bool _playing = false;

  void _sync() {
    final p = _player;
    if (p == null || !_playing) return;
    widget.paused!.value ? p.pauseVideo() : p.playVideo();
  }

  @override
  void dispose() {
    widget.paused?.removeListener(_sync);
    _states?.cancel();
    _player?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = musicSide(widget.w);
    final p = _player;
    final media = p != null
        // Tombol putar milik YouTube bisa ditekan langsung di stiker.
        ? YoutubePlayer(
            controller: p,
            aspectRatio: 1,
            // Semua sentuhan di atas pemutar milik YouTube, bukan ketukan pindah cerita.
            gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
          )
        : Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              // hq720 tanpa garis hitam; video lama yang belum punya ukuran itu memakai mqdefault.
              Image.network(
                'https://i.ytimg.com/vi/${it.str('id')}/hq720.jpg',
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Image.network(
                  'https://i.ytimg.com/vi/${it.str('id')}/mqdefault.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const Center(child: VideoBadge(size: 44)),
            ],
          );
    return Semantics(
      label: 'Musik: ${it.str('title')}, ${clock(start)} sampai ${clock(end)}',
      excludeSemantics: true,
      child: Container(
        width: side,
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(12), boxShadow: kFloatShadow),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: side, height: side, child: media),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Row(
                children: [
                  const AppIcon('music_note', size: 20, color: AppColors.primaryStrong),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.str('title'), style: AppText.smallStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          p != null && !_playing
                              ? 'Ketuk tombol putar untuk mendengarkan'
                              : [if (it.str('author').isNotEmpty) it.str('author'), '${clock(start)} sampai ${clock(end)}'].join(', '),
                          style: AppText.small.muted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lama cerita: sepanjang bagian musik kalau ada, selain itu [fallback].
Duration storyLength(Story s, {Duration fallback = const Duration(seconds: 6)}) {
  for (final it in s.items) {
    if (it.type != 'music') continue;
    final a = (it.data['start'] as num?)?.toInt() ?? 0;
    final b = (it.data['end'] as num?)?.toInt() ?? a + musicMax;
    return Duration(seconds: (b - a).clamp(musicMin, musicMax));
  }
  return fallback;
}
