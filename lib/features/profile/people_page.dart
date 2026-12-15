import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../explore/creator_profile_page.dart';

/// 9.3 Daftar Follower dan 9.4 Daftar Following.
/// Tanpa [of]: akun sendiri (app.myFollowers / myFollowing). Dengan [of]: daftar akun itu,
/// dimuat dari server (100 terbaru).
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.followers, this.of});
  final bool followers;
  final Creator? of;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  ({List<Person> people, bool more})? _loaded;
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (widget.of != null) _load();
  }

  /// Muat daftar akun [PeoplePage.of]. Gagal atau offline: pesan + Coba lagi, bukan daftar kosong.
  Future<void> _load() async {
    try {
      final load = AppScope.read(context).onLoadPeople;
      if (load == null) throw StateError('Belum terhubung ke server');
      final r = await load(widget.of!.id, followers: widget.followers);
      if (mounted) setState(() => _loaded = r);
    } catch (e) {
      debugPrint('Daftar ${widget.followers ? 'pengikut' : 'mengikuti'} ${widget.of!.id} belum bisa dimuat: $e');
      if (mounted) setState(() => _error = e);
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final of = widget.of;
    final list = of == null ? (widget.followers ? app.myFollowers : app.myFollowing) : (_loaded?.people ?? const <Person>[]);
    final count = of == null ? (widget.followers ? app.me.followers : app.me.following) : (widget.followers ? of.followers : of.following);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: widget.followers ? 'Pengikut' : 'Mengikuti',
        sub: count < 0 ? (of == null ? null : shownHandle(of.id, of.handle)) : (widget.followers ? '$count pengikut' : '$count mengikuti'),
      ),
      body: of != null && _error != null
          ? EmptyState(
              icon: 'cloud_off',
              title: 'Daftar belum bisa dimuat',
              text: 'Periksa koneksi internet lalu coba lagi.',
              action: NgButton('Coba lagi', kind: BtnKind.secondary, icon: 'sync', onPressed: _retry),
            )
          : of != null && _loaded == null
          ? const Center(child: SpinIcon())
          : ListView(
        padding: withNavInset(context, const EdgeInsets.symmetric(vertical: 8)),
        children: [
          if (_loaded?.more ?? false)
            Padding(
              padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 8),
              child: Text('Menampilkan 100 terbaru', style: AppText.small.muted),
            ),
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) const NgDivider(inset: kMargin + 52),
            Tap(
              // Akun sendiri maupun akun lain: buka profilnya (angka & bio dimuat dari server lewat uid bila belum ada).
              onTap: () => push(context, CreatorProfilePage(c: _creator(app, list[i], unknown: true))),
              child: SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: kMargin),
                child: Row(
                  children: [
                    Avatar(list[i].name, size: 40, tint: list[i].tint, uid: list[i].id),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(list[i].name, style: AppText.bodyStrong),
                          const SizedBox(height: 2),
                          // Akun yang sudah dihapus: tanpa username lama dan tanpa tombol Ikuti
                          // (berhenti mengikuti tetap bisa dari profilnya).
                          Text(accountDeleted(list[i].id) ? 'Akun dihapus' : list[i].handle, style: AppText.small.muted),
                        ],
                      ),
                    ),
                    if (list[i].id != app.me.id && !accountDeleted(list[i].id)) _btn(app, list[i]),
                  ],
                ),
              ),
            ),
            ),
          ],
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(kMargin),
              child: Text(widget.followers ? 'Belum ada pengikut.' : 'Belum mengikuti siapa pun.', style: AppText.body.muted),
            ),
        ],
      ),
    );
  }

  /// Objek creator yang sudah dimuat (supaya angka pengikutnya ikut berubah), atau yang baru dari baris ini.
  /// [unknown]: angka belum diketahui (-1), dilengkapi di latar belakang oleh profil creator.
  Creator _creator(AppState app, Person p, {bool unknown = false}) =>
      (p.id == app.me.id ? app.me : null) ??
      app.itineraries.where((x) => x.creator.id == p.id).firstOrNull?.creator ??
      Creator(id: p.id, name: p.name, handle: p.handle, tint: p.tint, bio: '', followers: unknown ? -1 : 0, following: unknown ? -1 : 0);

  Widget _btn(AppState app, Person p) {
    final on = app.following.contains(p.id);
    final label = on ? 'Mengikuti' : (widget.followers && widget.of == null ? 'Ikuti balik' : 'Ikuti');
    return NgButton(
      label,
      kind: on ? BtnKind.ghost : BtnKind.secondary,
      size: BtnSize.md,
      onPressed: () => app.toggleFollow(
        // Pakai objek creator yang sudah dimuat supaya angka pengikutnya ikut berubah.
        _creator(app, p),
      ),
    );
  }
}
