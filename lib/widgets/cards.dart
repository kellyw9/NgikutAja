import 'package:flutter/material.dart';

import '../core/colors.dart';
import '../core/format.dart';
import '../core/icons.dart';
import '../core/text.dart';
import '../data/app_state.dart';
import '../data/models.dart';
import '../data/profile_directory.dart';
import 'basics.dart';

/// Rating + jumlah adopsi. Rating hanya tampil kalau datanya ada.
class Proof extends StatelessWidget {
  const Proof(this.it, {super.key, this.compact = false});
  final Itinerary it;
  final bool compact;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (it.rating != null) ...[
        const AppIcon('star', size: 16, filled: true),
        const SizedBox(width: 3),
        Text(decimal(it.rating!), style: AppText.smallStrong),
        if (!compact && it.reviews != null) ...[const SizedBox(width: 3), Text('(${it.reviews})', style: AppText.small.muted)],
        const SizedBox(width: 10),
      ],
      Flexible(
        child: Text('${thousands(it.adopted)} adopsi', style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}

/// Tombol wishlist. Tamu diarahkan ke sheet login lewat [onGuest].
class WishButton extends StatelessWidget {
  const WishButton(this.it, {super.key, this.boxed = true, this.onGuest});
  final Itinerary it;
  final bool boxed;
  final VoidCallback? onGuest;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final on = app.loggedIn && app.wishlist.contains(it.id);
    return IconBtn(
      'bookmark',
      label: on ? 'Hapus dari Wishlist' : 'Simpan ke Wishlist',
      filled: on,
      bg: boxed ? AppColors.surface : null,
      size: boxed ? 40 : 44,
      iconSize: 22,
      onTap: () {
        if (!app.loggedIn) {
          onGuest?.call();
          return;
        }
        app.toggleWish(it.id);
      },
    );
  }
}

/// Card Wisata satu baris (hasil Cari): foto kecil, judul, kota dan durasi, rating, simpan.
/// Feed Explore memakai [ItineraryTile] di grid dua kolom.
class WisataCard extends StatelessWidget {
  const WisataCard(this.it, {super.key, required this.onTap, this.onGuest, this.showWish = true});
  final Itinerary it;
  final VoidCallback onTap;
  final VoidCallback? onGuest;
  final bool showWish;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    label: '${it.title}, ${it.city}, ${it.days} hari',
    radius: AppRadius.inner,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Photo(it.cover, width: 88, height: 88, radius: AppRadius.inner),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                MetaRow([('location_on', it.city), ('schedule', '${it.days} hari'), if (it.isPaid) ('sell', rp(it.price))]),
                const SizedBox(height: 4),
                Proof(it, compact: true),
              ],
            ),
          ),
          if (showWish) WishButton(it, boxed: false, onGuest: onGuest),
        ],
      ),
    ),
  );
}

PillKind tripPill(TripStatus s) => switch (s) {
  TripStatus.draft => PillKind.warning,
  TripStatus.diadopsi => PillKind.teal,
  TripStatus.berjalan => PillKind.solid,
  TripStatus.selesai => PillKind.positive,
};

/// Card Trip: blok putih bergaris tipis seperti tiket.
class TripCard extends StatelessWidget {
  const TripCard({
    super.key,
    required this.status,
    required this.title,
    required this.city,
    required this.days,
    this.dates,
    this.cover,
    this.extra,
    this.onTap,
    this.onMenu,
    this.menuLabel = 'Menu trip',
  });
  final TripStatus status;
  final String title;
  final String city;
  final int days;
  final String? dates;
  final String? cover;
  final Widget? extra;
  final VoidCallback? onTap;

  /// Tombol menu (titik tiga) di kartu, mis. hapus draft atau hapus trip. Null = tanpa tombol.
  final VoidCallback? onMenu;
  final String menuLabel;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(color: AppColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Tap(
          onTap: onTap,
          label: '$title, ${status.label}',
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Pill(status.label, kind: tripPill(status)),
                          const SizedBox(width: 8),
                          Text('$days hari', style: AppText.small.muted),
                          if (onMenu != null) ...[
                            const Spacer(),
                            IconBtn('more_vert', label: menuLabel, size: 32, iconSize: 20, color: AppColors.muted, onTap: onMenu),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(title.isEmpty ? 'Tanpa judul' : title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 6),
                      MetaRow([('location_on', city.isEmpty ? 'Belum diatur' : city), ('calendar_month', dates ?? 'Tanggal belum diatur')]),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Photo(cover, width: 72, height: 72, radius: AppRadius.inner),
              ],
            ),
          ),
        ),
        if (extra != null) ...[
          Container(height: 1, color: AppColors.line),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: extra),
        ],
      ],
    ),
  );
}

/// Baris jadwal ("papan jadwal"): kolom jam 48 | rel rute (penanda + garis) | isi.
class StopRow extends StatelessWidget {
  const StopRow(
    this.st, {
    super.key,
    required this.n,
    this.state = MarkerState.todo,
    this.last = false,
    this.thumb = true,
    this.trailing,
    this.note = true,
    this.extra,
    this.line = AppColors.teal,
    this.conflict = false,
    this.onTap,
    this.ticket = false,
  });

  final Stop st;
  final int n;
  final MarkerState state;
  final bool last;
  final bool thumb;
  final Widget? trailing;
  final bool note;
  final Widget? extra;
  final Color line;
  final bool conflict;
  final VoidCallback? onTap;

  /// Tempat ini menjual tiket di NgikutAja: harga ditulis sebagai tiket (ketuk stop untuk membeli).
  final bool ticket;

  @override
  Widget build(BuildContext context) {
    final timeColor = conflict ? AppColors.negative : AppColors.ink;
    final content = Padding(
      padding: EdgeInsets.only(top: 2, bottom: last ? 0 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(st.name, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        ),
                        if (conflict) ...[const SizedBox(width: 6), const AppIcon('warning', size: 18, color: AppColors.negative)],
                      ],
                    ),
                    const SizedBox(height: 4),
                    MetaRow([
                      (st.cat.icon, st.cat.label),
                      ticket && st.cost > 0 ? ('local_activity', 'Tiket ${rp(st.cost)}') : ('payments', st.cost > 0 ? rp(st.cost) : 'Gratis'),
                    ]),
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 10),
                trailing!,
              ] else if (thumb && st.photo != null) ...[
                const SizedBox(width: 10),
                Photo(st.photo, width: 56, height: 56, radius: AppRadius.inner),
              ],
            ],
          ),
          if (note && st.note != null) ...[
            const SizedBox(height: 4),
            Text(st.note!, style: AppText.body.muted, maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
          if (extra != null) ...[const SizedBox(height: 4), extra!],
        ],
      ),
    );

    final row = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 48,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Jam selalu satu baris: menyusut sedikit kalau lebar huruf melebihi kolom 48.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(st.start, style: AppText.time.c(timeColor), maxLines: 1),
                  ),
                  Text(st.end, style: AppText.small.c(conflict ? AppColors.negative : AppColors.muted)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Marker(n, state: state),
                if (!last) Expanded(child: Container(width: 2, color: line)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: content),
        ],
      ),
    );

    return MergeSemantics(
      child: Semantics(
        label: 'Aktivitas $n, ${st.start} sampai ${st.end}',
        child: onTap == null ? row : Tap(onTap: onTap, radius: 6, child: row),
      ),
    );
  }
}

/// Isi `trailing` [StopRow] di daftar yang bisa diurutkan (editor hari dan Customize): foto stop 56 px
/// kalau ada (StopRow menyembunyikan fotonya sendiri saat trailing diisi), lalu ikon drag untuk
/// [ReorderableListView] dengan buildDefaultDragHandles: false.
class StopDragHandle extends StatelessWidget {
  const StopDragHandle(this.stop, {super.key, required this.index});
  final Stop stop;
  final int index;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (stop.photo != null) Photo(stop.photo, width: 56, height: 56, radius: AppRadius.inner),
      ReorderableDragStartListener(
        index: index,
        child: Semantics(
          label: 'Geser untuk mengurutkan ${stop.name}',
          child: const MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(child: AppIcon('drag_indicator', color: AppColors.muted)),
            ),
          ),
        ),
      ),
    ],
  );
}

class DayItem {
  const DayItem(this.label, {this.date, this.sub, this.alert = false});
  final String label;
  final String? date;
  final String? sub;
  final bool alert;
}

/// Strip hari: kotak per hari. Hari aktif berisi tinta; hari ini diberi titik kuning.
/// Dengan [onAdd]: tombol tambah hari menempel di ujung kanan (tidak ikut tergulir), dan setelah
/// jumlah hari bertambah deretan digulir ke ujung supaya hari baru terlihat.
class DayStrip extends StatefulWidget {
  const DayStrip({super.key, required this.days, required this.active, required this.onTap, this.today, this.onAdd});
  final List<DayItem> days;
  final int active;
  final ValueChanged<int> onTap;
  final int? today;
  final VoidCallback? onAdd;

  @override
  State<DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<DayStrip> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(DayStrip old) {
    super.didUpdateWidget(old);
    if (widget.onAdd != null && widget.days.length > old.days.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final add = widget.onAdd;
    final strip = SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: add == null ? const EdgeInsets.symmetric(horizontal: kMargin) : const EdgeInsets.only(left: kMargin, right: 8),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < widget.days.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _DayBox(item: widget.days[i], on: i == widget.active, today: widget.today == i, onTap: () => widget.onTap(i)),
            ],
          ],
        ),
      ),
    );
    if (add == null) return strip;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: strip),
          Tap(
            onTap: add,
            radius: AppRadius.control,
            label: 'Tambah hari',
            child: const DashedBox(
              child: SizedBox(width: 56, child: Center(child: AppIcon('add'))),
            ),
          ),
          const SizedBox(width: kMargin),
        ],
      ),
    );
  }
}

class _DayBox extends StatelessWidget {
  const _DayBox({required this.item, required this.on, required this.today, required this.onTap});
  final DayItem item;
  final bool on;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? AppColors.white : AppColors.muted;
    return Semantics(
      selected: on,
      button: true,
      // Hari yang tidak dipilih tanpa bingkai, hanya teks di atas latar lembut.
      child: Material(
        color: on ? AppColors.ink : AppColors.sunk.withValues(alpha: .6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          focusColor: AppColors.teal.withValues(alpha: .3),
          child: Container(
            width: 92,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(item.label, style: AppText.bodyStrong.c(on ? AppColors.white : AppColors.ink))),
                    if (today)
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: AppColors.yellow, borderRadius: BorderRadius.circular(4)),
                      ),
                    if (item.alert)
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(color: AppColors.negative, shape: BoxShape.circle),
                      ),
                  ],
                ),
                if (item.date != null) ...[const SizedBox(height: 2), Text(item.date!, style: AppText.small.c(fg))],
                if (item.sub != null) ...[const SizedBox(height: 2), Text(item.sub!, style: AppText.small.c(fg))],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Info kreator: avatar 40, nama, handle + pengikut, tombol Ikuti.
class CreatorRow extends StatelessWidget {
  const CreatorRow(this.c, {super.key, this.onTap, this.onGuest});
  final Creator c;
  final VoidCallback? onTap;
  final VoidCallback? onGuest;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final mine = c == app.me;
    final following = app.isFollowing(c);
    // Akun yang sudah dihapus: nama saja, tanpa username dan tombol Ikuti.
    final gone = !mine && accountDeleted(c.id);
    final handle = gone ? '' : c.handle;
    final sub = gone ? 'Akun dihapus' : (c.followers >= 0 ? joinHandle(handle, '${thousands(c.followers)} pengikut') : handle);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Tap(
              onTap: onTap,
              radius: 6,
              child: Row(
                children: [
                  Avatar(c.name, size: 36, tint: c.tint, photo: c.photo, uid: c.id),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.name, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(
                          sub,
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
          ),
          if (!mine && !gone) ...[
            const SizedBox(width: 12),
            // Teks saja, tanpa bingkai: aksi ringan di samping nama, seperti di bawah postingan.
            NgButton(
              following ? 'Mengikuti' : 'Ikuti',
              kind: following ? BtnKind.ghost : BtnKind.text,
              size: BtnSize.md,
              icon: following ? 'check' : null,
              onPressed: () => app.loggedIn ? app.toggleFollow(c) : onGuest?.call(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Kepala profil: avatar 64 kiri, angka statistik sebaris di kanan, bio, aksi.
class ProfileHead extends StatelessWidget {
  const ProfileHead({super.key, required this.p, required this.itins, required this.action, this.onFollowers, this.onFollowing, this.deleted = false});
  final Creator p;

  /// Akun sudah dihapus: tanpa username dan bio, diberi label "Akun dihapus".
  final bool deleted;
  final int itins;
  final Widget action;
  final VoidCallback? onFollowers;
  final VoidCallback? onFollowing;

  @override
  Widget build(BuildContext context) {
    Widget stat(String l, int v, VoidCallback? onTap) => Tap(
      onTap: onTap,
      radius: 6,
      label: '${thousands(v)} $l',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(thousands(v), style: AppText.h2),
            Text(l, style: AppText.small.muted),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargin, 4, kMargin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(p.name, size: 64, tint: p.tint, photo: p.photo, uid: p.id),
              const SizedBox(width: 16),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  // Angka -1 belum diketahui (mis. dibuka tamu): disembunyikan, bukan ditulis 0.
                  children: [
                    stat('Itinerary', itins, null),
                    if (p.followers >= 0) stat('Pengikut', p.followers, onFollowers),
                    if (p.following >= 0) stat('Mengikuti', p.following, onFollowing),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(p.name, style: AppText.h1),
          const SizedBox(height: 2),
          if (deleted) const Pill('Akun dihapus', kind: PillKind.neutral) else Text(p.handle, style: AppText.body.muted),
          // Bio kosong tidak menyisakan ruang kosong di bawah username.
          if (!deleted && p.bio.trim().isNotEmpty) ...[const SizedBox(height: 14), Text(p.bio, style: AppText.body)],
          const SizedBox(height: 14),
          action,
        ],
      ),
    );
  }
}
