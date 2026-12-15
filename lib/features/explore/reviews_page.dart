import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/ui.dart';
import 'review_sheet.dart';

/// Isi satu kartu ulasan: penulis, bulan trip, label Terverifikasi, bintang, dan teks.
class _ReviewBody extends StatelessWidget {
  const _ReviewBody(this.r);
  final Review r;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Avatar(r.name, size: 36, tint: r.tint, uid: r.uid),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(r.name, style: AppText.bodyStrong),
                    if (r.verified) const Pill('Terverifikasi', kind: PillKind.positive, icon: 'verified'),
                  ],
                ),
                const SizedBox(height: 2),
                Text('Trip ${r.date}', style: AppText.small.muted),
              ],
            ),
          ),
          Stars(r.stars, size: 14),
        ],
      ),
      const SizedBox(height: 8),
      Text(r.text, style: AppText.body),
    ],
  );
}

/// 2.3 Review & Komentar.
class ReviewsPage extends StatefulWidget {
  const ReviewsPage({super.key, required this.it, this.comments = false, this.focusComment});
  final Itinerary it;
  final bool comments;

  /// Id komentar yang dituju (dari notifikasi): digulir ke tengah layar dan disorot sebentar.
  final String? focusComment;

  @override
  State<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends State<ReviewsPage> {
  late String tab = widget.comments ? 'Komentar' : 'Review';
  final input = TextEditingController();
  final focus = FocusNode();
  String? replyTo;

  /// Komentar sendiri yang sedang diedit di kolom ketik.
  Comment? editing;

  final _focusKey = GlobalKey();
  bool _focusDone = false;
  bool _highlight = false;
  Timer? _highlightOff;

  /// Komentar tujuan sudah termuat: gulir ke sana sekali, lalu sorotannya memudar.
  void _scrollToFocus() {
    if (_focusDone) return;
    _focusDone = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _focusKey.currentContext;
      if (ctx == null || !mounted) return;
      Scrollable.ensureVisible(ctx, alignment: .3, duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 350));
      setState(() => _highlight = true);
      _highlightOff = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) setState(() => _highlight = false);
      });
    });
  }

  @override
  void initState() {
    super.initState();
    // Muat komentar dan ulasan terbaru dari server (kalau halaman dibuka langsung, misalnya dari notifikasi).
    AppScope.read(context).openItinerary(widget.it);
  }

  @override
  void dispose() {
    _highlightOff?.cancel();
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void _send() {
    if (!requireLogin(context)) return;
    if (input.text.trim().isEmpty) return;
    final app = AppScope.read(context);
    if (editing != null) {
      app.editComment(widget.it, editing!, input.text);
    } else {
      app.addComment(widget.it, input.text, replyTo: replyTo);
    }
    input.clear();
    setState(() {
      replyTo = null;
      editing = null;
    });
    focus.unfocus();
  }

  void _startEdit(Comment c) {
    setState(() {
      editing = c;
      replyTo = null;
    });
    input.text = c.text;
    input.selection = TextSelection.collapsed(offset: c.text.length);
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final it = widget.it;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: 'Ulasan dan komentar', sub: it.title, rule: true),
      body: Column(
        children: [
          const SizedBox(height: 4),
          TabStrip(items: const ['Review', 'Komentar'], active: tab, onChanged: (t) => setState(() => tab = t)),
          Expanded(child: tab == 'Review' ? _reviews(app, it) : _comments(app, it)),
        ],
      ),
      bottomNavigationBar: tab == 'Komentar' ? _composer(app) : null,
    );
  }

  Widget _reviews(AppState app, Itinerary it) {
    final mine = app.myReview(it);
    final list = app.reviewsOf(it).where((r) => r != mine).toList();
    final dist = app.ratingDistOf(it);
    final maxN = dist?.values.fold<int>(0, (a, b) => a > b ? a : b) ?? 1;
    // Tab Review tanpa bar bawah (kolom komentar hanya di tab Komentar).
    return ListView(
      padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 24)),
      children: [
        _myReviewBlock(app, it, mine),
        if (it.rating == null)
          const EmptyState(
            icon: 'rate_review',
            title: 'Belum ada ulasan',
            text: 'Ulasan muncul setelah pengguna menjalankan trip dari itinerary ini.',
          )
        else ...[
          NgCard(
            child: Row(
              children: [
                SizedBox(
                  width: 84,
                  child: Column(
                    children: [
                      Text(decimal(it.rating!), style: AppText.display),
                      const SizedBox(height: 4),
                      Stars(it.rating!.round(), size: 14),
                      const SizedBox(height: 4),
                      Text('${it.reviews ?? 0} ulasan', style: AppText.small.muted),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: dist == null
                      ? Text('Rincian bintang belum tersedia untuk itinerary ini.', style: AppText.small.muted)
                      : Column(
                          children: [
                            for (final e in dist.entries) ...[
                              Row(
                                children: [
                                  SizedBox(width: 10, child: Text('${e.key}', style: AppText.small.muted)),
                                  const SizedBox(width: 8),
                                  Expanded(child: Progress(maxN == 0 ? 0 : e.value / maxN)),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 18,
                                    child: Text('${e.value}', style: AppText.small.muted, textAlign: TextAlign.right),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (list.isEmpty && mine == null)
            Text('Belum ada ulasan tertulis.', style: AppText.body.muted)
          else
            for (final r in list) ...[NgCard(child: _ReviewBody(r)), const SizedBox(height: 16)],
        ],
      ],
    );
  }

  /// Ulasan milik akun ini (bisa diubah/dihapus), atau ajakan menulis ulasan, atau alasan belum bisa.
  Widget _myReviewBlock(AppState app, Itinerary it, Review? mine) {
    if (mine != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: NgCard(
          border: AppColors.teal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ulasanmu', style: AppText.smallStrong.muted),
              const SizedBox(height: 8),
              _ReviewBody(mine),
              Wrap(
                spacing: 16,
                children: [
                  TextLink('Ubah', style: AppText.smallStrong, onTap: () => showReviewSheet(context, it)),
                  TextLink('Hapus', style: AppText.smallStrong, color: AppColors.negative, onTap: () => confirmDeleteReview(context, it)),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final access = app.reviewAccess(it);
    if (access.allowed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: NgCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Bagaimana tripmu?', style: AppText.title),
              const SizedBox(height: 2),
              Text('Ulasanmu membantu pengguna lain memilih itinerary ini.', style: AppText.small.muted),
              const SizedBox(height: 12),
              NgButton(
                'Tulis ulasan',
                kind: BtnKind.secondary,
                size: BtnSize.md,
                icon: 'rate_review',
                expand: true,
                onPressed: () => showReviewSheet(context, it),
              ),
            ],
          ),
        ),
      );
    }
    // Creator tidak perlu diberi tahu soal menulis ulasan di itinerary miliknya.
    if (it.creator.id == app.me.id) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          const AppIcon('info', size: 18, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(child: Text(access.reason ?? '', style: AppText.small.muted)),
          if (!app.loggedIn) TextLink('Masuk', style: AppText.smallStrong, onTap: () => requireLogin(context)),
        ],
      ),
    );
  }

  Widget _comments(AppState app, Itinerary it) {
    final list = app.commentsOf(it);
    if (list.isEmpty) {
      return const EmptyState(icon: 'chat_bubble', title: 'Belum ada komentar', text: 'Tanyakan jam buka, rute, atau tips ke creator di sini.');
    }
    final target = widget.focusComment;
    if (target != null && list.any((c) => c.id == target)) _scrollToFocus();
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        for (final c in list)
          AnimatedContainer(
            key: c.id != null && c.id == target ? _focusKey : null,
            duration: const Duration(milliseconds: 600),
            color: c.id != null && c.id == target && _highlight ? AppColors.tealPale : Colors.transparent,
            padding: EdgeInsets.fromLTRB(c.replyTo != null ? kMargin + 36 : kMargin, 12, kMargin, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Avatar(c.name, size: 36, tint: c.tint, uid: c.uid),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(c.name, style: AppText.bodyStrong),
                          if (c.creator) const Pill('Creator', kind: PillKind.teal),
                          Text(c.edited ? '${c.time} (diedit)' : c.time, style: AppText.small.muted),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(c.text, style: AppText.body),
                      Wrap(
                        spacing: 16,
                        children: [
                          TextLink(
                            'Balas',
                            style: AppText.smallStrong,
                            onTap: () {
                              if (!requireLogin(context)) return;
                              setState(() => replyTo = c.name);
                              focus.requestFocus();
                            },
                          ),
                          if (app.isMine(c)) TextLink('Edit', style: AppText.smallStrong, onTap: () => _startEdit(c)),
                          if (app.isMine(c))
                            TextLink('Hapus', style: AppText.smallStrong, color: AppColors.negative, onTap: () => _deleteComment(app, it, c)),
                        ],
                      ),
                    ],
                  ),
                ),
                // Suka komentar: hati kecil dengan jumlahnya, seperti di bawah postingan.
                _CommentLike(
                  on: c.likedBy.contains(app.me.id),
                  count: c.likedBy.length,
                  onTap: () {
                    if (!requireLogin(context)) return;
                    if (!c.likedBy.contains(app.me.id)) HapticFeedback.lightImpact();
                    app.toggleCommentLike(it, c);
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _deleteComment(AppState app, Itinerary it, Comment c) async {
    final r = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus komentar?',
      body: 'Komentarmu dihapus dari itinerary ini.',
      actions: const [
        DialogAction('Hapus komentar', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r == true) app.deleteComment(it, c);
  }

  Widget _composer(AppState app) => Material(
    color: AppColors.surface,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(height: 1, color: AppColors.line),
            if (editing != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 6, 4, 0),
                child: Row(
                  children: [
                    Expanded(child: Text('Mengedit komentar', style: AppText.smallStrong.c(AppColors.primaryStrong))),
                    IconBtn(
                      'close',
                      label: 'Batal mengedit',
                      size: 32,
                      iconSize: 16,
                      color: AppColors.muted,
                      onTap: () {
                        input.clear();
                        setState(() => editing = null);
                      },
                    ),
                  ],
                ),
              ),
            if (replyTo != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 6, 4, 0),
                child: Row(
                  children: [
                    Expanded(child: Text('Membalas $replyTo', style: AppText.small.muted)),
                    IconBtn(
                      'close',
                      label: 'Batal membalas',
                      size: 32,
                      iconSize: 16,
                      color: AppColors.muted,
                      onTap: () => setState(() => replyTo = null),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 10, 12, 10),
              child: Row(
                children: [
                  Avatar(app.me.name, size: 32, tint: app.me.tint, photo: app.me.photo, uid: app.uid),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: AppColors.ground, borderRadius: BorderRadius.circular(AppRadius.control)),
                      child: TextField(
                        controller: input,
                        focusNode: focus,
                        minLines: 1,
                        maxLines: 4,
                        style: AppText.body,
                        onTap: () => requireLogin(context),
                        decoration: InputDecoration.collapsed(hintText: 'Tulis komentar...', hintStyle: AppText.body.muted),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconBtn(editing != null ? 'check' : 'east', label: editing != null ? 'Simpan komentar' : 'Kirim komentar', bg: AppColors.ink, color: AppColors.white, onTap: _send),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Hati kecil untuk menyukai komentar, dengan jumlah suka di bawahnya.
class _CommentLike extends StatelessWidget {
  const _CommentLike({required this.on, required this.count, required this.onTap});
  final bool on;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: on ? 'Batal suka komentar, $count suka' : 'Suka komentar, $count suka',
    child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        width: 44,
        height: 48,
        child: ExcludeSemantics(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              HeartIcon(on: on, size: 18, color: AppColors.muted),
              if (count > 0) Text(compactCount(count), style: AppText.small.muted),
            ],
          ),
        ),
      ),
    ),
  );
}
