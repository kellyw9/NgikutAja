import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/places.dart';
import '../../widgets/ui.dart';
import '../explore/post_page.dart';
import '../places/place_page.dart';
import 'tunas_brain.dart';

/// Buka obrolan dengan Tunas.
void openTunas(BuildContext context, {TunasBrain? brain}) => push(context, TunasChatPage(brain: brain));

class _Msg {
  _Msg.user(this.text) : fromUser = true, answer = null, problem = false;
  _Msg.bot(TunasAnswer this.answer) : fromUser = false, text = answer.text, problem = false;
  _Msg.problem(this.text) : fromUser = false, answer = null, problem = true;
  final bool fromUser;
  final String text;
  final TunasAnswer? answer;
  final bool problem;

  /// Jumlah huruf yang sudah tampil (jawaban muncul seperti diketik).
  int shown = 0;
}

/// Chatbot Tunas: maskot di atas ikut berekspresi (berpikir, bicara, senang, sedih), jawaban
/// memakai data aplikasi, dan itinerary atau tempat yang disebut tampil sebagai kartu.
class TunasChatPage extends StatefulWidget {
  const TunasChatPage({super.key, this.brain});

  /// Otak chatbot. Null = Gemini lewat Firebase AI Logic.
  final TunasBrain? brain;

  @override
  State<TunasChatPage> createState() => _TunasChatPageState();
}

class _TunasChatPageState extends State<TunasChatPage> {
  late final TunasBrain _brain = widget.brain ?? GeminiBrain(AppScope.read(context));
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <_Msg>[];
  bool _waiting = false;
  MascotMood _mood = MascotMood.wave;
  Timer? _typing;
  Timer? _settle;

  /// Naik setiap "Mulai obrolan baru": jawaban dari permintaan sebelum itu diabaikan.
  int _chatId = 0;

  static const _ideas = [
    'Rekomendasi itinerary di Medan',
    'Tempat wisata murah di Danau Toba',
    'Itinerary 2 hari di bawah Rp1.000.000',
    'Trip saya berikutnya kapan?',
    'Cara adopt itinerary',
  ];

  @override
  void dispose() {
    _typing?.cancel();
    _settle?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  Future<void> _ask([String? preset]) async {
    final q = (preset ?? _input.text).trim();
    if (q.isEmpty || _waiting) return;
    _input.clear();
    setState(() => _msgs.add(_Msg.user(q)));
    await _send(q);
  }

  /// Tanya ulang pertanyaan terakhir: gelembung kendala diganti jawaban baru, pertanyaannya tidak diulang.
  void _retry() {
    if (_waiting || _msgs.isEmpty || !_msgs.last.problem) return;
    final last = _msgs.lastWhere((x) => x.fromUser, orElse: () => _Msg.user(''));
    if (last.text.isEmpty) return;
    setState(() => _msgs.removeLast());
    _send(last.text);
  }

  Future<void> _send(String q) async {
    _settle?.cancel();
    final chat = _chatId;
    setState(() {
      _waiting = true;
      _mood = MascotMood.thinking;
    });
    _toBottom();
    try {
      final a = await _brain.ask(q);
      if (!mounted || chat != _chatId) return;
      final m = _Msg.bot(a);
      setState(() {
        _msgs.add(m);
        _waiting = false;
        _mood = MascotMood.talking;
      });
      _reveal(m);
    } on TunasProblem catch (e) {
      if (!mounted || chat != _chatId) return;
      setState(() {
        _msgs.add(_Msg.problem(e.message));
        _waiting = false;
        _mood = MascotMood.sad;
      });
      _toBottom();
    }
  }

  /// Jawaban tampil sedikit demi sedikit selama Tunas "bicara", lalu Tunas senang dan kembali tenang.
  void _reveal(_Msg m) {
    _typing?.cancel();
    if (reduceMotion(context)) {
      m.shown = m.text.length;
      _done();
      return;
    }
    _typing = Timer.periodic(const Duration(milliseconds: 24), (t) {
      if (!mounted) return t.cancel();
      setState(() => m.shown = (m.shown + 3).clamp(0, m.text.length));
      if (m.shown % 60 < 3) _toBottom();
      if (m.shown >= m.text.length) {
        t.cancel();
        _done();
      }
    });
  }

  void _done() {
    setState(() => _mood = MascotMood.happy);
    _toBottom();
    _settle = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _mood = MascotMood.idle);
    });
  }

  /// Obrolan baru: permintaan yang masih berjalan tidak lagi menulis ke obrolan ini, dan Tunas langsung
  /// siap ditanya lagi (tidak menunggu jawaban lama).
  void _restart() {
    _typing?.cancel();
    _settle?.cancel();
    _chatId++;
    _brain.reset();
    setState(() {
      _msgs.clear();
      _waiting = false;
      _mood = MascotMood.wave;
    });
  }

  String get _status => switch (_mood) {
    MascotMood.thinking => 'Tunas sedang mencari di data NgikutAja...',
    MascotMood.talking => 'Tunas menjawab',
    MascotMood.sad => 'Ups, ada kendala',
    _ => _msgs.isEmpty ? 'Hai! Aku Tunas, pemandu liburanmu.' : 'Mau tanya apa lagi?',
  };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: 'Tanya Tunas',
        sub: 'Pemandu liburan NgikutAja',
        actions: [if (_msgs.isNotEmpty) IconBtn('sync', label: 'Mulai obrolan baru', onTap: _restart)],
      ),
      body: Column(
        children: [
          // Tunas selalu terlihat dan berekspresi mengikuti obrolan.
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 4),
            child: Row(
              children: [
                Mascot(mood: _mood, size: _msgs.isEmpty ? 96 : 58, onTap: () => setState(() {})),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(liveRegion: true, child: Text(_status, style: _msgs.isEmpty ? AppText.title : AppText.bodyStrong)),
                ),
              ],
            ),
          ),
          Expanded(
            child: _msgs.isEmpty
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
                    children: [
                      Text('Tanya apa saja soal liburan: rekomendasi itinerary, tempat wisata dan harga tiketnya, atau trip kamu.', style: AppText.body.muted),
                      const SizedBox(height: 16),
                      Wrap(spacing: 8, runSpacing: 8, children: [for (final i in _ideas) NgChip(i, onTap: () => _ask(i))]),
                    ],
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
                    itemCount: _msgs.length + (_waiting ? 1 : 0),
                    itemBuilder: (_, i) => i == _msgs.length ? const _Thinking() : _bubble(app, _msgs[i]),
                  ),
          ),
          Material(
            color: AppColors.surface,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 8, 8, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _input,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _ask(),
                            style: AppText.body,
                            decoration: InputDecoration(
                              hintText: 'Tanya Tunas...',
                              hintStyle: AppText.body.muted,
                              filled: true,
                              fillColor: AppColors.sunk,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          label: 'Kirim pertanyaan',
                          child: Material(
                            color: _waiting ? AppColors.control : AppColors.ink,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: _waiting ? null : _ask,
                              child: const SizedBox.square(
                                dimension: 44,
                                child: Center(child: AppIcon('arrow_forward', size: 20, color: AppColors.white)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tunas memakai Gemini dari Google. Pertanyaanmu dan data yang dibutuhkan untuk menjawab dikirim ke Google.',
                      style: AppText.small.muted,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(AppState app, _Msg m) {
    if (m.fromUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(top: 10, left: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Text(m.text, style: AppText.body.c(AppColors.white)),
        ),
      );
    }
    final a = m.answer;
    final finished = m.problem || m.shown >= m.text.length;
    final itins = [for (final id in a?.itineraryIds ?? const <String>[]) ...app.itineraries.where((x) => x.id == id)];
    final places = [for (final id in a?.placeIds ?? const <String>[]) ?placeById(id)];
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 10, right: 32),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: m.problem ? AppColors.negativePale : AppColors.surface,
          border: Border.all(color: m.problem ? AppColors.negative.withValues(alpha: .3) : AppColors.line),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(4),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.problem ? m.text : m.text.substring(0, m.shown), style: AppText.body.c(m.problem ? AppColors.negativeInk : AppColors.ink)),
            // Hanya kendala terakhir yang bisa dicoba lagi; yang lama sudah tertimpa pertanyaan baru.
            if (m.problem && identical(m, _msgs.last) && !_waiting) ...[
              const SizedBox(height: 6),
              TextLink('Coba lagi', onTap: _retry),
            ],
            if (finished && itins.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final it in itins)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  // Kartu jadi tombol tersendiri, tidak tergabung dengan teks jawaban.
                  child: Semantics(
                    container: true,
                    child: Tap(
                      onTap: () => openPost(context, it),
                      radius: AppRadius.inner,
                      label: 'Buka itinerary ${it.title}',
                      child: Row(
                        children: [
                          Photo(it.cover, width: 48, height: 48, radius: AppRadius.inner, placeholderIcon: 'landscape'),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(it.title, style: AppText.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
                                Text('${it.days} hari, ${it.places} tempat', style: AppText.small.muted),
                              ],
                            ),
                          ),
                          const AppIcon('chevron_right', size: 20, color: AppColors.muted),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
            if (finished && places.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in places)
                    Semantics(
                      container: true,
                      child: NgChip(
                        p.name,
                        icon: 'location_on',
                        onTap: () => push(context, PlacePage(place: p)),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Gelembung "sedang mengetik" selama Tunas mencari jawaban.
class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Semantics(
        label: 'Tunas sedang berpikir',
        child: const SpinIcon(size: 18, color: AppColors.muted),
      ),
    ),
  );
}
