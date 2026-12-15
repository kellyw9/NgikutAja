import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../data/places.dart';
import '../../widgets/ui.dart';
import '../service/location_service.dart';
import '../service/weather_api.dart';
import 'story_music.dart';

/// Rasio bingkai cerita (tegak 9:16). Posisi hiasan disimpan relatif terhadap bingkai ini,
/// jadi tampil di tempat yang sama di HP mana pun.
const storyAspect = 9 / 16;

/// Warna teks dan latar cerita teks: dari palet NgikutAja ditambah putih dan hitam.
const storyTextColors = [0xFFFFFFFF, 0xFF0C4A57, 0xFF258C9B, 0xFFFEBF12, 0xFFC4242A, 0xFF1E6B44, 0xFF000000];
const storyBackgrounds = [0xFF0C4A57, 0xFF258C9B, 0xFF176975, 0xFF1E6B44, 0xFFC4242A, 0xFF4A6569];

const _shadow = [Shadow(color: Color(0x80000000), blurRadius: 6)];

/// Tanggapan penonton untuk stiker interaktif. Null = tampilan pratinjau (editor).
class StoryActions {
  const StoryActions({
    required this.votes,
    required this.myPoll,
    required this.mySlider,
    required this.onPoll,
    required this.onSlider,
    required this.onAnswer,
    required this.onOpen,
    required this.onHold,
    this.paused,
    this.onMusicOpen,
    this.onMusicStart,
  });
  final List<StoryVote> votes;
  final int? myPoll;
  final double? mySlider;
  final void Function(int option) onPoll;
  final void Function(double value) onSlider;
  final VoidCallback onAnswer;

  /// Ketuk stiker lokasi, sebut, tagar, atau itinerary.
  final void Function(StoryItem item) onOpen;

  /// Jeda pemutar selama menyentuh stiker (geser slider).
  final void Function(bool hold) onHold;

  /// True selama cerita dijeda (ditahan, lembar terbuka): musik ikut berhenti.
  final ValueListenable<bool>? paused;

  /// Stiker musik diketuk dan pemutarnya dibuka.
  final VoidCallback? onMusicOpen;

  /// Lagu di stiker musik mulai berjalan.
  final VoidCallback? onMusicStart;
}

/// Satu hiasan cerita, digambar dengan ukuran relatif terhadap lebar bingkai [w].
class StoryItemView extends StatelessWidget {
  const StoryItemView(this.item, {super.key, required this.w, this.actions});
  final StoryItem item;
  final double w;
  final StoryActions? actions;

  Widget _card(Widget child, {Color color = AppColors.surface}) => Container(
    constraints: BoxConstraints(maxWidth: w * .72),
    padding: EdgeInsets.all(w * .035),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(w * .04), boxShadow: kFloatShadow),
    child: child,
  );

  Widget _pill(String icon, String text, {Color fg = AppColors.ink}) => Container(
    padding: EdgeInsets.symmetric(horizontal: w * .035, vertical: w * .02),
    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(w * .03), boxShadow: kFloatShadow),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: w * .055, color: fg),
        SizedBox(width: w * .015),
        Flexible(
          child: Text(text, style: AppText.bodyStrong.copyWith(fontSize: w * .045, color: fg), maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );

  Widget _tappable(Widget child) => actions == null ? child : GestureDetector(onTap: () => actions!.onOpen(item), child: child);

  @override
  Widget build(BuildContext context) {
    final it = item;
    final small = AppText.small.copyWith(fontSize: w * .034);
    final strong = AppText.bodyStrong.copyWith(fontSize: w * .045);
    switch (it.type) {
      case 'text':
        final color = Color((it.data['color'] as num?)?.toInt() ?? 0xFFFFFFFF);
        final bg = it.data['bg'] == true;
        final fg = bg ? (color.computeLuminance() > .5 ? AppColors.ink : AppColors.white) : color;
        return Container(
          constraints: BoxConstraints(maxWidth: w * .86),
          padding: bg ? EdgeInsets.symmetric(horizontal: w * .03, vertical: w * .015) : EdgeInsets.zero,
          decoration: bg ? BoxDecoration(color: color, borderRadius: BorderRadius.circular(w * .02)) : null,
          child: Text(
            it.str('text'),
            textAlign: TextAlign.center,
            style: AppText.h1.copyWith(fontSize: w * .075, color: fg, shadows: bg ? null : _shadow),
          ),
        );
      case 'location':
        return _tappable(_pill('location_on', it.str('place'), fg: AppColors.primaryStrong));
      case 'mention':
        // Akun yang sudah dihapus: username lamanya tidak ditampilkan.
        return _tappable(_pill('alternate_email', accountDeleted(it.str('uid')) ? 'Akun dihapus' : it.str('name')));
      case 'hashtag':
        return _tappable(_pill('sell', it.str('tag'), fg: AppColors.primaryStrong));
      case 'time':
        return Text(it.str('text'), style: AppText.display.copyWith(fontSize: w * .14, color: AppColors.white, shadows: _shadow));
      case 'emoji':
        return Text(it.str('emoji'), style: TextStyle(fontSize: w * .18));
      case 'music':
        // Kunci per hiasan: pindah cerita membuat pemutar baru, bukan memakai yang lama.
        return MusicSticker(it, key: ObjectKey(it), w: w, paused: actions?.paused, onOpen: actions?.onMusicOpen, onStart: actions?.onMusicStart, onHold: actions?.onHold);
      case 'weather':
        return _card(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(it.str('icon').isEmpty ? 'cloud' : it.str('icon'), size: w * .1),
              SizedBox(width: w * .025),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(it.str('temp'), style: AppText.h1.copyWith(fontSize: w * .07)),
                  Text(it.str('label'), style: small),
                ],
              ),
            ],
          ),
        );
      case 'countdown':
        return _card(_Countdown(title: it.str('title'), at: DateTime.fromMillisecondsSinceEpoch((it.data['at'] as num?)?.toInt() ?? 0), w: w));
      case 'itinerary':
        return _tappable(
          _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon('map', size: w * .05, color: AppColors.primaryStrong),
                    SizedBox(width: w * .015),
                    Text('Itinerary', style: small.c(AppColors.primaryStrong)),
                  ],
                ),
                SizedBox(height: w * .01),
                Text(it.str('title'), style: strong, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text('${it.str('city')}, ${it.str('days')} hari', style: small.muted),
              ],
            ),
          ),
        );
      case 'question':
        return GestureDetector(
          onTap: actions?.onAnswer,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: w * .72),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(w * .035),
                  decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.vertical(top: Radius.circular(w * .04))),
                  child: Text(it.str('prompt'), textAlign: TextAlign.center, style: strong.c(AppColors.white)),
                ),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(w * .035),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(w * .04)),
                    boxShadow: kFloatShadow,
                  ),
                  child: Text('Ketuk untuk menjawab', textAlign: TextAlign.center, style: small.muted),
                ),
              ],
            ),
          ),
        );
      case 'poll':
        return _card(_Poll(item: it, w: w, actions: actions));
      case 'slider':
        return _card(_Slider(item: it, w: w, actions: actions));
    }
    return const SizedBox.shrink();
  }
}

/// Polling dua pilihan. Setelah memilih (atau untuk pemiliknya), persentase tampil.
class _Poll extends StatelessWidget {
  const _Poll({required this.item, required this.w, this.actions});
  final StoryItem item;
  final double w;
  final StoryActions? actions;

  @override
  Widget build(BuildContext context) {
    final options = [for (final o in (item.data['options'] as List?) ?? const ['Ya', 'Tidak']) '$o'];
    final votes = actions?.votes.where((v) => v.poll != null).toList() ?? const [];
    final mine = actions?.myPoll;
    final show = mine != null;
    final total = votes.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(item.str('question'), textAlign: TextAlign.center, style: AppText.bodyStrong.copyWith(fontSize: w * .045)),
        SizedBox(height: w * .025),
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) SizedBox(height: w * .02),
          Semantics(
            button: true,
            selected: mine == i,
            label: show ? '${options[i]}, ${total == 0 ? 0 : (votes.where((v) => v.poll == i).length * 100 / total).round()} persen' : 'Pilih ${options[i]}',
            child: GestureDetector(
              onTap: actions == null ? null : () => actions!.onPoll(i),
              child: Container(
                height: w * .11,
                decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(w * .025)),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  children: [
                    if (show)
                      FractionallySizedBox(
                        widthFactor: total == 0 ? 0 : votes.where((v) => v.poll == i).length / total,
                        child: Container(color: mine == i ? AppColors.tealPale : AppColors.line),
                      ),
                    Center(
                      child: ExcludeSemantics(
                        child: Text(
                          show ? '${options[i]}  ${total == 0 ? 0 : (votes.where((v) => v.poll == i).length * 100 / total).round()}%' : options[i],
                          style: AppText.bodyStrong.copyWith(fontSize: w * .042),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Slider emoji: geser emoji di garis; setelah menggeser, rata-rata semua penonton tampil.
class _Slider extends StatefulWidget {
  const _Slider({required this.item, required this.w, this.actions});
  final StoryItem item;
  final double w;
  final StoryActions? actions;

  @override
  State<_Slider> createState() => _SliderState();
}

class _SliderState extends State<_Slider> {
  double? drag;

  @override
  Widget build(BuildContext context) {
    final w = widget.w;
    final a = widget.actions;
    final values = a?.votes.map((v) => v.slider).whereType<double>().toList() ?? const <double>[];
    final avg = values.isEmpty ? null : values.reduce((x, y) => x + y) / values.length;
    final value = drag ?? a?.mySlider ?? .3;
    final emoji = widget.item.str('emoji').isEmpty ? '😍' : widget.item.str('emoji');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.item.str('question'), textAlign: TextAlign.center, style: AppText.bodyStrong.copyWith(fontSize: w * .045)),
        SizedBox(height: w * .03),
        LayoutBuilder(
          builder: (_, c) {
            final width = c.maxWidth.isFinite ? c.maxWidth : w * .6;
            void set(double dx) => setState(() => drag = (dx / width).clamp(0.0, 1.0));
            return Semantics(
              slider: true,
              value: '${(value * 100).round()} persen',
              label: widget.item.str('question'),
              child: GestureDetector(
                onHorizontalDragStart: a == null ? null : (d) {
                  a.onHold(true);
                  set(d.localPosition.dx);
                },
                onHorizontalDragUpdate: a == null ? null : (d) => set(d.localPosition.dx),
                onHorizontalDragEnd: a == null
                    ? null
                    : (_) {
                        a.onHold(false);
                        if (drag != null) a.onSlider(drag!);
                      },
                child: SizedBox(
                  width: width,
                  height: w * .12,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    clipBehavior: Clip.none,
                    children: [
                      Container(height: w * .02, decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(w * .01))),
                      FractionallySizedBox(
                        widthFactor: value,
                        child: Container(height: w * .02, decoration: BoxDecoration(color: AppColors.teal, borderRadius: BorderRadius.circular(w * .01))),
                      ),
                      // Rata-rata penonton, setelah akun ini ikut menggeser.
                      if (avg != null && a?.mySlider != null)
                        Positioned(
                          left: avg * width - w * .02,
                          child: Container(
                            width: w * .04,
                            height: w * .04,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.ink, border: Border.all(color: AppColors.white, width: 2)),
                          ),
                        ),
                      Positioned(
                        left: value * width - w * .05,
                        child: Text(emoji, style: TextStyle(fontSize: w * .09)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        if (avg != null && a?.mySlider != null) Text('Rata-rata ${values.length} orang', style: AppText.small.copyWith(fontSize: w * .03).muted),
      ],
    );
  }
}

/// Hitung mundur ke satu tanggal (misalnya berangkat trip), diperbarui tiap detik.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.title, required this.at, required this.w});
  final String title;
  final DateTime at;
  final double w;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _t;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.w;
    final left = widget.at.difference(DateTime.now());
    String two(int n) => n.toString().padLeft(2, '0');
    final text = left.isNegative
        ? 'Sudah tiba'
        : '${left.inDays > 0 ? '${left.inDays} hari ' : ''}${two(left.inHours % 24)}:${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.title, textAlign: TextAlign.center, style: AppText.bodyStrong.copyWith(fontSize: w * .042)),
        SizedBox(height: w * .015),
        Text(text, style: AppText.h1.copyWith(fontSize: w * .07, color: AppColors.primaryStrong)),
        Text(dateLong(widget.at), style: AppText.small.copyWith(fontSize: w * .03).muted),
      ],
    );
  }
}

/// Laci stiker: cari, lalu pilih. Stiker yang butuh isian menanyakannya dulu.
Future<StoryItem?> pickSticker(BuildContext context) async {
  final kinds = <(String, String, String)>[
    ('location', 'location_on', 'Lokasi'),
    ('mention', 'alternate_email', 'Sebut'),
    ('itinerary', 'map', 'Itinerary'),
    ('question', 'help', 'Pertanyaan'),
    ('poll', 'bar_chart', 'Polling'),
    ('slider', 'favorite', 'Slider emoji'),
    ('countdown', 'timer', 'Hitung mundur'),
    ('weather', 'partly_cloudy_day', 'Cuaca'),
    ('time', 'schedule', 'Jam'),
    ('hashtag', 'sell', 'Tagar'),
    ('emoji', 'mood', 'Emoji'),
    ('music', 'music_note', 'Musik'),
  ];
  final kind = await showNgSheet<String>(
    context,
    title: 'Stiker',
    builder: (ctx) => _StickerTray(kinds: kinds),
  );
  if (kind == null || !context.mounted) return null;
  return configureSticker(context, kind);
}

class _StickerTray extends StatefulWidget {
  const _StickerTray({required this.kinds});
  final List<(String, String, String)> kinds;

  @override
  State<_StickerTray> createState() => _StickerTrayState();
}

class _StickerTrayState extends State<_StickerTray> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.kinds.where((k) => k.$3.toLowerCase().contains(q.toLowerCase())).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(22)),
          child: Row(
            children: [
              const AppIcon('search', size: 20, color: AppColors.muted),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  style: AppText.body,
                  onChanged: (v) => setState(() => q = v.trim()),
                  decoration: InputDecoration.collapsed(hintText: 'Cari stiker', hintStyle: AppText.body.muted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            for (final (kind, icon, label) in list)
              Semantics(
                button: true,
                label: 'Stiker $label',
                child: InkWell(
                  onTap: () => Navigator.pop(context, kind),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.line)),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [AppIcon(icon, size: 20, color: AppColors.primaryStrong), const SizedBox(width: 6), Text(label, style: AppText.bodyStrong)],
                      ),
                    ),
                  ),
                ),
              ),
            if (list.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text('Tidak ada stiker dengan nama itu.', style: AppText.body.muted)),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Isian tiap stiker. Mengembalikan hiasan siap pasang, atau null kalau dibatalkan.
Future<StoryItem?> configureSticker(BuildContext context, String kind) async {
  final app = AppScope.read(context);
  switch (kind) {
    case 'music':
      return pickMusic(context);
    case 'time':
      final now = DateTime.now();
      return StoryItem(type: 'time', data: {'text': fromMinutes(now.hour * 60 + now.minute)});
    case 'emoji':
      final e = await _pickFrom(context, 'Emoji', ['😍', '😂', '🔥', '🥰', '😮', '🙌', '🌄', '🏝️', '🍜', '📸', '✈️', '🎒']);
      return e == null ? null : StoryItem(type: 'emoji', data: {'emoji': e});
    case 'location':
      final names = {...AppState.cities.map((c) => c.name), ...placeCatalog.map((p) => p.name)}.toList();
      final p = await _pickFrom(context, 'Lokasi', names, search: true);
      return p == null ? null : StoryItem(type: 'location', data: {'place': p});
    case 'mention':
      if (app.friends.isEmpty) {
        showNgSnack(context, 'Tambahkan teman dulu untuk menyebut mereka di cerita.');
        return null;
      }
      final f = await _pickFrom(context, 'Sebut teman', [for (final p in app.friends) p.name]);
      final p = app.friends.where((x) => x.name == f).firstOrNull;
      return p == null ? null : StoryItem(type: 'mention', data: {'uid': p.id, 'name': p.handle.isEmpty ? p.name : p.handle});
    case 'itinerary':
      final list = [...app.mine, ...app.itineraries.where((x) => app.wishlist.contains(x.id)), ...app.trending()];
      final unique = <String, Itinerary>{for (final x in list) x.id: x};
      final t = await _pickFrom(context, 'Itinerary', [for (final x in unique.values) x.title], search: true);
      final it = unique.values.where((x) => x.title == t).firstOrNull;
      return it == null ? null : StoryItem(type: 'itinerary', data: {'id': it.id, 'title': it.title, 'city': it.city, 'days': it.days});
    case 'hashtag':
      final t = await _askText(context, 'Tagar', 'Misal: kulinermedan');
      if (t == null) return null;
      final tag = t.replaceAll(RegExp(r'[\s#]'), '');
      return tag.isEmpty ? null : StoryItem(type: 'hashtag', data: {'tag': '#$tag'});
    case 'question':
      final t = await _askText(context, 'Pertanyaan', 'Tanya aku sesuatu', initial: 'Tanya aku sesuatu');
      return t == null ? null : StoryItem(type: 'question', data: {'prompt': t});
    case 'poll':
      final q = await _askText(context, 'Polling', 'Pertanyaan', initial: 'Ikut trip ini?');
      if (q == null || !context.mounted) return null;
      final a = await _askText(context, 'Pilihan pertama', 'Pilihan', initial: 'Ikut');
      if (a == null || !context.mounted) return null;
      final b = await _askText(context, 'Pilihan kedua', 'Pilihan', initial: 'Lain kali');
      return b == null ? null : StoryItem(type: 'poll', data: {'question': q, 'options': [a, b]});
    case 'slider':
      final q = await _askText(context, 'Slider emoji', 'Pertanyaan', initial: 'Seberapa pengen ke sini?');
      if (q == null || !context.mounted) return null;
      final e = await _pickFrom(context, 'Emoji slider', ['😍', '😂', '😀', '🔥', '😡', '😱', '😢', '🙌']);
      return e == null ? null : StoryItem(type: 'slider', data: {'question': q, 'emoji': e});
    case 'countdown':
      final title = await _askText(context, 'Hitung mundur', 'Judul', initial: app.trips.isEmpty ? 'Berangkat liburan' : 'Berangkat ke ${app.trips.first.city}');
      if (title == null || !context.mounted) return null;
      final now = DateTime.now();
      final upcoming = app.trips.map((t) => t.start).whereType<DateTime>().where((d) => d.isAfter(now)).toList()..sort();
      final date = await showDatePicker(
        context: context,
        initialDate: upcoming.isEmpty ? now.add(const Duration(days: 7)) : upcoming.first,
        firstDate: now,
        lastDate: now.add(const Duration(days: 365 * 2)),
      );
      return date == null ? null : StoryItem(type: 'countdown', data: {'title': title, 'at': date.millisecondsSinceEpoch});
    case 'weather':
      final fix = await locationSource.current();
      if (fix.status != LocStatus.ok) {
        if (context.mounted) showNgSnack(context, 'Lokasi belum terbaca. Izinkan lokasi untuk stiker cuaca.', kind: SnackKind.error);
        return null;
      }
      try {
        final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
        final days = await dailyForecast(fix.lat!, fix.lng!, from: today, to: today, today: today);
        if (days.isEmpty) throw StateError('kosong');
        final d = days.first;
        return StoryItem(type: 'weather', data: {'temp': '${(d.tempMax ?? 0).round()}°C', 'label': d.label, 'icon': d.icon});
      } catch (e) {
        if (context.mounted) showNgSnack(context, 'Cuaca belum bisa dimuat. Cek koneksi internet.', kind: SnackKind.error);
        return null;
      }
  }
  return null;
}

/// Pilih satu dari daftar (dengan kolom cari untuk daftar panjang).
Future<String?> _pickFrom(BuildContext context, String title, List<String> options, {bool search = false}) => showNgSheet<String>(
  context,
  title: title,
  scroll: true,
  builder: (ctx) => _PickList(options: options, search: search),
);

class _PickList extends StatefulWidget {
  const _PickList({required this.options, required this.search});
  final List<String> options;
  final bool search;

  @override
  State<_PickList> createState() => _PickListState();
}

class _PickListState extends State<_PickList> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final emojiOnly = widget.options.every((o) => o.runes.length <= 2);
    final list = widget.options.where((o) => o.toLowerCase().contains(q.toLowerCase())).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.search) ...[
          NgField(hint: 'Cari', onChanged: (v) => setState(() => q = v.trim())),
          const SizedBox(height: 8),
        ],
        if (emojiOnly)
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final e in list)
                Semantics(
                  button: true,
                  label: e,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => Navigator.pop(context, e),
                    child: SizedBox.square(dimension: 52, child: Center(child: Text(e, style: const TextStyle(fontSize: 30)))),
                  ),
                ),
            ],
          )
        else
          for (final o in list.take(40)) ListRow(title: o, trailing: null, padH: 0, onTap: () => Navigator.pop(context, o)),
      ],
    );
  }
}

/// Minta satu baris teks.
Future<String?> _askText(BuildContext context, String title, String hint, {String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showNgSheet<String>(
    context,
    title: title,
    dispose: [c],
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NgField(controller: c, hint: hint, autofocus: true),
        const SizedBox(height: 12),
        NgButton(
          'Pasang',
          expand: true,
          onPressed: () {
            final t = c.text.trim();
            if (t.isNotEmpty) Navigator.pop(ctx, t);
          },
        ),
      ],
    ),
  );
}
