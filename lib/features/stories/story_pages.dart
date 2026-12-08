import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/ui.dart';

/// Tambah cerita: pilih foto (kamera atau galeri), lalu tulis teks dan bagikan.
Future<void> addStory(BuildContext context) async {
  if (!requireLogin(context)) return;
  final app = AppScope.read(context);
  if (app.uid != null && app.onUploadMedia == null) {
    showNgSnack(context, 'Cerita belum bisa dibagikan: server foto belum diatur.', kind: SnackKind.error);
    return;
  }
  final key = await pickPhotoSheet(context, title: 'Tambah ke cerita');
  if (key == null || key.isEmpty || !context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => StoryComposePage(photoKey: key)));
}

/// Deretan cerita di atas Explore: "Cerita Anda" lalu teman dan akun yang diikuti.
/// Cincin teal = ada cerita yang belum dilihat; abu-abu = sudah dilihat semua.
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
    return SizedBox(
      height: 104,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          if (app.loggedIn)
            _StoryBubble(
              label: 'Cerita Anda',
              semantic: mine == null ? 'Tambah cerita' : 'Lihat ceritamu, ${mine.length} foto',
              photo: mine?.last.photo,
              name: app.me.name,
              tint: app.me.tint,
              ring: mine == null ? null : (app.allStoriesSeen(mine) ? AppColors.rule : AppColors.teal),
              onTap: () => mine == null ? addStory(context) : open(groups.indexOf(mine)),
              onAdd: () => addStory(context),
            ),
          for (final g in others)
            _StoryBubble(
              label: g.first.name.split(' ').first,
              semantic: 'Cerita ${g.first.name}${app.allStoriesSeen(g) ? '' : ', belum dilihat'}',
              photo: g.last.photo,
              name: g.first.name,
              tint: g.first.tint,
              ring: app.allStoriesSeen(g) ? AppColors.rule : AppColors.teal,
              onTap: () => open(groups.indexOf(g)),
            ),
        ],
      ),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({required this.label, required this.semantic, required this.name, required this.tint, required this.onTap, this.photo, this.ring, this.onAdd});
  final String label;
  final String semantic;
  final String name;
  final int tint;
  final String? photo;

  /// Null = belum ada cerita (tanpa cincin).
  final Color? ring;
  final VoidCallback onTap;

  /// Tombol + kecil (hanya "Cerita Anda").
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) => Padding(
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
                  child: ClipOval(child: photo != null ? Photo(photo, width: 60, height: 60) : Avatar(name, size: 60, tint: tint)),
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

/// Pratinjau foto cerita dengan teks opsional, lalu bagikan.
class StoryComposePage extends StatefulWidget {
  const StoryComposePage({super.key, required this.photoKey});
  final String photoKey;

  @override
  State<StoryComposePage> createState() => _StoryComposePageState();
}

class _StoryComposePageState extends State<StoryComposePage> {
  final text = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    setState(() => busy = true);
    try {
      await AppScope.read(context).postStory(widget.photoKey, text.text);
      if (!mounted) return;
      Navigator.pop(context);
      showNgSnack(context, 'Cerita dibagikan. Teman dan pengikutmu bisa melihatnya selama 24 jam.', kind: SnackKind.success);
    } catch (e) {
      debugPrint('Cerita gagal dibagikan: $e');
      if (!mounted) return;
      setState(() => busy = false);
      showNgSnack(context, 'Cerita belum bisa dibagikan. Cek koneksi lalu coba lagi.', kind: SnackKind.error);
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Photo(widget.photoKey, semantic: 'Foto cerita'),
          const _Shade(top: true),
          const _Shade(top: false),
          SafeArea(
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconBtn('close', label: 'Batal', color: AppColors.white, onTap: () => Navigator.pop(context)),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 12),
                  child: Column(
                    children: [
                      TextField(
                        controller: text,
                        maxLength: 200,
                        maxLines: 3,
                        minLines: 1,
                        textAlign: TextAlign.center,
                        style: AppText.h2.copyWith(color: AppColors.white, shadows: const [Shadow(color: Colors.black54, blurRadius: 6)]),
                        decoration: InputDecoration.collapsed(
                          hintText: 'Tulis sesuatu (opsional)',
                          hintStyle: AppText.body.copyWith(color: Colors.white70),
                        ).copyWith(counterText: ''),
                      ),
                      const SizedBox(height: 16),
                      NgButton(busy ? 'Membagikan...' : 'Bagikan ke cerita', icon: busy ? null : 'arrow_forward', expand: true, onPressed: busy ? null : _share),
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

/// Gradasi gelap di atas dan bawah foto, supaya teks dan tombol putih terbaca di foto terang.
class _Shade extends StatelessWidget {
  const _Shade({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) => Align(
    alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
    child: IgnorePointer(
      child: Container(
        height: 180,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: top ? Alignment.topCenter : Alignment.bottomCenter,
            end: top ? Alignment.bottomCenter : Alignment.topCenter,
            colors: const [Color(0x99000000), Color(0x00000000)],
          ),
        ),
      ),
    ),
  );
}

/// Pemutar cerita layar penuh: garis kemajuan per foto, ketuk kanan untuk berikutnya, kiri untuk
/// sebelumnya, tahan untuk jeda, geser ke bawah untuk menutup. Teman bisa dibalas lewat chat.
class StoryViewerPage extends StatefulWidget {
  const StoryViewerPage({super.key, required this.groups, required this.start});
  final List<List<Story>> groups;
  final int start;

  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage> with SingleTickerProviderStateMixin {
  static const show = Duration(seconds: 5);
  late int g = widget.start;
  int i = 0;
  late final AnimationController _c = AnimationController(vsync: this, duration: show)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  final reply = TextEditingController();
  final focus = FocusNode();

  List<Story> get group => widget.groups[g];
  Story get story => group[i];

  @override
  void initState() {
    super.initState();
    focus.addListener(() => focus.hasFocus ? _c.stop() : _c.forward());
    _play();
  }

  @override
  void dispose() {
    _c.dispose();
    reply.dispose();
    focus.dispose();
    super.dispose();
  }

  void _play() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).markStorySeen(story);
    });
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

  void _send(AppState app, Person to, String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    app.sendMessage(to, t, reply: ChatReply(id: story.id, from: story.uid, text: story.text.isEmpty ? 'Cerita' : 'Cerita: ${story.text}'));
    reply.clear();
    focus.unfocus();
    showNgSnack(context, 'Terkirim ke ${to.name}.');
  }

  Future<void> _delete(AppState app) async {
    _c.stop();
    final ok = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus cerita ini?',
      body: 'Cerita hilang dari Explore teman dan pengikutmu.',
      actions: const [
        DialogAction('Batal', kind: BtnKind.secondary, value: false),
        DialogAction('Hapus', kind: BtnKind.dangerText, value: true),
      ],
    );
    if (!mounted) return;
    if (ok == true) {
      app.deleteStory(story);
      Navigator.pop(context);
    } else {
      _c.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = story;
    final mine = s.uid == app.me.id;
    final friend = app.friends.where((p) => p.id == s.uid).firstOrNull;
    final width = MediaQuery.sizeOf(context).width;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => d.globalPosition.dx < width / 3 ? _prev() : _next(),
          onLongPressStart: (_) => _c.stop(),
          onLongPressEnd: (_) => _c.forward(),
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) > 300) Navigator.maybePop(context);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Photo(s.photo, semantic: 'Cerita ${s.name}${s.text.isEmpty ? '' : ': ${s.text}'}'),
              const _Shade(top: true),
              const _Shade(top: false),
              if (s.text.isNotEmpty)
                Align(
                  alignment: const Alignment(0, .55),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      s.text,
                      textAlign: TextAlign.center,
                      style: AppText.h2.copyWith(color: AppColors.white, shadows: const [Shadow(color: Colors.black54, blurRadius: 8)]),
                    ),
                  ),
                ),
              SafeArea(
                child: Column(
                  children: [
                    // Garis kemajuan, satu per foto milik akun ini.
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
                          Avatar(s.name, size: 32, tint: s.tint),
                          const SizedBox(width: 10),
                          Expanded(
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
                          if (mine) IconBtn('delete', label: 'Hapus cerita', color: AppColors.white, onTap: () => _delete(app)),
                          IconBtn('close', label: 'Tutup', color: AppColors.white, onTap: () => Navigator.maybePop(context)),
                        ],
                      ),
                    ),
                    const Spacer(),
                    // Balas cerita teman: masuk ke chat sebagai balasan berkutipan "Cerita".
                    if (friend != null)
                      Padding(
                        padding: EdgeInsets.fromLTRB(12, 0, 8, 12 + MediaQuery.viewInsetsOf(context).bottom),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 48,
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.white70)),
                                child: TextField(
                                  controller: reply,
                                  focusNode: focus,
                                  style: AppText.body.copyWith(color: AppColors.white),
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (t) => _send(app, friend, t),
                                  decoration: InputDecoration.collapsed(
                                    hintText: 'Balas ke ${friend.name.split(' ').first}...',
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
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
