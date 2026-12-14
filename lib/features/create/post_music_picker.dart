import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../service/clip_player.dart';
import '../service/music_api.dart';

/// Panjang bagian lagu yang bisa dipilih untuk postingan (detik).
const postMusicLengths = [15, 30];

String mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

typedef MusicSearch = Future<List<JamendoTrack>> Function(String query);

/// Buka pemilih musik postingan. Mengembalikan musik terpilih, atau null kalau batal.
Future<PostMusic?> pickPostMusic(BuildContext context, {MusicSearch? search}) => Navigator.of(context).push<PostMusic>(
  MaterialPageRoute(fullscreenDialog: true, builder: (_) => PostMusicPickerPage(search: search ?? searchJamendo)),
);

/// Cari lagu Jamendo, dengarkan, pilih bagiannya, lalu pakai.
class PostMusicPickerPage extends StatefulWidget {
  const PostMusicPickerPage({super.key, required this.search});
  final MusicSearch search;

  @override
  State<PostMusicPickerPage> createState() => _PostMusicPickerPageState();
}

class _PostMusicPickerPageState extends State<PostMusicPickerPage> {
  final query = TextEditingController();
  Timer? _debounce;
  List<JamendoTrack> tracks = const [];
  MusicProblem? problem;
  bool loading = true;
  int _request = 0;

  JamendoTrack? picked;
  int start = 0;
  int length = postMusicLengths.first;

  late final ClipPlayer _player = ClipPlayer()
    ..onComplete = () {
      if (mounted) setState(() => playingId = null);
    };
  String? playingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _player.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = ++_request;
    setState(() {
      loading = true;
      problem = null;
    });
    try {
      final got = await widget.search(query.text);
      if (!mounted || id != _request) return;
      setState(() => tracks = got);
    } on MusicProblem catch (e) {
      if (mounted && id == _request) setState(() => problem = e);
    } finally {
      if (mounted && id == _request) setState(() => loading = false);
    }
  }

  void _typed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  int get _length => picked == null ? length : math.min(length, math.max(1, picked!.duration));
  int get _maxStart => picked == null ? 0 : math.max(0, picked!.duration - _length);

  /// Putar [t] dari [from] sampai [to] detik (pratinjau, sekali jalan). Tanpa [to]: seluruh lagu,
  /// dan ketuk lagi untuk berhenti.
  Future<void> _preview(JamendoTrack t, {int from = 0, int? to}) async {
    if (!AppScope.read(context).liveApis) return;
    if (playingId == t.id && to == null) {
      await _player.stop();
      if (mounted) setState(() => playingId = null);
      return;
    }
    setState(() => playingId = t.id);
    try {
      await _player.play(t.audio, start: from, end: to ?? math.max(from + 1, t.duration), loop: false);
    } catch (e) {
      debugPrint('Pratinjau lagu gagal: $e');
      if (mounted) {
        setState(() => playingId = null);
        showNgSnack(context, 'Lagu ini belum bisa diputar. Coba lagu lain.', kind: SnackKind.error);
      }
    }
  }

  void _pick(JamendoTrack t) {
    // Pratinjau lagu yang sama tetap berjalan; pratinjau lagu lain dihentikan.
    final keep = playingId == t.id;
    if (!keep) _player.stop();
    setState(() {
      picked = t;
      if (!keep) playingId = null;
      start = 0;
      length = postMusicLengths.first;
    });
  }

  void _use() {
    final t = picked;
    if (t == null) return;
    _player.stop();
    Navigator.pop(context, t.toMusic(start, start + _length));
  }

  Widget _art(JamendoTrack t, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: SizedBox.square(
      dimension: size,
      child: t.image.isEmpty
          ? const ColoredBox(color: AppColors.sunk, child: Center(child: AppIcon('music_note', color: AppColors.muted)))
          : Image.network(
              t.image,
              fit: BoxFit.cover,
              // Gambar Jamendo kadang lambat: kotak abu-abu selama dimuat, bukan ruang kosong.
              loadingBuilder: (_, child, progress) => progress == null ? child : const ColoredBox(color: AppColors.sunk),
              errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.sunk, child: Center(child: AppIcon('music_note', color: AppColors.muted))),
            ),
    ),
  );

  Widget _row(JamendoTrack t) {
    final live = AppScope.of(context).liveApis;
    final playing = playingId == t.id;
    final chosen = picked?.id == t.id;
    return Tap(
      onTap: () => _pick(t),
      label: '${t.title}, ${t.artist}, ${mmss(t.duration)}. ${chosen ? 'Terpilih' : 'Pilih lagu ini'}',
      child: Container(
        color: chosen ? AppColors.tealPale : null,
        padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 8),
        child: Row(
          children: [
            Stack(
              children: [
                _art(t, 48),
                if (chosen)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: const Color(0x8C0C4A57), borderRadius: BorderRadius.circular(6)),
                      child: const Center(child: AppIcon('check', size: 24, color: AppColors.white)),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text('${t.artist}, ${mmss(t.duration)}', style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            if (live) IconBtn(playing ? 'pause' : 'play_arrow', filled: true, label: playing ? 'Hentikan pratinjau' : 'Dengarkan ${t.title}', onTap: () => _preview(t)),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    if (loading) {
      return const Center(child: Padding(padding: EdgeInsets.all(32), child: SpinIcon(size: 28, color: AppColors.ink)));
    }
    final p = problem;
    if (p != null) {
      return Padding(
        padding: const EdgeInsets.all(kMargin),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(p.message, style: AppText.body.muted, textAlign: TextAlign.center),
            if (!p.notConfigured) ...[const SizedBox(height: 12), NgButton('Coba lagi', kind: BtnKind.secondary, size: BtnSize.md, onPressed: _load)],
          ],
        ),
      );
    }
    if (tracks.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(kMargin),
        child: Text('Tidak ada lagu untuk "${query.text.trim()}". Coba nama artis atau genre lain.', style: AppText.body.muted, textAlign: TextAlign.center),
      );
    }
    // Sebelum lagu dipilih tidak ada bar bawah: lagu terakhir harus bisa digulir sampai di atas navigasi HP.
    return ListView.builder(
      padding: picked == null ? withNavInset(context, EdgeInsets.zero) : EdgeInsets.zero,
      itemCount: tracks.length,
      itemBuilder: (_, i) => _row(tracks[i]),
    );
  }

  /// Panel bagian lagu setelah lagu dipilih.
  Widget _cut(JamendoTrack t) {
    final live = AppScope.of(context).liveApis;
    return Material(
      color: AppColors.surface,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 1, color: AppColors.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _art(t, 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.title, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text(t.artist, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      IconBtn('close', label: 'Batal pilih lagu ini', onTap: () => setState(() => picked = null)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final n in postMusicLengths) ...[
                        NgChip(
                          '$n detik',
                          selected: _length == math.min(n, t.duration),
                          onTap: () => setState(() {
                            length = n;
                            start = start.clamp(0, _maxStart);
                          }),
                        ),
                        const SizedBox(width: 8),
                      ],
                      const Spacer(),
                      Text('${mmss(start)} sampai ${mmss(start + _length)}', style: AppText.body),
                    ],
                  ),
                  Slider(
                    value: start.clamp(0, _maxStart).toDouble(),
                    max: math.max(1, _maxStart).toDouble(),
                    divisions: math.max(1, _maxStart),
                    label: mmss(start),
                    activeColor: AppColors.teal,
                    semanticFormatterCallback: (v) => 'Mulai dari ${mmss(v.round())}',
                    onChanged: _maxStart > 0 ? (v) => setState(() => start = v.round()) : null,
                    onChangeEnd: live ? (_) => _preview(t, from: start, to: start + _length) : null,
                  ),
                  Row(
                    children: [
                      if (live) ...[
                        Expanded(
                          child: NgButton(
                            'Dengarkan',
                            kind: BtnKind.secondary,
                            icon: 'play_arrow',
                            expand: true,
                            onPressed: () => _preview(t, from: start, to: start + _length),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(child: NgButton('Pakai lagu ini', icon: 'music_note', expand: true, onPressed: _use)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = picked;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Musik postingan', back: 'close'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 4),
            child: NgField(controller: query, hint: 'Cari lagu, artis, atau genre', icon: 'search', onChanged: _typed, textInputAction: TextInputAction.search),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 8),
            child: Text(
              'Lagu berlisensi Creative Commons dari Jamendo. Nama artis dan tautan lagunya ikut tampil di postingan.',
              style: AppText.small.muted,
            ),
          ),
          if (query.text.trim().isEmpty && problem == null && !loading)
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 4),
              child: Text('Populer minggu ini', style: AppText.bodyStrong),
            ),
          Expanded(child: _results()),
        ],
      ),
      bottomNavigationBar: t == null ? null : _cut(t),
    );
  }
}
