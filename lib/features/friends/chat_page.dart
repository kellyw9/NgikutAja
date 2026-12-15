import 'dart:async';
import 'dart:io' show File;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../widgets/ui.dart';
import '../explore/creator_profile_page.dart';
import '../explore/itinerary_detail_page.dart';

/// Emoji untuk reaksi pesan (tekan lama atau ketuk dua kali untuk hati).
const reactionEmojis = ['❤️', '😂', '😮', '😢', '🙏', '👍'];

/// Panjang maksimal pesan suara.
const maxVoice = Duration(minutes: 2);

String _clock(DateTime t) => fromMinutes(t.hour * 60 + t.minute);

/// Pemisah waktu di antara pesan: "Hari ini 10.57", "Kemarin 08.10", "Sel, 8 Des 19.30".
String chatDivider(DateTime t, DateTime now) {
  final day = sameDay(t, now) ? 'Hari ini' : (sameDay(t, now.subtract(const Duration(days: 1))) ? 'Kemarin' : dateShort(t));
  return '$day ${_clock(t)}';
}

/// "0:07", "1:45".
String voiceTime(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Percakapan dengan satu teman: teks, foto, pesan suara, balasan, reaksi, status terkirim dan dilihat,
/// tanda mengetik, dan status aktif teman.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.friend});
  final Person friend;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final focus = FocusNode();
  StreamSubscription<List<ChatMessage>>? _sub;
  late final AppState _app;
  ChatMessage? replying;

  // Rekaman pesan suara.
  AudioRecorder? _rec;
  bool recording = false;
  DateTime? _recStart;
  Timer? _recTimer;

  Person get f => widget.friend;

  @override
  void initState() {
    super.initState();
    final app = _app = AppScope.read(context);
    app.openChatWith = f.id;
    WidgetsBinding.instance.addPostFrameCallback((_) => app.markChatRead(f.id));
    final watch = app.onWatchChat;
    if (watch != null) {
      _sub = watch(f.id).listen((list) => app.applyChat(f.id, list), onError: (Object _) {});
    }
  }

  @override
  void dispose() {
    if (_app.openChatWith == f.id) _app.openChatWith = null;
    final app = _app, friend = f;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      app.markChatRead(friend.id);
      app.setTyping(friend, false);
    });
    _sub?.cancel();
    _recTimer?.cancel();
    _rec?.dispose();
    input.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  ChatReply? get _reply => replying == null ? null : ChatReply(id: replying!.id, from: replying!.from, text: replying!.summary);

  void _send() {
    final app = AppScope.read(context);
    if (app.sendMessage(f, input.text, reply: _reply) == null) return;
    input.clear();
    app.setTyping(f, false);
    setState(() => replying = null);
  }

  /// Foto dan pesan suara butuh server foto (Cloudinary) kalau akun tersambung ke server.
  bool _mediaReady(AppState app) {
    if (app.uid == null || app.onUploadMedia != null) return true;
    showNgSnack(context, 'Kirim foto dan pesan suara belum tersedia: server foto belum diatur.', kind: SnackKind.error);
    return false;
  }

  Future<void> _pickPhoto() async {
    final app = AppScope.read(context);
    if (!_mediaReady(app)) return;
    final key = await pickPhotoSheet(context, title: 'Kirim foto');
    if (key == null || key.isEmpty || !mounted) return;
    app.sendPhoto(f, key, reply: _reply);
    setState(() => replying = null);
  }

  Future<void> _startRecording() async {
    final app = AppScope.read(context);
    if (!_mediaReady(app)) return;
    final rec = _rec ??= AudioRecorder();
    try {
      if (!await rec.hasPermission()) {
        if (mounted) showNgSnack(context, 'Izinkan mikrofon di pengaturan HP untuk merekam pesan suara.', kind: SnackKind.error);
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/suara_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await rec.start(const RecordConfig(bitRate: 64000, numChannels: 1), path: path);
    } catch (e) {
      debugPrint('Rekaman gagal dimulai: $e');
      if (mounted) showNgSnack(context, 'Mikrofon tidak bisa dipakai di perangkat ini.', kind: SnackKind.error);
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      recording = true;
      _recStart = DateTime.now();
    });
    _recTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      if (_elapsed >= maxVoice) {
        _stopRecording(send: true);
      } else {
        setState(() {});
      }
    });
  }

  Duration get _elapsed => _recStart == null ? Duration.zero : DateTime.now().difference(_recStart!);

  Future<void> _stopRecording({required bool send}) async {
    _recTimer?.cancel();
    final seconds = _elapsed.inSeconds;
    setState(() => recording = false);
    String? path;
    try {
      path = await _rec?.stop();
    } catch (e) {
      debugPrint('Rekaman gagal dihentikan: $e');
    }
    if (path == null) return;
    // Rekaman di bawah satu detik biasanya tidak sengaja: dibuang.
    if (!send || seconds < 1) {
      File(path).delete().catchError((Object _) => File(path!));
      if (send && mounted) showNgSnack(context, 'Tahan lebih lama untuk merekam pesan suara.');
      return;
    }
    if (!mounted) return;
    AppScope.read(context).sendVoice(f, path, seconds, reply: _reply);
    setState(() => replying = null);
  }

  /// Tekan lama pesan: reaksi, balas, salin, kirim ulang, hapus.
  Future<void> _menu(ChatMessage m) async {
    final app = AppScope.read(context);
    final mine = m.from == app.me.id;
    HapticFeedback.selectionClick();
    await showNgSheet<void>(
      context,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final e in reactionEmojis)
                Semantics(
                  button: true,
                  selected: m.reactions[app.me.id] == e,
                  label: 'Reaksi $e',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () {
                      Navigator.pop(ctx);
                      app.react(f, m, e);
                    },
                    child: Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: m.reactions[app.me.id] == e ? AppColors.tealPale : null,
                      ),
                      child: ExcludeSemantics(child: Text(e, style: const TextStyle(fontSize: 26))),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ListRow(
            icon: 'undo',
            title: 'Balas',
            trailing: null,
            padH: 0,
            onTap: () {
              Navigator.pop(ctx);
              setState(() => replying = m);
              focus.requestFocus();
            },
          ),
          if (m.text.isNotEmpty)
            ListRow(
              icon: 'content_copy',
              title: 'Salin teks',
              trailing: null,
              padH: 0,
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(text: m.text));
                showNgSnack(context, 'Teks disalin.');
              },
            ),
          if (mine && m.state == SendState.failed)
            ListRow(
              icon: 'sync',
              title: 'Kirim ulang',
              trailing: null,
              padH: 0,
              onTap: () {
                Navigator.pop(ctx);
                app.resend(f, m);
              },
            ),
          if (mine)
            ListRow(
              icon: 'delete',
              title: 'Hapus untuk semua',
              danger: true,
              trailing: null,
              padH: 0,
              onTap: () async {
                Navigator.pop(ctx);
                final ok = await showNgDialog(
                  context,
                  icon: 'delete',
                  title: 'Hapus pesan ini?',
                  body: 'Pesan hilang dari chat kalian berdua.',
                  actions: const [
                    DialogAction('Batal', kind: BtnKind.secondary, value: false),
                    DialogAction('Hapus', kind: BtnKind.dangerText, value: true),
                  ],
                );
                if (ok == true) app.deleteMessage(f, m);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _more() async {
    final app = AppScope.read(context);
    final ok = await showNgDialog(
      context,
      icon: 'person_remove',
      title: 'Hapus ${f.name} dari teman?',
      body: 'Riwayat chat kalian ikut hilang dari daftar. ${f.name} tidak diberi tahu.',
      actions: const [
        DialogAction('Batal', kind: BtnKind.secondary, value: false),
        DialogAction('Hapus teman', kind: BtnKind.dangerText, value: true),
      ],
    );
    if (ok == true && mounted) {
      app.unfriend(f);
      Navigator.pop(context);
    }
  }

  /// Buka profil lawan bicara. Orang contoh di akun demo tidak punya profil di server: beri tahu.
  void _openProfile() {
    final app = AppScope.read(context);
    final seed = app.seed;
    final demo =
        !seed.creators.containsKey(f.id) &&
        [...seed.followers, ...seed.followingPeople, ...seed.friends, for (final r in seed.friendRequests) r.from].any((p) => p.id == f.id);
    if (demo) {
      showNgSnack(context, 'Profil lengkap hanya tersedia untuk akun asli.');
      return;
    }
    // Sama dengan daftar pengikut: pakai creator yang sudah dimuat, atau buat dari uid (angka -1 dilengkapi profil).
    final c =
        app.itineraries.where((x) => x.creator.id == f.id).firstOrNull?.creator ??
        seed.creators[f.id] ??
        Creator(id: f.id, name: f.name, handle: f.handle, tint: f.tint, bio: '', followers: -1, following: -1);
    push(context, CreatorProfilePage(c: c));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Profiles.instance, builder: (context, _) => _page(context));

  Widget _page(BuildContext context) {
    final app = AppScope.of(context);
    final friend = app.isFriend(f.id);
    final all = app.chatWith(f.id);
    final msgs = all.reversed.toList();
    final now = DateTime.now();
    final typing = app.isTyping(f.id);
    // Status hanya di bawah pesan terakhir milik sendiri (dan pesan yang gagal).
    final lastMine = all.lastWhere((m) => m.from == app.me.id, orElse: () => ChatMessage(id: '', from: '', text: '', at: now)).id;
    final status = typing ? 'sedang mengetik...' : app.activeText(f.id, now);

    return Scaffold(
      backgroundColor: AppColors.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(friend: f, online: app.isOnline(f.id), status: status, typing: typing, onMore: friend ? _more : null, onProfile: _openProfile),
            Expanded(
              child: msgs.isEmpty && !typing
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(kMargin),
                        child: Text(
                          friend ? 'Mulai obrolan dengan ${f.name}. Pesan hanya terlihat oleh kalian berdua.' : 'Kalian belum berteman.',
                          style: AppText.body.muted,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12),
                      itemCount: msgs.length + (typing ? 1 : 0),
                      itemBuilder: (_, k) {
                        if (typing && k == 0) return const _TypingBubble(key: ValueKey('typing'));
                        final i = typing ? k - 1 : k;
                        final m = msgs[i];
                        final older = i + 1 < msgs.length ? msgs[i + 1] : null;
                        final newer = i > 0 ? msgs[i - 1] : null;
                        // Pemisah waktu di pesan pertama dan setelah jeda lebih dari 30 menit.
                        final divider = older == null || m.at.difference(older.at) > const Duration(minutes: 30);
                        // Pesan beruntun dari pengirim yang sama dirapatkan.
                        final joined = newer != null && newer.from == m.from && newer.at.difference(m.at) < const Duration(minutes: 2);
                        final mine = m.from == app.me.id;
                        final st = mine && (m.id == lastMine || m.state == SendState.failed) ? app.sendStatus(f.id, m) : null;
                        // Kunci per pesan: saat pesan baru masuk, keadaan pemutar suara tetap ikut pesannya
                        // (tanpa kunci, keadaan diputar dari gelembung lain bisa pindah ke gelembung baru).
                        return Column(
                          key: ValueKey(m.id),
                          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                          children: [
                            if (divider)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                child: Center(child: Text(chatDivider(m.at, now), style: AppText.small.muted)),
                              ),
                            _Bubble(
                              m,
                              mine: mine,
                              friendName: f.name,
                              meId: app.me.id,
                              onLongPress: () => _menu(m),
                              onDoubleTap: () {
                                HapticFeedback.lightImpact();
                                app.react(f, m, '❤️');
                              },
                            ),
                            if (st != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2, right: 6),
                                child: Text(st, style: AppText.small.c(m.state == SendState.failed ? AppColors.negative : AppColors.muted)),
                              ),
                            SizedBox(height: joined ? 3 : 10),
                          ],
                        );
                      },
                    ),
            ),
            _composer(app, friend),
          ],
        ),
      ),
    );
  }

  Widget _composer(AppState app, bool friend) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    // Akun yang sudah dihapus tidak bisa di-chat (rules juga menolak).
    if (Profiles.instance.isDeleted(f.id)) {
      return Padding(
        padding: EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12 + bottom),
        child: Text('Akun ini sudah dihapus. Pesan tidak bisa dikirim.', style: AppText.body.muted),
      );
    }
    if (!friend) {
      return Padding(
        padding: EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12 + bottom),
        child: Text('Chat hanya bisa dengan teman.', style: AppText.body.muted),
      );
    }
    final hasText = input.text.trim().isNotEmpty;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + bottom),
      decoration: const BoxDecoration(color: AppColors.ground, border: Border(top: BorderSide(color: AppColors.rule))),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replying != null) _ReplyBar(m: replying!, mine: replying!.from == app.me.id, friendName: f.name, onClose: () => setState(() => replying = null)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: recording
                ? [
                    IconBtn('delete', label: 'Batalkan rekaman', color: AppColors.negative, onTap: () => _stopRecording(send: false)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(color: AppColors.negativePale, borderRadius: BorderRadius.circular(24)),
                        child: Row(
                          children: [
                            const _RecDot(),
                            const SizedBox(width: 10),
                            Text(voiceTime(_elapsed.inSeconds), style: AppText.bodyStrong),
                            const SizedBox(width: 10),
                            Expanded(child: Text('Merekam pesan suara', style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SendButton(label: 'Kirim pesan suara', onTap: () => _stopRecording(send: true)),
                  ]
                : [
                    // Bulat, serasi dengan kolom pesan yang berbentuk pil.
                    Semantics(
                      button: true,
                      label: 'Kirim foto',
                      child: Material(
                        color: AppColors.surface,
                        shape: const CircleBorder(side: BorderSide(color: AppColors.control)),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _pickPhoto,
                          child: const SizedBox.square(dimension: 48, child: Center(child: AppIcon('add'))),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        padding: const EdgeInsets.only(left: 16, right: 4),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: AppColors.control),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 13),
                                child: TextField(
                                  controller: input,
                                  focusNode: focus,
                                  minLines: 1,
                                  maxLines: 4,
                                  maxLength: 1000,
                                  textCapitalization: TextCapitalization.sentences,
                                  style: AppText.body,
                                  onChanged: (t) {
                                    app.setTyping(f, t.trim().isNotEmpty);
                                    setState(() {});
                                  },
                                  decoration: InputDecoration.collapsed(hintText: 'Pesan', hintStyle: AppText.body.muted).copyWith(counterText: ''),
                                ),
                              ),
                            ),
                            hasText
                                ? Padding(padding: const EdgeInsets.only(bottom: 4), child: _SendButton(label: 'Kirim pesan', onTap: _send))
                                : IconBtn('mic', label: 'Rekam pesan suara', onTap: _startRecording),
                          ],
                        ),
                      ),
                    ),
                  ],
          ),
        ],
      ),
    );
  }
}

/// Kepala chat: kembali, avatar teman dengan titik hijau kalau online, nama, dan status di tengah.
class _Header extends StatelessWidget {
  const _Header({required this.friend, required this.online, required this.status, required this.typing, required this.onMore, required this.onProfile});
  final Person friend;
  final bool online;
  final String? status;
  final bool typing;
  final VoidCallback? onMore;

  /// Ketuk foto atau nama: buka profil teman.
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.rule))),
    child: Row(
      children: [
        IconBtn('arrow_back', label: 'Kembali', onTap: () => Navigator.maybePop(context)),
        Expanded(
          child: Semantics(
            header: true,
            label: '${friend.name}${status == null ? '' : ', $status'}',
            // Tap di dalam ExcludeSemantics: aksi ketuk untuk pembaca layar dipasang di sini.
            onTap: onProfile,
            onTapHint: 'Buka profil',
            child: ExcludeSemantics(
              child: Center(
                child: Tap(
                  onTap: onProfile,
                  radius: AppRadius.card,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OnlineAvatar(friend.name, size: 44, tint: friend.tint, online: online, uid: friend.id),
                        const SizedBox(height: 4),
                        Text(friend.name, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (status != null) Text(status!, style: AppText.small.c(typing ? AppColors.primaryStrong : AppColors.muted), maxLines: 1),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        onMore == null ? const SizedBox(width: 44) : IconBtn('more_vert', label: 'Pilihan', onTap: onMore),
      ],
    ),
  );
}

/// Gelembung pesan: teks, foto, atau pesan suara, dengan kutipan balasan dan reaksi.
class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {required this.mine, required this.friendName, required this.meId, required this.onLongPress, required this.onDoubleTap});
  final ChatMessage m;
  final bool mine;
  final String friendName;
  final String meId;
  final VoidCallback onLongPress;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final fg = mine ? AppColors.white : AppColors.ink;
    final bg = mine ? AppColors.ink : AppColors.surface;
    final maxW = MediaQuery.sizeOf(context).width * .75;
    final reply = m.reply;
    Widget? quote;
    if (reply != null) {
      quote = Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        decoration: BoxDecoration(
          color: mine ? AppColors.white.withValues(alpha: .12) : AppColors.sunk,
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: mine ? AppColors.tealPale : AppColors.teal, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reply.from == meId ? 'Kamu' : friendName, style: AppText.smallStrong.c(mine ? AppColors.tealPale : AppColors.primaryStrong)),
            Text(reply.text, style: AppText.small.c(mine ? AppColors.white : AppColors.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
      );
    }

    Widget body;
    final shared = m.itinerary;
    if (shared != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [?quote, SharedItineraryCard(shared)],
      );
    } else if (m.isPhoto) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ?quote,
          GestureDetector(
            onTap: () => push(context, _PhotoView(m.photo!)),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Photo(m.photo, width: 220, height: 260, radius: 14, semantic: 'Foto dari ${mine ? 'kamu' : friendName}'),
                if (m.state == SendState.sending)
                  const SizedBox.square(dimension: 32, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.white)),
              ],
            ),
          ),
        ],
      );
    } else if (m.isVoice) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [?quote, VoicePlayer(key: ValueKey('suara_${m.id}'), src: m.audio!, seconds: m.duration ?? 0, mine: mine)],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [?quote, Text(m.text, style: AppText.body.c(fg))],
      );
    }

    // Foto dan kartu itinerary tanpa latar gelembung; teks dan suara di dalam gelembung bulat.
    final bubble = (m.isPhoto || shared != null) && quote == null
        ? body
        : Container(
            padding: m.isPhoto ? const EdgeInsets.all(6) : const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
            child: body,
          );

    final counts = <String, int>{};
    for (final e in m.reactions.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    return Semantics(
      label: '${mine ? 'Kamu' : friendName}: ${m.summary}${counts.isEmpty ? '' : ', reaksi ${counts.keys.join(' ')}'}',
      hint: 'Tekan lama untuk reaksi, balas, atau hapus',
      child: GestureDetector(
        onLongPress: onLongPress,
        onDoubleTap: onDoubleTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW),
          child: Opacity(
            opacity: m.state == SendState.sent ? 1 : .7,
            child: Column(
              crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                bubble,
                if (counts.isNotEmpty)
                  Transform.translate(
                    offset: const Offset(0, -6),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Text(
                        [for (final e in counts.entries) e.value > 1 ? '${e.key} ${e.value}' : e.key].join(' '),
                        style: AppText.small.copyWith(fontSize: 13),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pemutar pesan suara: putar/jeda, garis kemajuan, dan durasi.
class VoicePlayer extends StatefulWidget {
  const VoicePlayer({super.key, required this.src, required this.seconds, required this.mine});
  final String src;
  final int seconds;
  final bool mine;

  @override
  State<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<VoicePlayer> {
  AudioPlayer? _player;
  final List<StreamSubscription<Object?>> _subs = [];
  Duration pos = Duration.zero;
  bool playing = false;

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    // Pemutar dibuat saat pertama diputar, supaya chat yang panjang tidak membuka banyak pemutar.
    final p = _player ??= AudioPlayer();
    if (_subs.isEmpty) {
      _subs
        ..add(p.onPositionChanged.listen((d) => setState(() => pos = d)))
        ..add(p.onPlayerComplete.listen((_) => setState(() {
              playing = false;
              pos = Duration.zero;
            })));
    }
    try {
      if (playing) {
        await p.pause();
        setState(() => playing = false);
      } else {
        await p.play(widget.src.startsWith('https://') ? UrlSource(widget.src) : DeviceFileSource(widget.src));
        setState(() => playing = true);
      }
    } catch (e) {
      debugPrint('Pesan suara tidak bisa diputar: $e');
      if (mounted) showNgSnack(context, 'Pesan suara tidak bisa diputar.', kind: SnackKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.mine ? AppColors.white : AppColors.ink;
    final total = widget.seconds <= 0 ? 1 : widget.seconds;
    final progress = (pos.inMilliseconds / (total * 1000)).clamp(0.0, 1.0);
    return SizedBox(
      width: 200,
      child: Row(
        children: [
          Semantics(
            button: true,
            label: playing ? 'Jeda pesan suara' : 'Putar pesan suara, ${voiceTime(widget.seconds)}',
            child: InkWell(
              onTap: _toggle,
              customBorder: const CircleBorder(),
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.mine ? AppColors.white : AppColors.ink),
                child: AppIcon(playing ? 'pause' : 'play_arrow', size: 22, filled: true, color: widget.mine ? AppColors.ink : AppColors.white),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: fg.withValues(alpha: .25),
                valueColor: AlwaysStoppedAnimation(widget.mine ? AppColors.tealPale : AppColors.teal),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(voiceTime(playing || pos > Duration.zero ? pos.inSeconds : widget.seconds), style: AppText.small.c(fg)),
        ],
      ),
    );
  }
}

/// Teman sedang mengetik: gelembung dengan tiga titik yang naik turun bergantian.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble({super.key});

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!reduceMotion(context) && !_c.isAnimating) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Semantics(
      label: 'Sedang mengetik',
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Transform.translate(
                  offset: Offset(0, -3 * (1 - ((_c.value * 3 - i) % 3 - 1).abs().clamp(0.0, 1.0))),
                  child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: AppColors.muted, shape: BoxShape.circle)),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// Pesan yang sedang dibalas, di atas kolom ketik.
class _ReplyBar extends StatelessWidget {
  const _ReplyBar({required this.m, required this.mine, required this.friendName, required this.onClose});
  final ChatMessage m;
  final bool mine;
  final String friendName;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        Container(width: 3, height: 36, color: AppColors.teal),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Membalas ${mine ? 'pesanmu' : friendName}', style: AppText.smallStrong.c(AppColors.primaryStrong)),
              Text(m.summary, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        IconBtn('close', label: 'Batal membalas', size: 40, iconSize: 18, color: AppColors.muted, onTap: onClose),
      ],
    ),
  );
}

class _SendButton extends StatelessWidget {
  const _SendButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: AppColors.ink,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: const SizedBox.square(dimension: 40, child: Center(child: AppIcon('arrow_forward', size: 20, color: AppColors.white))),
      ),
    ),
  );
}

/// Titik merah berdenyut selama merekam (diam kalau "kurangi animasi" aktif).
class _RecDot extends StatefulWidget {
  const _RecDot();

  @override
  State<_RecDot> createState() => _RecDotState();
}

class _RecDotState extends State<_RecDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!reduceMotion(context) && !_c.isAnimating) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 1.0, end: .35).animate(_c),
    child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: AppColors.negative, shape: BoxShape.circle)),
  );
}

/// Foto chat layar penuh, bisa diperbesar dengan dua jari.
class _PhotoView extends StatelessWidget {
  const _PhotoView(this.src);
  final String src;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, systemOverlayStyle: SystemUiOverlayStyle.light),
    body: Center(child: InteractiveViewer(child: Photo(src, semantic: 'Foto chat'))),
  );
}

/// Kartu itinerary yang dibagikan di chat. Diketuk untuk membuka itinerary-nya.
class SharedItineraryCard extends StatelessWidget {
  const SharedItineraryCard(this.it, {super.key});
  final SharedItinerary it;

  @override
  Widget build(BuildContext context) {
    // Salinan username di pesan bisa milik akun yang sudah dihapus: kalau itinerary-nya termuat, ikuti creator-nya.
    final c = AppScope.of(context).itineraries.where((x) => x.id == it.id).firstOrNull?.creator;
    final by = c == null ? it.handle : handleOrName(c.id, it.handle, c.name);
    return _card(context, by);
  }

  Widget _card(BuildContext context, String by) => Tap(
    radius: 14,
    label: 'Itinerary ${it.title}, ${it.city}, ${it.days} hari${by.isEmpty ? '' : ', oleh $by'}. Ketuk untuk membuka.',
    onTap: () {
      final app = AppScope.read(context);
      final found = app.itineraries.where((x) => x.id == it.id).firstOrNull;
      if (found == null) {
        showNgSnack(context, 'Itinerary ini sudah tidak tersedia.');
        return;
      }
      openItinerary(context, found);
    },
    child: ExcludeSemantics(
      child: Container(
        width: 240,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Photo(it.cover, width: 240, height: 140, placeholderIcon: 'landscape'),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(it.title, style: AppText.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  MetaRow([('location_on', it.city), ('schedule', '${it.days} hari')], gap: 10),
                  const SizedBox(height: 4),
                  if (by.isNotEmpty) Text(by, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
