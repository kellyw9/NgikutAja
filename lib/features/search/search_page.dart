import 'dart:async';

import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../../data/places.dart';
import '../explore/creator_profile_page.dart';
import '../explore/itinerary_detail_page.dart';
import '../places/place_page.dart';

/// Tempat di katalog yang namanya, kotanya, atau provinsinya cocok dengan kata kunci.
List<Place> placesMatching(String q) {
  final t = q.trim().toLowerCase();
  if (t.isEmpty) return const [];
  return placeCatalog
      .where((p) => p.name.toLowerCase().contains(t) || p.city.toLowerCase().contains(t) || p.region.toLowerCase().contains(t) || t.contains(p.city.toLowerCase()))
      .toList();
}

class SearchRequest {
  SearchRequest(this.query, {this.mode});
  final String query;

  /// 'Kota', 'Itinerary', atau 'Akun'. Null = tidak diubah.
  final String? mode;
}

/// Permintaan pencarian dari halaman lain (misalnya kartu kota di Explore).
final searchRequest = ValueNotifier<SearchRequest?>(null);

const _maxBudget = 5000000.0;
const _durations = ['1 hari', '2–3 hari', '4–5 hari', '> 5 hari'];
const _ratings = ['3+', '4+', '4,5+'];
const _prices = ['Gratis', 'Berbayar'];
const _sorts = ['Relevan', 'Rating tertinggi', 'Paling banyak diadopsi', 'Estimasi termurah'];

class SearchFilter {
  String? duration;
  RangeValues budget = const RangeValues(0, _maxBudget);
  String? rating;

  /// 'Gratis', 'Berbayar', atau null (semua).
  String? price;

  bool get budgetOn => budget.start > 0 || budget.end < _maxBudget;
  int get count => [duration != null, budgetOn, rating != null, price != null].where((x) => x).length;

  SearchFilter copy() => SearchFilter()
    ..duration = duration
    ..budget = budget
    ..rating = rating
    ..price = price;

  bool match(Itinerary it) {
    if (price == 'Gratis' && it.isPaid) return false;
    if (price == 'Berbayar' && !it.isPaid) return false;
    final d = it.days;
    if (duration == '1 hari' && d != 1) return false;
    if (duration == '2–3 hari' && (d < 2 || d > 3)) return false;
    if (duration == '4–5 hari' && (d < 4 || d > 5)) return false;
    if (duration == '> 5 hari' && d <= 5) return false;
    if (budgetOn) {
      final e = it.estimate;
      if (e == null || e < budget.start || e > budget.end) return false;
    }
    final min = switch (rating) {
      '3+' => 3.0,
      '4+' => 4.0,
      '4,5+' => 4.5,
      _ => null,
    };
    if (min != null && (it.rating ?? 0) < min) return false;
    return true;
  }
}

/// 3.1 sampai 3.3: Pencarian, mengetik, hasil, kosong. Filter di bottom sheet (3.2).
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final input = TextEditingController();
  final focus = FocusNode();
  String mode = 'Kota';
  String? submitted;
  SearchFilter filter = SearchFilter();
  String sort = 'Relevan';

  @override
  void initState() {
    super.initState();
    focus.addListener(() => setState(() {}));
    searchRequest.addListener(_onRequest);
  }

  void _onRequest() {
    final r = searchRequest.value;
    if (r == null) return;
    searchRequest.value = null;
    if (r.mode != null) setState(() => mode = r.mode!);
    if (r.query.isEmpty) {
      setState(() {
        submitted = null;
        input.clear();
      });
      // Dari tombol "Cari creator": langsung siap mengetik nama atau username.
      if (r.mode == 'Akun') focus.requestFocus();
    } else {
      _submit(r.query);
    }
  }

  @override
  void dispose() {
    searchRequest.removeListener(_onRequest);
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void _submit(String q) {
    final v = q.trim();
    if (v.isEmpty) return;
    input.text = v;
    focus.unfocus();
    AppScope.read(context).addRecent(v);
    setState(() => submitted = v);
  }

  bool _matchQuery(Itinerary it, String q) {
    final s = q.toLowerCase();
    final inPlace =
        it.city.toLowerCase().contains(s) || it.region.toLowerCase().contains(s) || (s.contains('toba') && it.title.toLowerCase().contains('toba'));
    final inTitle =
        it.title.toLowerCase().contains(s) ||
        // Username akun yang sudah dihapus tidak ikut dicocokkan (bisa sudah dipakai akun baru).
        shownHandle(it.creator.id, it.creator.handle).toLowerCase().contains(s) ||
        it.tags.any((t) => t.toLowerCase().contains(s));
    return mode == 'Kota' ? inPlace || inTitle : inTitle || inPlace;
  }

  List<Itinerary> results(AppState app, String q, [SearchFilter? f]) {
    final list = app.itineraries.where((x) => !x.isDraft && _matchQuery(x, q) && (f ?? filter).match(x)).toList();
    switch (sort) {
      case 'Rating tertinggi':
        list.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
      case 'Paling banyak diadopsi':
        list.sort((a, b) => b.adopted.compareTo(a.adopted));
      case 'Estimasi termurah':
        // Itinerary tanpa estimasi ditaruh paling bawah.
        list.sort((a, b) => (a.estimate ?? 1 << 40).compareTo(b.estimate ?? 1 << 40));
      default:
        // relevan: judul yang memuat kata kunci didahulukan, lalu yang paling banyak diadopsi
        int score(Itinerary x) => (x.title.toLowerCase().contains(q.toLowerCase()) ? 10000 : 0) + x.adopted;
        list.sort((a, b) => score(b).compareTo(score(a)));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final typing = focus.hasFocus && input.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TabHeader('Cari'),
        _searchRow(),
        // Tab muncul saat mencari (dan tetap di hasil), supaya kata kunci yang sama bisa dicari sebagai
        // kota, itinerary, atau akun. Saat tidak mencari, halaman ini untuk jelajah.
        if (focus.hasFocus || submitted != null || input.text.isNotEmpty)
          TabStrip(items: const ['Kota', 'Itinerary', 'Akun'], active: mode, onChanged: (m) => setState(() => mode = m)),
        Expanded(
          child: mode == 'Akun' && (typing || submitted != null)
              ? PeopleResults(query: typing ? input.text.trim() : submitted!)
              : typing
              ? _suggestions(app)
              : (submitted == null ? (focus.hasFocus ? _idle(app) : _discover(app)) : _results(app, submitted!)),
        ),
      ],
    );
  }

  Widget _searchRow() => Padding(
    padding: const EdgeInsets.fromLTRB(kMargin, 6, kMargin, 10),
    child: Row(
      children: [
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.only(left: 12, right: 4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.control),
              border: Border.all(color: focus.hasFocus ? AppColors.ink : AppColors.control, width: focus.hasFocus ? 2 : 1),
            ),
            child: Row(
              children: [
                const AppIcon('search', size: 20, color: AppColors.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: input,
                    focusNode: focus,
                    style: AppText.body,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _submit,
                    decoration: InputDecoration.collapsed(hintText: 'Cari kota, itinerary, atau akun', hintStyle: AppText.body.muted),
                  ),
                ),
                if (input.text.isNotEmpty)
                  IconBtn(
                    'close',
                    label: 'Hapus kata kunci',
                    size: 40,
                    iconSize: 18,
                    color: AppColors.muted,
                    onTap: () {
                      input.clear();
                      setState(() => submitted = null);
                      focus.requestFocus();
                    },
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Stack(
          clipBehavior: Clip.none,
          children: [
            IconBtn(
              'tune',
              label: filter.count > 0 ? 'Filter, ${filter.count} aktif' : 'Filter',
              size: 48,
              bg: AppColors.surface,
              stroke: AppColors.control,
              onTap: _openFilter,
            ),
            if (filter.count > 0)
              Positioned(
                left: 30,
                top: -2,
                child: IgnorePointer(
                  child: Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(4)),
                    child: Text('${filter.count}', style: AppText.smallStrong.white),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  /// Jelajah (kolom cari tidak aktif): kota populer, tempat wisata, dan itinerary trending.
  Widget _discover(AppState app) => ListView(
    padding: const EdgeInsets.only(top: 4, bottom: 24),
    children: [
      SizedBox(
        height: 100,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final c in AppState.cities)
              StoryCircle(
                label: c.name,
                photo: c.photo,
                semantic: '${c.name}, ${app.cityCount(c) == 0 ? 'belum ada itinerary' : '${app.cityCount(c)} itinerary'}',
                onTap: () => _submit(c.name),
              ),
          ],
        ),
      ),
      ListRow(
        icon: 'local_activity',
        title: 'Tempat wisata dan tiket masuk',
        sub: 'Jam buka, info, dan tiket di ${placeCatalog.length} tempat',
        onTap: () => push(context, const PlacesPage()),
      ),
      const SizedBox(height: 16),
      const SectionHead('Trending'),
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: TileGrid(app.trending(), onTap: (it) => openItinerary(context, it)),
      ),
    ],
  );

  /// Kolom cari diketuk tapi belum diisi: riwayat pencarian dan kota populer.
  Widget _idle(AppState app) => ListView(
    padding: const EdgeInsets.only(top: 8, bottom: 24),
    children: [
      if (app.recentSearches.isNotEmpty) ...[
        SectionHead('Pencarian terakhir', action: 'Hapus', onAction: app.clearRecent),
        const SizedBox(height: 8),
        for (final q in app.recentSearches)
          Tap(
            onTap: () => _submit(q),
            child: SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.only(left: kMargin, right: 8),
                child: Row(
                  children: [
                    const AppIcon('history', size: 20, color: AppColors.muted),
                    const SizedBox(width: 12),
                    Expanded(child: Text(q, style: AppText.body)),
                    IconBtn(
                      'close',
                      label: 'Hapus $q dari riwayat',
                      size: 40,
                      iconSize: 18,
                      color: AppColors.muted,
                      onTap: () => app.removeRecent(q),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
      ],
      const SectionHead('Kota populer'),
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final c in AppState.cities) NgChip(c.name, icon: 'location_on', onTap: () => _submit(c.name))],
        ),
      ),
    ],
  );

  Widget _suggestions(AppState app) {
    final q = input.text.trim().toLowerCase();
    final cities = AppState.cities.where((c) => c.name.toLowerCase().contains(q)).toList();
    final itins = app.itineraries.where((x) => !x.isDraft && x.title.toLowerCase().contains(q)).take(5).toList();
    final rows = <Widget>[
      if (mode == 'Kota')
        for (final c in cities) _suggest('location_on', c.name, 'Kota, ${app.cityCount(c)} itinerary', () => _submit(c.name)),
      for (final it in itins) _suggest('map', it.title, 'Itinerary oleh ${handleOrName(it.creator.id, it.creator.handle, it.creator.name)}', () => openItinerary(context, it)),
      for (final p in placeCatalog.where((p) => p.name.toLowerCase().contains(q)).take(3))
        _suggest('local_activity', p.name, 'Tempat wisata di ${p.city}', () => openPlace(context, p)),
      if (mode == 'Itinerary')
        for (final c in cities) _suggest('location_on', c.name, 'Kota, ${app.cityCount(c)} itinerary', () => _submit(c.name)),
    ];
    if (rows.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
        children: [Text('Tekan cari untuk melihat hasil "${input.text.trim()}".', style: AppText.body.muted)],
      );
    }
    return ListView(
      padding: const EdgeInsets.only(top: 12),
      children: [
        for (var i = 0; i < rows.length; i++) ...[if (i > 0) const NgDivider(inset: kMargin), rows[i]],
      ],
    );
  }

  Widget _suggest(String icon, String title, String sub, VoidCallback onTap) => Tap(
    onTap: onTap,
    child: SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.inner),
                border: Border.all(color: AppColors.line),
              ),
              child: AppIcon(icon, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(sub, style: AppText.small.muted),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _results(AppState app, String q) {
    final list = results(app, q);
    final places = placesMatching(q);
    final oneCity = places.map((p) => p.city).toSet().length == 1 ? places.first.city : '';
    final placeSection = places.isEmpty
        ? const <Widget>[]
        : [
            const SizedBox(height: 24),
            SectionHead(
              'Tempat wisata',
              sub: 'Info tempat dan tiket masuk',
              action: places.length > 4 ? 'Lihat semua' : null,
              onAction: () => push(context, PlacesPage(city: oneCity)),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: kMargin),
              child: BoxList(inset: 78, children: [for (final p in places.take(4)) PlaceRow(p, onTap: () => openPlace(context, p))]),
            ),
          ];
    final chips = <Widget>[
      if (filter.duration != null) NgChip(filter.duration!, selected: true, close: true, onTap: () => setState(() => filter.duration = null)),
      if (filter.budgetOn)
        NgChip(
          '${rp(filter.budget.start.round())}–${rp(filter.budget.end.round())}',
          selected: true,
          close: true,
          onTap: () => setState(() => filter.budget = const RangeValues(0, _maxBudget)),
        ),
      if (filter.rating != null) NgChip('Rating ${filter.rating}', selected: true, close: true, onTap: () => setState(() => filter.rating = null)),
      if (filter.price != null) NgChip(filter.price!, selected: true, close: true, onTap: () => setState(() => filter.price = null)),
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (chips.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 2, kMargin, 0),
            child: Wrap(spacing: 6, runSpacing: 6, children: chips),
          ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.all(kMargin),
            child: EmptyState(
              icon: 'travel_explore',
              title: 'Itinerary tidak ditemukan',
              text: filter.count > 0
                  ? 'Belum ada itinerary $q yang cocok dengan filter ini. Coba hapus filter durasi, budget, rating, atau harga.'
                  : 'Belum ada itinerary untuk "$q". Coba nama kota lain.',
              action: filter.count > 0
                  ? NgButton('Reset filter', kind: BtnKind.secondary, size: BtnSize.md, onPressed: () => setState(() => filter = SearchFilter()))
                  : NgButton(
                      'Lihat kota populer',
                      kind: BtnKind.secondary,
                      size: BtnSize.md,
                      onPressed: () {
                        input.clear();
                        setState(() => submitted = null);
                      },
                    ),
              height: 280,
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('${list.length} itinerary${q.isEmpty ? '' : (mode == 'Kota' ? ' di $q' : ' untuk $q')}', style: AppText.bodyStrong),
                ),
                TextLink(sort, icon: 'expand_more', style: AppText.smallStrong, onTap: _openSort),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) const NgDivider(),
                  WisataCard(list[i], onTap: () => openItinerary(context, list[i]), onGuest: () => requireLogin(context)),
                ],
              ],
            ),
          ),
        ],
        ...placeSection,
      ],
    );
  }

  void _openSort() => showNgSheet<void>(
    context,
    title: 'Urutkan hasil',
    builder: (ctx) => Column(
      children: [
        for (final s in _sorts)
          RadioRow(
            title: s,
            selected: s == sort,
            onTap: () {
              setState(() => sort = s);
              Navigator.pop(ctx);
            },
          ),
      ],
    ),
  );

  Future<void> _openFilter() async {
    final app = AppScope.read(context);
    final draft = filter.copy();
    var q = submitted ?? input.text.trim();
    final applied = await showNgSheet<SearchFilter>(
      context,
      title: 'Filter pencarian',
      scroll: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final n = q.isEmpty ? app.itineraries.where((x) => !x.isDraft && draft.match(x)).length : results(app, q, draft).length;
          Widget group(String label, Widget child) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppText.bodyStrong),
              const SizedBox(height: 8),
              child,
            ],
          );
          return Gap(
            16,
            children: [
              NgField(
                label: 'Kota',
                icon: 'location_on',
                value: q.isEmpty ? 'Semua kota' : q,
                trailing: 'expand_more',
                onTap: () async {
                  final c = await showNgSheet<String>(
                    ctx,
                    title: 'Pilih kota',
                    scroll: true,
                    builder: (c2) => Column(
                      children: [
                        RadioRow(title: 'Semua kota', selected: q.isEmpty, onTap: () => Navigator.pop(c2, '')),
                        for (final city in AppState.cities)
                          RadioRow(
                            title: city.name,
                            sub: '${app.cityCount(city)} itinerary',
                            selected: q == city.name,
                            onTap: () => Navigator.pop(c2, city.name),
                          ),
                      ],
                    ),
                  );
                  if (c != null) set(() => q = c);
                },
              ),
              group(
                'Durasi',
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final d in _durations)
                      NgChip(d, selected: draft.duration == d, onTap: () => set(() => draft.duration = draft.duration == d ? null : d)),
                  ],
                ),
              ),
              group(
                'Harga itinerary',
                Wrap(
                  spacing: 8,
                  children: [
                    NgChip('Semua', selected: draft.price == null, onTap: () => set(() => draft.price = null)),
                    for (final p in _prices) NgChip(p, selected: draft.price == p, onTap: () => set(() => draft.price = p)),
                  ],
                ),
              ),
              group('Budget per orang', _BudgetSlider(value: draft.budget, onChanged: (v) => set(() => draft.budget = v))),
              group(
                'Rating',
                Wrap(
                  spacing: 8,
                  children: [
                    for (final r in _ratings)
                      NgChip(r, selected: draft.rating == r, onTap: () => set(() => draft.rating = draft.rating == r ? null : r)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    NgButton(
                      'Reset',
                      kind: BtnKind.text,
                      onPressed: () => set(() {
                        draft
                          ..duration = null
                          ..budget = const RangeValues(0, _maxBudget)
                          ..rating = null
                          ..price = null;
                      }),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: NgButton('Tampilkan $n itinerary', expand: true, onPressed: () => Navigator.pop(ctx, draft))),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
    if (applied != null) {
      setState(() => filter = applied);
      if (q.isNotEmpty && q != submitted) {
        _submit(q);
      } else if (q.isEmpty && submitted != null) {
        // "Semua kota": tampilkan semua itinerary yang lolos filter.
        setState(() {
          input.clear();
          submitted = '';
        });
      }
    }
  }
}

class _BudgetSlider extends StatelessWidget {
  const _BudgetSlider({required this.value, required this.onChanged});
  final RangeValues value;
  final ValueChanged<RangeValues> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Text(rp(value.start.round()), style: AppText.bodyStrong),
          const Spacer(),
          Text(value.end >= _maxBudget ? '${rp(_maxBudget.round())}+' : rp(value.end.round()), style: AppText.bodyStrong),
        ],
      ),
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          activeTrackColor: AppColors.ink,
          inactiveTrackColor: AppColors.sunk,
          overlayColor: AppColors.teal.withValues(alpha: .16),
          rangeThumbShape: const _SquareThumb(),
          rangeTrackShape: const RectangularRangeSliderTrackShape(),
          activeTickMarkColor: Colors.transparent,
          inactiveTickMarkColor: Colors.transparent,
          showValueIndicator: ShowValueIndicator.never,
        ),
        child: RangeSlider(
          values: value,
          min: 0,
          max: _maxBudget,
          divisions: 50,
          semanticFormatterCallback: (v) => rp(v.round()),
          onChanged: onChanged,
        ),
      ),
      Row(
        children: [
          Text('Rp0', style: AppText.small.muted),
          const Spacer(),
          Text('${rp(_maxBudget.round())}+', style: AppText.small.muted),
        ],
      ),
    ],
  );
}

/// Jempol slider persegi radius 4, isi putih bergaris tinta 2px.
class _SquareThumb extends RangeSliderThumbShape {
  const _SquareThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(24, 24);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    bool isDiscrete = false,
    bool isEnabled = false,
    bool? isOnTop,
    TextDirection? textDirection,
    required SliderThemeData sliderTheme,
    Thumb? thumb,
    bool? isPressed,
  }) {
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: center, width: 24, height: 24), const Radius.circular(4));
    context.canvas.drawRRect(r, Paint()..color = AppColors.surface);
    context.canvas.drawRRect(
      r.deflate(1),
      Paint()
        ..color = AppColors.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }
}

/// Hasil pencarian akun: creator dan pengguna, dengan tombol Ikuti. Dicari setelah berhenti mengetik sebentar.
class PeopleResults extends StatefulWidget {
  const PeopleResults({super.key, required this.query});
  final String query;

  @override
  State<PeopleResults> createState() => _PeopleResultsState();
}

class _PeopleResultsState extends State<PeopleResults> {
  Timer? _wait;
  Future<List<Person>>? _future;
  String _asked = '';

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(PeopleResults old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) _schedule();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _schedule() {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || widget.query == _asked) return;
      setState(() {
        _asked = widget.query;
        _future = _search(AppScope.read(context), widget.query);
      });
    });
  }

  /// Akun dari server ditambah creator itinerary yang ada di feed (termasuk contoh bawaan).
  static Future<List<Person>> _search(AppState app, String q) async {
    final t = q.toLowerCase().replaceFirst('@', '');
    if (t.length < 2) return const [];
    List<Person> found;
    try {
      found = await app.searchPeople(q);
    } catch (e) {
      debugPrint('Cari akun gagal: $e');
      found = const [];
    }
    final out = <String, Person>{for (final p in found) p.id: p};
    for (final it in app.itineraries) {
      final c = it.creator;
      if (c.id == app.me.id || out.containsKey(c.id)) continue;
      // Akun yang sudah dihapus: dicari dari nama saja, tanpa username lamanya.
      final handle = shownHandle(c.id, c.handle);
      if (handle.toLowerCase().contains(t) || c.name.toLowerCase().contains(t)) out[c.id] = Person(c.name, handle, c.tint, c.id);
    }
    return out.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (widget.query.replaceFirst('@', '').length < 2) {
      return Padding(
        padding: const EdgeInsets.all(kMargin),
        child: Text('Ketik minimal 2 huruf dari nama atau username.', style: AppText.body.muted),
      );
    }
    return FutureBuilder<List<Person>>(
      future: _future,
      builder: (_, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        final list = snap.data ?? const [];
        if (list.isEmpty) {
          return EmptyState(icon: 'person', title: 'Akun tidak ditemukan', text: 'Coba username lain, misalnya @jalanjalanmedan.');
        }
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final p in list)
              () {
                // Pakai objek creator yang sudah dimuat supaya angka pengikutnya ikut berubah.
                final c =
                    app.itineraries.where((x) => x.creator.id == p.id).firstOrNull?.creator ??
                    Creator(id: p.id, name: p.name, handle: p.handle, tint: p.tint, bio: '', followers: -1, following: -1);
                final on = app.isFollowing(c);
                final itins = app.byCreator(c).where((x) => !x.isDraft).length;
                // Akun yang sudah dihapus: nama saja, tanpa username dan tombol Ikuti.
                final gone = accountDeleted(p.id);
                return _PersonResult(
                  p,
                  sub: gone ? 'Akun dihapus' : joinHandle(p.handle, itins == 0 ? '' : '$itins itinerary'),
                  following: on,
                  onFollow: gone
                      ? null
                      : () {
                          if (requireLogin(context)) app.toggleFollow(c);
                        },
                  onTap: () => push(context, CreatorProfilePage(c: c)),
                );
              }(),
          ],
        );
      },
    );
  }
}

class _PersonResult extends StatelessWidget {
  const _PersonResult(this.p, {required this.sub, required this.following, required this.onFollow, required this.onTap});
  final Person p;
  final String sub;
  final bool following;

  /// Null: tanpa tombol Ikuti (akun yang sudah dihapus).
  final VoidCallback? onFollow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    label: sub.isEmpty ? p.name : '${p.name}, $sub',
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 8),
      child: Row(
        children: [
          Avatar(p.name, size: 48, tint: p.tint, uid: p.id),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (sub.isNotEmpty) Text(sub, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (onFollow != null) ...[
            const SizedBox(width: 8),
            NgButton(
              following ? 'Mengikuti' : 'Ikuti',
              kind: following ? BtnKind.ghost : BtnKind.primary,
              size: BtnSize.md,
              onPressed: onFollow,
            ),
          ],
        ],
      ),
    ),
  );
}
