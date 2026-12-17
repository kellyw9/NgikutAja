import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/ui.dart';
import '../explore/explore_page.dart' show goSearch;
import '../explore/itinerary_detail_page.dart';
import '../friends/friends_pages.dart' show openChat;
import 'story_items.dart';
import 'story_music.dart';

/// Tambah cerita: dari kamera, galeri, atau teks saja di atas latar warna.
Future<void> addStory(BuildContext context) async {
  if (!requireLogin(context)) return;
  final app = AppScope.read(context);
  final choice = await showNgSheet<String>(
    context,
    title: 'Tambah ke cerita',
    builder: (ctx) => Column(
      children: [
        ListRow(icon: 'photo_camera', title: 'Ambil dengan kamera', trailing: null, padH: 0, onTap: () => Navigator.pop(ctx, 'camera')),
        const NgDivider(inset: 36, color: AppColors.line),
        ListRow(icon: 'photo_library', title: 'Pilih dari galeri foto', trailing: null, padH: 0, onTap: () => Navigator.pop(ctx, 'gallery')),
        const NgDivider(inset: 36, color: AppColors.line),
        ListRow(icon: 'palette', title: 'Teks saja', sub: 'Tulisan dan stiker di atas latar warna', trailing: null, padH: 0, onTap: () => Navigator.pop(ctx, 'text')),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  String? key;
  if (choice != 'text') {
    if (app.uid != null && app.onUploadMedia == null) {
      showNgSnack(context, 'Foto cerita belum bisa diunggah: server foto belum diatur.', kind: SnackKind.error);
      return;
    }
    try {
      key = await pickPhoto(choice == 'camera' ? PhotoSource.camera : PhotoSource.gallery);
    } catch (_) {
      if (context.mounted) showNgSnack(context, 'Kamera atau galeri tidak bisa dibuka.', kind: SnackKind.error);
      return;
    }
    if (key == null) return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => StoryEditorPage(photoKey: key)));
}

/// Deretan cerita di atas Explore: "Cerita Anda" lalu teman dan akun yang diikuti.
/// Cincin teal = ada cerita yang belum dilihat; hijau = Teman Dekat; abu-abu = sudah dilihat semua.
class StoryRow extends StatelessWidget {
  const StoryRow({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final groups = app.storyGroups();
    final mine = groups.where((g) => g.first.uid == app.me.id).firstOrNull;
    final others = groups.where((g) => g.first.uid != app.me.id).toList();
    if (!app.loggedIn && others.isEmpty) return const SizedBox.shrink();
    void open(int i) => Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => StoryViewerPage(groups: groups, start: i)));
    Color ring(List<Story> g) {
      if (app.allStoriesSeen(g)) return AppColors.rule;
      return g.any((s) => s.closeFriends && !app.seenStories.contains(s.id)) ? AppColors.online : AppColors.teal;
    }

    return SizedBox(
      height: 104,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          if (app.loggedIn)
            _StoryBubble(
              label: 'Cerita Anda',
              semantic: mine == null ? 'Tambah cerita' : 'Lihat ceritamu, ${mine.length} cerita',
              story: mine?.last,
              name: app.me.name,
              tint: app.me.tint,
              uid: app.me.id,
              ring: mine == null ? null : ring(mine),
              onTap: () => mine == null ? addStory(context) : open(groups.indexOf(mine)),
              onAdd: () => addStory(context),
            ),
          for (final g in others)
            _StoryBubble(
              label: g.first.name.split(' ').first,
              semantic: 'Cerita ${g.first.name}${app.allStoriesSeen(g) ? '' : ', belum dilihat'}',
              story: g.last,
              name: g.first.name,
              tint: g.first.tint,
              uid: g.first.id,
              ring: ring(g),
              onTap: () => open(groups.indexOf(g)),
            ),
        ],
      ),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({required this.label, required this.semantic, required this.name, required this.tint, required this.uid, required this.onTap, this.story, this.ring, this.onAdd});
  final String label;
  final String semantic;
  final String name;
  final int tint;
  final String uid;
  final Story? story;
  final Color? ring;
  final VoidCallback onTap;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final s = story;
    final Widget inner = s == null
    ? Avatar(name, size: 60, tint: tint, uid: uid)
    : (s.photo.isNotEmpty ? Photo(s.photo, width: 60, height: 60) : Container(color: Color(s.background ?? storyBackgrounds.first)));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tap(
        onTap: onTap,
        radius: 8,
        label: semantic,
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              const SizedBox(height: 4),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 70,
                    height: 70,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring ?? Colors.transparent, width: 2.5)),
                    child: ClipOval(child: SizedBox.square(dimension: 60, child: inner)),
                  ),
                  if (onAdd != null)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Semantics(
                        button: true,
                        label: 'Tambah cerita',
                        child: GestureDetector(
                          onTap: onAdd,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(color: AppColors.ink, shape: BoxShape.circle, border: Border.all(color: AppColors.ground, width: 2)),
                            child: const AppIcon('add', size: 16, color: AppColors.white),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              ExcludeSemantics(child: Text(label, style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bingkai cerita 9:16 sebesar mungkin di ruang yang ada.
Widget _frame(BoxConstraints c, Widget Function(double w, double h) child) {
  final w = math.min(c.maxWidth, c.maxHeight * storyAspect);
  final h = w / storyAspect;
  return Center(
    child: SizedBox(
      width: w,
      height: h,
      child: ClipRRect(borderRadius: BorderRadius.circular(14), child: child(w, h)),
    ),
  );
}

/// Latar cerita: foto, atau warna untuk cerita teks.
Widget _background(Story? s, {String? photoKey, int? color}) {
  final photo = s?.photo ?? photoKey ?? '';
  if (photo.isNotEmpty) return Photo(photo, semantic: 'Foto cerita');
  return Container(color: Color(s?.background ?? color ?? storyBackgrounds.first));
}

/// Hiasan di posisinya: titik tengah di (x, y) bingkai, lalu diputar dan diperbesar.
Widget _place(StoryItem it, double w, double h, Widget child) => Positioned(
  left: it.x * w,
  top: it.y * h,
  child: FractionalTranslation(
    translation: const Offset(-.5, -.5),
    child: Transform.rotate(angle: it.rotation, child: Transform.scale(scale: it.scale, child: child)),
  ),
);

/// Editor cerita: teks (Aa), stiker, sebut teman, warna latar; geser, cubit untuk memperbesar atau
/// memutar, seret ke tempat sampah untuk membuang. Lalu bagikan ke Cerita Anda atau Teman Dekat.
class StoryEditorPage extends StatefulWidget {
  const StoryEditorPage({super.key, this.photoKey});
  final String? photoKey;

  @override
  State<StoryEditorPage> createState() => _StoryEditorPageState();
}

class _StoryEditorPageState extends State<StoryEditorPage> {
  final items = <StoryItem>[];
  final caption = TextEditingController();
  final editText = TextEditingController();
  int bg = storyBackgrounds.first;
  StoryItem? editing;
  bool editingNew = false;
  int editColor = storyTextColors.first;
  bool editBg = false;
  StoryItem? dragging;
  bool overTrash = false;
  String? busy;
  double _startScale = 1, _startRot = 0;

  @override
  void dispose() {
    caption.dispose();
    editText.dispose();
    super.dispose();
  }

  void _editText([StoryItem? it]) {
    setState(() {
      editingNew = it == null;
      editing = it ?? StoryItem(type: 'text', y: _nextY);
      editText.text = it?.str('text') ?? '';
      editColor = (it?.data['color'] as num?)?.toInt() ?? storyTextColors.first;
      editBg = it?.data['bg'] == true;
    });
  }

  void _finishText() {
    final it = editing;
    if (it == null) return;
    final t = editText.text.trim();
    setState(() {
      if (t.isEmpty) {
        items.remove(it);
      } else {
        it.data
          ..['text'] = t
          ..['color'] = editColor
          ..['bg'] = editBg;
        if (editingNew) items.add(it);
      }
      editing = null;
    });
  }

  /// Hiasan baru bergiliran di tengah, bawah, atas, lalu paling bawah, supaya tidak saling menutupi.
  double get _nextY => const [.45, .66, .26, .8][items.length % 4];

  Future<void> _sticker() async {
    final it = await pickSticker(context);
    if (it != null && mounted) _add(it);
  }

  /// Pasang hiasan baru. Satu cerita hanya punya satu lagu: lagu baru menggantikan yang lama.
  void _add(StoryItem it) => setState(() {
    if (it.type == 'music') {
      items.removeWhere((x) => x.type == 'music');
      it.y = .3;
    } else {
      it.y = _nextY;
    }
    items.add(it);
  });

  Future<void> _music() async {
    final it = await pickMusic(context);
    if (it != null && mounted) _add(it);
  }

  Future<void> _share(String audience) async {
    final app = AppScope.read(context);
    if (widget.photoKey == null && items.isEmpty) {
      showNgSnack(context, 'Tambahkan teks atau stiker dulu.');
      return;
    }
    setState(() => busy = audience);
    try {
      await app.postStory(
        photoKey: widget.photoKey,
        background: widget.photoKey == null ? bg : null,
        caption: caption.text,
        items: items,
        audience: audience,
      );
      if (!mounted) return;
      Navigator.pop(context);
      showNgSnack(
        context,
        audience == 'friends' ? 'Dibagikan ke Teman Dekat selama 24 jam.' : 'Cerita dibagikan. Teman dan pengikutmu bisa melihatnya selama 24 jam.',
        kind: SnackKind.success,
      );
    } catch (e) {
      debugPrint('Cerita gagal dibagikan: $e');
      if (!mounted) return;
      setState(() => busy = null);
      showNgSnack(context, 'Cerita belum bisa dibagikan. Cek koneksi lalu coba lagi.', kind: SnackKind.error);
    }
  }

  Widget _tool(String label, VoidCallback onTap, {String? icon, String? text}) => Semantics(
    button: true,
    label: label,
    child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 44,
        height: 44,
        margin: const EdgeInsets.only(bottom: 8),
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
        child: ExcludeSemantics(
          child: text != null ? Text(text, style: AppText.bodyStrong.copyWith(color: AppColors.white, fontSize: 17)) : AppIcon(icon!, size: 22, color: AppColors.white),
        ),
      ),
    ),
  );

  Widget _movable(StoryItem it, double w, double h) => _place(
    it,
    w,
    h,
    GestureDetector(
      onTap: it.type == 'text' ? () => _editText(it) : null,
      onScaleStart: (_) {
        _startScale = it.scale;
        _startRot = it.rotation;
        setState(() => dragging = it);
      },
      onScaleUpdate: (d) => setState(() {
        it
          ..x = (it.x + d.focalPointDelta.dx / w).clamp(0.0, 1.0)
          ..y = (it.y + d.focalPointDelta.dy / h).clamp(0.0, 1.0);
        // Stiker musik boleh diperbesar atau diperkecil tapi tetap tegak (pemutar YouTube tidak diputar).
        if (it.type == 'music') {
          it.scale = (_startScale * d.scale).clamp(.6, 1.6);
        } else {
          it
            ..scale = (_startScale * d.scale).clamp(.4, 4.0)
            ..rotation = _startRot + d.rotation;
        }
        overTrash = it.y > .85 && (it.x - .5).abs() < .16;
      }),
      onScaleEnd: (_) => setState(() {
        if (overTrash) items.remove(it);
        dragging = null;
        overTrash = false;
      }),
      child: StoryItemView(it, w: w),
    ),
  );

  /// Keluar dari editor yang sudah berisi: tanya dulu supaya cerita tidak terbuang tanpa sengaja.
  Future<void> _leave() async {
    if (editing != null) return setState(() => editing = null);
    final ok = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Buang cerita ini?',
      body: 'Foto, teks, dan stiker yang sudah dipasang akan hilang.',
      actions: const [
        DialogAction('Lanjut menyunting', kind: BtnKind.secondary, value: false),
        DialogAction('Buang', kind: BtnKind.dangerText, value: true),
      ],
    );
    if (ok == true && mounted) Navigator.pop(context);
  }

  bool get _dirty => widget.photoKey != null || items.isNotEmpty || caption.text.isNotEmpty;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty && editing == null && busy == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && busy == null) _leave();
    },
    child: AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: LayoutBuilder(
                  builder: (_, c) => _frame(
                    c,
                    (w, h) => Stack(
                      children: [
                        Positioned.fill(child: _background(null, photoKey: widget.photoKey, color: bg)),
                        for (final it in items)
                          if (it != editing) _movable(it, w, h),
                        // Bilah alat disembunyikan selama menyunting teks, supaya tidak bertumpuk dengan Batal dan Selesai.
                        if (editing == null) Positioned(left: 4, top: 4, child: _tool('Batal', () => _dirty ? _leave() : Navigator.pop(context), icon: 'close')),
                        if (editing == null)
                        Positioned(
                          right: 4,
                          top: 4,
                          child: Column(
                            children: [
                              _tool('Tambah teks', () => _editText(), text: 'Aa'),
                              _tool('Stiker', _sticker, icon: 'add_reaction'),
                              _tool('Sebut teman', () async {
                                final it = await configureSticker(context, 'mention');
                                if (it != null && mounted) _add(it);
                              }, icon: 'alternate_email'),
                              _tool('Musik dari YouTube', _music, icon: 'music_note'),
                              if (widget.photoKey == null)
                                _tool('Ganti warna latar', () => setState(() => bg = storyBackgrounds[(storyBackgrounds.indexOf(bg) + 1) % storyBackgrounds.length]), icon: 'palette'),
                            ],
                          ),
                        ),
                        if (items.isEmpty && widget.photoKey == null && editing == null)
                          Center(
                            child: Text('Ketuk Aa untuk menulis', style: AppText.h2.copyWith(color: Colors.white70)),
                          ),
                        if (dragging != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                width: overTrash ? 64 : 52,
                                height: overTrash ? 64 : 52,
                                decoration: BoxDecoration(shape: BoxShape.circle, color: overTrash ? AppColors.negative : const Color(0x66000000), border: Border.all(color: AppColors.white, width: 2)),
                                child: const AppIcon('delete', color: AppColors.white),
                              ),
                            ),
                          ),
                        if (editing != null) _textOverlay(w),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.viewInsetsOf(context).bottom * (editing == null ? 1 : 0)),
              child: Column(
                children: [
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white38)),
                    alignment: Alignment.centerLeft,
                    child: TextField(
                      controller: caption,
                      maxLength: 200,
                      style: AppText.body.copyWith(color: AppColors.white),
                      decoration: InputDecoration.collapsed(hintText: 'Tambahkan keterangan...', hintStyle: AppText.body.copyWith(color: Colors.white60)).copyWith(counterText: ''),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _shareButton('Cerita Anda', 'all', AppColors.white)),
                      const SizedBox(width: 8),
                      Expanded(child: _shareButton('Teman Dekat', 'friends', AppColors.online)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    ),
  );

  Widget _shareButton(String label, String audience, Color dot) => Semantics(
    button: true,
    label: audience == 'friends' ? 'Bagikan ke Teman Dekat, hanya teman' : 'Bagikan ke Cerita Anda, teman dan pengikut',
    child: Material(
      color: const Color(0xFF1F2A2C),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: busy == null ? () => _share(audience) : null,
        child: SizedBox(
          height: 48,
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy == audience)
                  const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white))
                else
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: audience == 'friends' ? dot : null, border: Border.all(color: dot, width: 2)),
                    child: audience == 'friends' ? const AppIcon('star', size: 13, filled: true, color: AppColors.white) : null,
                  ),
                const SizedBox(width: 8),
                Text(label, style: AppText.bodyStrong.copyWith(color: AppColors.white)),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// Penyunting teks di atas bingkai: tulisan di tengah, warna dan latar teks di atas.
  Widget _textOverlay(double w) => Positioned.fill(
    child: Container(
      color: const Color(0x99000000),
      child: Column(
        children: [
          Row(
            children: [
              TextButton(
                onPressed: () => setState(() {
                  if (editingNew) items.remove(editing);
                  editing = null;
                }),
                child: Text('Batal', style: AppText.bodyStrong.copyWith(color: AppColors.white)),
              ),
              const Spacer(),
              Semantics(
                button: true,
                selected: editBg,
                label: 'Latar teks',
                child: InkWell(
                  onTap: () => setState(() => editBg = !editBg),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: editBg ? AppColors.white : null,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.white),
                      ),
                      child: Text('A', style: AppText.bodyStrong.copyWith(color: editBg ? AppColors.ink : AppColors.white)),
                    ),
                  ),
                ),
              ),
              TextButton(onPressed: _finishText, child: Text('Selesai', style: AppText.bodyStrong.copyWith(color: AppColors.white))),
            ],
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final c in storyTextColors)
                  Semantics(
                    button: true,
                    selected: c == editColor,
                    label: 'Warna teks',
                    child: InkWell(
                      onTap: () => setState(() => editColor = c),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 44,
                        alignment: Alignment.center,
                        child: Container(
                          width: c == editColor ? 30 : 24,
                          height: c == editColor ? 30 : 24,
                          decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: AppColors.white, width: 2)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: editBg ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4) : EdgeInsets.zero,
                  decoration: editBg ? BoxDecoration(color: Color(editColor), borderRadius: BorderRadius.circular(8)) : null,
                  child: TextField(
                    controller: editText,
                    autofocus: true,
                    maxLines: null,
                    maxLength: 150,
                    textAlign: TextAlign.center,
                    style: AppText.h1.copyWith(
                      fontSize: w * .075,
                      color: editBg ? (Color(editColor).computeLuminance() > .5 ? AppColors.ink : AppColors.white) : Color(editColor),
                    ),
                    decoration: InputDecoration.collapsed(hintText: 'Ketik sesuatu', hintStyle: AppText.h2.copyWith(color: Colors.white54)).copyWith(counterText: ''),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Pemutar cerita layar penuh: garis kemajuan per cerita, ketuk kanan untuk berikutnya, kiri untuk
/// sebelumnya, tahan untuk jeda, geser ke bawah untuk menutup. Stiker interaktif bisa dipakai penonton;
/// pemilik melihat siapa saja yang melihat dan tanggapannya.
class StoryViewerPage extends StatefulWidget {
  const StoryViewerPage({super.key, required this.groups, required this.start});
  final List<List<Story>> groups;
  final int start;

  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage> with SingleTickerProviderStateMixin {
  static const show = Duration(seconds: 6);
  late int g = widget.start;
  int i = 0;
  late final AnimationController _c = AnimationController(vsync: this, duration: show)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  final reply = TextEditingController();
  final focus = FocusNode();

  /// True selama cerita dijeda; stiker musik ikut berhenti.
  final _halted = ValueNotifier<bool>(false);

  void _stop() {
    _c.stop();
    _halted.value = true;
  }

  void _go() {
    _c.forward();
    _halted.value = false;
  }
  void Function()? _unwatch;

  List<Story> get group => widget.groups[g];
  Story get story => group[i];

  @override
  void initState() {
    super.initState();
    focus.addListener(() => focus.hasFocus ? _stop() : _go());
    _play();
  }

  @override
  void dispose() {
    _unwatch?.call();
    _c.dispose();
    _halted.dispose();
    reply.dispose();
    focus.dispose();
    super.dispose();
  }

  void _play() {
    final app = AppScope.read(context);
    _unwatch?.call();
    _unwatch = app.onWatchStory?.call(story);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) app.markStorySeen(story);
    });
    // Cerita bermusik berjalan sepanjang bagian lagunya (5 sampai 15 detik).
    _c.duration = storyLength(story, fallback: show);
    _halted.value = false;
    _c.forward(from: 0);
  }

  void _next() {
    if (i + 1 < group.length) {
      setState(() => i++);
    } else if (g + 1 < widget.groups.length) {
      setState(() {
        g++;
        i = 0;
      });
    } else {
      Navigator.maybePop(context);
      return;
    }
    _play();
  }

  void _prev() {
    if (i > 0) {
      setState(() => i--);
    } else if (g > 0) {
      setState(() {
        g--;
        i = widget.groups[g].length - 1;
      });
    }
    _play();
  }

  /// Jeda selama [run] (lembar atau dialog), lalu lanjut.
  Future<T?> _paused<T>(Future<T?> Function() run) async {
    _stop();
    final r = await run();
    if (mounted) _go();
    return r;
  }

  void _send(AppState app, Person to, String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    app.sendMessage(to, t, reply: ChatReply(id: story.id, from: story.uid, text: story.text.isEmpty ? 'Cerita' : 'Cerita: ${story.text}'));
    reply.clear();
    focus.unfocus();
    showNgSnack(context, 'Terkirim ke ${to.name}.');
  }

  Future<void> _answer(AppState app, StoryItem q) async {
    final c = TextEditingController();
    final text = await _paused(
      () => showNgSheet<String>(
        context,
        title: q.str('prompt'),
        dispose: [c],
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            NgField(controller: c, hint: 'Tulis jawaban', autofocus: true),
            const SizedBox(height: 4),
            Text('Hanya ${story.name.split(' ').first} yang bisa melihat jawabanmu.', style: AppText.small.muted),
            const SizedBox(height: 12),
            NgButton('Kirim jawaban', expand: true, onPressed: () => Navigator.pop(ctx, c.text)),
          ],
        ),
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    app.answerStory(story, text);
    showNgSnack(context, 'Jawaban terkirim.', kind: SnackKind.success);
  }

  void _open(AppState app, StoryItem it) {
    switch (it.type) {
      case 'itinerary':
        final found = app.itineraries.where((x) => x.id == it.str('id')).firstOrNull;
        if (found == null) return showNgSnack(context, 'Itinerary ini sudah tidak tersedia.');
        _paused(() async => openItinerary(context, found));
      case 'location':
        Navigator.pop(context);
        goSearch(context, it.str('place'));
      case 'hashtag':
        Navigator.pop(context);
        goSearch(context, it.str('tag').replaceFirst('#', ''), mode: 'Itinerary');
      case 'mention':
        final p = app.friends.where((x) => x.id == it.str('uid')).firstOrNull;
        if (p != null) _paused(() async => openChat(context, p));
    }
  }

  Future<void> _insights(AppState app) => _paused(
    () => showNgSheet<void>(
      context,
      title: 'Tanggapan cerita',
      scroll: true,
      builder: (ctx) {
        final viewers = app.storyViewers[story.id] ?? const [];
        final answers = app.storyAnswers[story.id] ?? const [];
        final votes = app.storyVotes[story.id] ?? const [];
        final poll = story.items.where((x) => x.type == 'poll').firstOrNull;
        final slider = story.items.where((x) => x.type == 'slider').firstOrNull;
        final sliderValues = votes.map((v) => v.slider).whereType<double>().toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Dilihat oleh ${viewers.length} orang', style: AppText.title),
            const SizedBox(height: 6),
            if (viewers.isEmpty) Text('Belum ada yang melihat.', style: AppText.body.muted),
            for (final (name, at) in viewers)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Avatar(name, size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text(name, style: AppText.body)),
                    Text(timeAgo(at, DateTime.now()), style: AppText.small.muted),
                  ],
                ),
              ),
            if (poll != null) ...[
              const SizedBox(height: 16),
              Text('Polling: ${poll.str('question')}', style: AppText.title),
              for (final (k, o) in [for (final o in (poll.data['options'] as List?) ?? const []) '$o'].indexed)
                Text('$o: ${votes.where((v) => v.poll == k).length} suara', style: AppText.body),
            ],
            if (slider != null) ...[
              const SizedBox(height: 16),
              Text('Slider: ${slider.str('question')}', style: AppText.title),
              Text(
                sliderValues.isEmpty
                    ? 'Belum ada yang menggeser.'
                    : 'Rata-rata ${(sliderValues.reduce((a, b) => a + b) / sliderValues.length * 100).round()} persen dari ${sliderValues.length} orang',
                style: AppText.body,
              ),
            ],
            if (story.items.any((x) => x.type == 'question')) ...[
              const SizedBox(height: 16),
              Text('Jawaban (${answers.length})', style: AppText.title),
              if (answers.isEmpty) Text('Belum ada jawaban.', style: AppText.body.muted),
              for (final (name, text) in answers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text.rich(TextSpan(children: [TextSpan(text: '$name  ', style: AppText.bodyStrong), TextSpan(text: text, style: AppText.body)])),
                ),
            ],
          ],
        );
      },
    ),
  );

  Future<void> _delete(AppState app) async {
    final ok = await _paused(
      () => showNgDialog(
        context,
        icon: 'delete',
        title: 'Hapus cerita ini?',
        body: 'Cerita hilang dari Explore teman dan pengikutmu.',
        actions: const [
          DialogAction('Batal', kind: BtnKind.secondary, value: false),
          DialogAction('Hapus', kind: BtnKind.dangerText, value: true),
        ],
      ),
    );
    if (ok == true && mounted) {
      app.deleteStory(story);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = story;
    final mine = s.uid == app.me.id;
    final friend = app.friends.where((p) => p.id == s.uid).firstOrNull;
    final vote = app.myVote(s);
    final actions = StoryActions(
      votes: app.storyVotes[s.id] ?? const [],
      // Pemilik selalu melihat persentase (-1 = tanpa pilihan sendiri); penonton setelah memilih.
      myPoll: mine ? -1 : vote?.poll,
      mySlider: vote?.slider,
      onPoll: (o) {
        if (mine) return;
        HapticFeedback.selectionClick();
        app.voteStory(s, poll: o);
      },
      onSlider: (v) => mine ? null : app.voteStory(s, slider: v),
      onAnswer: () => mine ? _insights(app) : _answer(app, s.items.firstWhere((x) => x.type == 'question')),
      onOpen: (it) => _open(app, it),
      onHold: (hold) => hold ? _stop() : _go(),
      paused: _halted,
      // Stiker musik dibuka: waktu cerita berhenti selama pemutar dimuat dan menunggu tombol putar.
      onMusicOpen: _stop,
      // Lagu mulai: hitungan cerita diulang dari awal, supaya seluruh bagian lagu terdengar.
      onMusicStart: () {
        if (!mounted) return;
        _halted.value = false;
        _c.forward(from: 0);
      },
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: LayoutBuilder(
                    builder: (_, c) => _frame(
                      c,
                      (w, h) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => d.localPosition.dx < w / 3 ? _prev() : _next(),
                        onLongPressStart: (_) => _stop(),
                        onLongPressEnd: (_) => _go(),
                        onVerticalDragEnd: (d) {
                          if ((d.primaryVelocity ?? 0) > 300) Navigator.maybePop(context);
                        },
                        child: Stack(
                          children: [
                            Positioned.fill(child: _background(s)),
                            for (final it in s.items) _place(it, w, h, StoryItemView(it, w: w, actions: actions)),
                            const _Shade(top: true),
                            if (s.text.isNotEmpty) const _Shade(top: false),
                            if (s.text.isNotEmpty)
                              Positioned(
                                left: 16,
                                right: 16,
                                bottom: 16,
                                child: Text(s.text, style: AppText.body.copyWith(color: AppColors.white, shadows: const [Shadow(color: Colors.black54, blurRadius: 6)])),
                              ),
                            Positioned(left: 0, right: 0, top: 0, child: _header(app, s, mine)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (mine)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  child: Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => _insights(app),
                        icon: const AppIcon('visibility', size: 20, color: AppColors.white),
                        label: Text(
                          'Dilihat oleh ${app.storyViewers[s.id]?.length ?? 0}',
                          style: AppText.bodyStrong.copyWith(color: AppColors.white),
                        ),
                      ),
                      const Spacer(),
                      IconBtn('delete', label: 'Hapus cerita', color: AppColors.white, onTap: () => _delete(app)),
                    ],
                  ),
                )
              else if (friend != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(12, 6, 8, 8 + MediaQuery.viewInsetsOf(context).bottom),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white70)),
                          alignment: Alignment.centerLeft,
                          child: TextField(
                            controller: reply,
                            focusNode: focus,
                            style: AppText.body.copyWith(color: AppColors.white),
                            textInputAction: TextInputAction.send,
                            onSubmitted: (t) => _send(app, friend, t),
                            decoration: InputDecoration.collapsed(
                              hintText: 'Kirim pesan ke ${friend.name.split(' ').first}...',
                              hintStyle: AppText.body.copyWith(color: Colors.white70),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Semantics(
                        button: true,
                        label: 'Kirim hati untuk cerita ini',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _send(app, friend, '❤️');
                          },
                          child: const SizedBox.square(
                            dimension: 48,
                            child: Center(child: AppIcon('favorite', size: 28, color: AppColors.white)),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(AppState app, Story s, bool mine) => Column(
    children: [
      // Garis kemajuan, satu per cerita milik akun ini.
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Row(
            children: [
              for (var k = 0; k < group.length; k++) ...[
                if (k > 0) const SizedBox(width: 4),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: k < i ? 1 : (k == i ? _c.value : 0),
                      minHeight: 3,
                      backgroundColor: Colors.white38,
                      valueColor: const AlwaysStoppedAnimation(AppColors.white),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
        child: Row(
          children: [
            Avatar(s.name, size: 32, tint: s.tint, uid: s.uid),
            const SizedBox(width: 10),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: mine ? 'Cerita Anda' : s.name, style: AppText.bodyStrong.copyWith(color: AppColors.white)),
                    TextSpan(text: '  ${timeAgo(s.at, DateTime.now())}', style: AppText.small.copyWith(color: Colors.white70)),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (s.closeFriends) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppColors.online, borderRadius: BorderRadius.circular(10)),
                child: Text('Teman Dekat', style: AppText.smallStrong.copyWith(color: AppColors.white)),
              ),
            ],
            const Spacer(),
            IconBtn('close', label: 'Tutup', color: AppColors.white, onTap: () => Navigator.maybePop(context)),
          ],
        ),
      ),
    ],
  );
}

/// Gradasi gelap di atas atau bawah cerita, supaya teks dan tombol putih terbaca di foto terang.
class _Shade extends StatelessWidget {
  const _Shade({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: top ? 0 : null,
    bottom: top ? null : 0,
    height: 120,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: const [Color(0x80000000), Color(0x00000000)],
          ),
        ),
      ),
    ),
  );
}
