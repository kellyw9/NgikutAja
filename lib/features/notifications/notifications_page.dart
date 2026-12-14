import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../service/data_service.dart' show tintOf;
import '../service/trip_notices.dart' show TripNotices;
import '../explore/creator_profile_page.dart';
import '../explore/post_page.dart';
import '../explore/reviews_page.dart';
import '../friends/friends_pages.dart' show FriendRequestActions;
import '../purchase/purchase_pages.dart';
import '../trips/trip_detail_page.dart';
import '../travel/travel_mode_page.dart';

/// Kelompok aktivitas di satu baris: suka di itinerary yang sama digabung ("A, B, dan 3 lainnya").
class ActivityGroup {
  ActivityGroup(this.items);
  final List<Activity> items;
  Activity get first => items.first;
  String get kind => first.kind;
  DateTime get at => first.at;
}

/// Bagian waktu seperti di aplikasi sosial: Hari ini, Kemarin, 7 hari terakhir, Sebelumnya.
String activitySection(DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day), today = DateTime(now.year, now.month, now.day);
  final d = today.difference(day).inDays;
  if (d <= 0) return 'Hari ini';
  if (d == 1) return 'Kemarin';
  if (d < 7) return '7 hari terakhir';
  return 'Sebelumnya';
}

/// Kelompokkan aktivitas (terbaru di depan) per bagian waktu. Suka di itinerary yang sama dalam
/// satu bagian digabung; komentar, pengikut baru, dan pembayaran tetap satu per baris.
List<(String, List<ActivityGroup>)> groupActivity(List<Activity> list, DateTime now) {
  final sorted = [...list]..sort((a, b) => b.at.compareTo(a.at));
  final out = <(String, List<ActivityGroup>)>[];
  for (final a in sorted) {
    final section = activitySection(a.at, now);
    if (out.isEmpty || out.last.$1 != section) out.add((section, []));
    final groups = out.last.$2;
    final same = a.kind == 'like' ? groups.where((g) => g.kind == 'like' && g.first.itineraryId == a.itineraryId).firstOrNull : null;
    if (same != null) {
      if (!same.items.any((x) => x.actorId == a.actorId)) same.items.add(a);
    } else {
      groups.add(ActivityGroup([a]));
    }
  }
  return out;
}

/// "Ani", "Ani dan Budi", "Ani, Budi, dan 3 lainnya".
String actorsText(List<Activity> items) {
  final names = items.map((a) => a.actorName).toList();
  if (names.length == 1) return names.first;
  if (names.length == 2) return '${names[0]} dan ${names[1]}';
  return '${names[0]}, ${names[1]}, dan ${names.length - 2} lainnya';
}

/// 10.1 Notifikasi: aktivitas dari server dikelompokkan per waktu, ditambah pengingat dan undangan di HP.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  /// Aktivitas yang belum dibaca saat halaman dibuka: tetap disorot selama halaman ini terbuka.
  late final Set<String> fresh = {for (final a in AppScope.read(context).allActivity) if (!a.read) a.id};

  @override
  void initState() {
    super.initState();
    fresh;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppScope.read(context).markActivityRead();
    });
  }

  void _open(BuildContext context, AppState app, AppNotification n) {
    app.markRead(n);
    final toba = app.trips.where((t) => t.id == 'toba-kampus').firstOrNull;
    switch (n.kind) {
      case NotifKind.reminder:
        push(context, NotificationDetailPage(n: n));
      case NotifKind.payment:
        final tx = app.transactions.where((t) => t.placeId == 'tomok').firstOrNull;
        if (tx != null) push(context, TransactionDetailPage(tx: tx));
      case NotifKind.departure:
        if (toba != null) push(context, TripDetailPage(trip: toba));
      case NotifKind.like:
        openPost(context, app.itinerary('samosirmotor'));
      case NotifKind.comment:
        push(context, ReviewsPage(it: app.itinerary('samosirmotor'), comments: true));
      case NotifKind.invite:
        break;
    }
  }

  Creator _actor(AppState app, Activity a) =>
      app.itineraries.where((x) => x.creator.id == a.actorId).firstOrNull?.creator ??
      Creator(id: a.actorId, name: a.actorName, handle: '', tint: tintOf(a.actorId), bio: '', followers: -1, following: -1);

  Creator _person(AppState app, Person p) =>
      app.itineraries.where((x) => x.creator.id == p.id).firstOrNull?.creator ??
      Creator(id: p.id, name: p.name, handle: p.handle, tint: p.tint, bio: '', followers: -1, following: -1);

  void _openActivity(BuildContext context, AppState app, ActivityGroup g) {
    final a = g.first;
    final it = a.itineraryId == null ? null : app.itineraries.where((x) => x.id == a.itineraryId).firstOrNull;
    switch (a.kind) {
      case 'like' || 'comment':
        if (it == null) return showNgSnack(context, 'Itinerary ini sudah tidak tersedia.');
        // Komentar: langsung ke komentarnya (id aktivitas = comment_<id komentar>). Suka: ke postingannya.
        if (a.kind == 'comment') {
          push(context, ReviewsPage(it: it, comments: true, focusComment: a.id.startsWith('comment_') ? a.id.substring(8) : null));
        } else {
          openPost(context, it);
        }
      case 'follow':
        push(context, CreatorProfilePage(c: _actor(app, a)));
      case 'payment':
        push(context, const PurchaseHistoryPage());
      case 'trip_removed' || 'trip_deleted' || 'trip_no_access':
        showNgSnack(context, 'Trip ini sudah tidak bisa kamu buka.');
      case 'trip_owner_changed' || 'trip_owner_left':
        final id = TripNotices.tripOfOwnerNotice(a.id);
        final t = app.trips.where((x) => x.id == id).firstOrNull;
        if (t == null) return showNgSnack(context, 'Trip ini sudah tidak bisa kamu buka.');
        push(context, TripDetailPage(trip: t));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final now = DateTime.now();
    final sections = groupActivity(app.allActivity, now);
    final local = app.notifications;
    final requests = app.requestsIn;
    final empty = sections.isEmpty && local.isEmpty && requests.isEmpty;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: 'Notifikasi',
        actions: [
          if (local.isNotEmpty) NgButton('Tandai dibaca', kind: BtnKind.text, size: BtnSize.md, onPressed: local.any((n) => n.unread) ? app.markAllRead : null),
        ],
      ),
      body: empty
          ? const EmptyState(
              icon: 'notifications',
              title: 'Belum ada notifikasi',
              text: 'Suka, komentar, pengikut baru, permintaan pertemanan, pengingat trip, dan status pembayaran muncul di sini.',
            )
          : ListView(
              padding: withNavInset(context, const EdgeInsets.only(bottom: 24)),
              children: [
                // Permintaan pertemanan dari data teman yang sudah dipantau (bukan dokumen notifikasi).
                if (requests.isNotEmpty) ...[
                  _group('Permintaan pertemanan'),
                  for (final r in requests) _FriendRequestRow(r, now: now, onOpen: () => push(context, CreatorProfilePage(c: _person(app, r.from)))),
                ],
                if (local.isNotEmpty) ...[_group('Pengingat dan undangan'), for (final n in local) _row(context, app, n)],
                for (final (title, groups) in sections) ...[
                  _group(title),
                  for (final g in groups) _ActivityRow(g, now: now, fresh: g.items.any((a) => fresh.contains(a.id)), onTap: () => _openActivity(context, app, g), actor: _actor(app, g.first)),
                ],
              ],
            ),
    );
  }

  Widget _group(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(kMargin, 18, kMargin, 6),
    child: Semantics(header: true, child: Text(t, style: AppText.title)),
  );

  Widget _row(BuildContext context, AppState app, AppNotification n) {
    final invite = n.kind == NotifKind.invite;
    return Material(
      color: n.unread ? AppColors.surface : Colors.transparent,
      child: InkWell(
        onTap: invite ? (n.unread ? () => app.markRead(n) : null) : () => _open(context, app, n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(n.icon, size: 36, iconSize: 20, fill: n.unread ? AppColors.sunk : AppColors.surface, border: AppColors.line),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        style: AppText.body,
                        children: [
                          TextSpan(text: n.lead, style: AppText.bodyStrong),
                          TextSpan(text: n.text),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(n.time, style: AppText.small.muted),
                    if (invite) ...[
                      const SizedBox(height: 8),
                      if (n.inviteState == null)
                        Row(
                          children: [
                            NgButton(
                              'Terima',
                              size: BtnSize.md,
                              onPressed: () async {
                                final (ok, msg) = await app.respondInvite(n, true);
                                if (msg != null && context.mounted) showNgSnack(context, msg, kind: ok ? SnackKind.success : SnackKind.error);
                              },
                            ),
                            const SizedBox(width: 8),
                            NgButton(
                              'Tolak',
                              kind: BtnKind.secondary,
                              size: BtnSize.md,
                              onPressed: () async {
                                final (ok, msg) = await app.respondInvite(n, false);
                                if (msg != null && context.mounted) showNgSnack(context, msg, kind: ok ? SnackKind.success : SnackKind.error);
                              },
                            ),
                          ],
                        )
                      else
                        Pill(n.inviteState!, kind: n.inviteState == 'Diterima' ? PillKind.positive : PillKind.neutral),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: n.unread
                    ? Semantics(
                        label: 'Belum dibaca',
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(color: AppColors.negative, shape: BoxShape.circle),
                        ),
                      )
                    : const SizedBox(width: 8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Permintaan pertemanan masuk: avatar, "Nama ingin berteman denganmu.", waktu, lalu Terima/Tolak.
class _FriendRequestRow extends StatelessWidget {
  const _FriendRequestRow(this.r, {required this.now, required this.onOpen});
  final FriendRequest r;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    child: InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 10),
        child: Row(
          children: [
            Avatar(r.from.name, size: 44, tint: r.from.tint, uid: r.from.id),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: AppText.body,
                  children: [
                    TextSpan(text: r.from.name, style: AppText.bodyStrong),
                    const TextSpan(text: ' ingin berteman denganmu.'),
                    TextSpan(text: ' ${timeAgo(r.at, now)}', style: AppText.small.muted),
                  ],
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            FriendRequestActions(r),
          ],
        ),
      ),
    ),
  );
}

/// Satu baris aktivitas: avatar (bertumpuk kalau beberapa orang), kalimat dengan nama tebal dan waktu,
/// lalu sampul itinerary atau tombol Ikuti balik di kanan.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow(this.g, {required this.now, required this.fresh, required this.onTap, required this.actor});
  final ActivityGroup g;
  final DateTime now;
  final bool fresh;
  final VoidCallback onTap;
  final Creator actor;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final a = g.first;
    final title = a.itineraryTitle == null || a.itineraryTitle!.isEmpty ? 'itinerary-mu' : '"${a.itineraryTitle}"';
    final cover = a.itineraryId == null ? null : app.itineraries.where((x) => x.id == a.itineraryId).firstOrNull?.cover;
    final (String lead, String rest) = switch (a.kind) {
      'like' => (actorsText(g.items), ' menyukai $title.'),
      'comment' => (a.actorName, ' mengomentari $title: ${a.text ?? ''}'),
      'follow' => (a.actorName, ' mulai mengikutimu.'),
      'payment' => (a.status == 'berhasil' ? 'Pembayaran berhasil. ' : 'Pembayaran tidak selesai. ', a.text ?? ''),
      // Pemberitahuan trip (lihat TripNotices): judul trip ada di text. 'trip_removed' hanya kalau pasti (backend).
      'trip_removed' => (a.actorName.isEmpty ? 'Pemilik trip' : a.actorName, ' mengeluarkanmu dari trip "${a.text ?? ''}".'),
      'trip_no_access' => ('Kamu', ' tidak lagi punya akses ke trip "${a.text ?? ''}".'),
      'trip_deleted' => ('Trip "${a.text ?? ''}"', ' dihapus pemiliknya.'),
      'trip_owner_changed' || 'trip_owner_left' => (
        a.actorId == app.uid ? 'Kamu' : (a.actorName.isEmpty ? 'Anggota lain' : a.actorName),
        ' sekarang pemilik trip "${a.text ?? ''}".${a.kind == 'trip_owner_left' ? ' Pemilik sebelumnya sudah tidak ada di trip ini (akunnya dihapus atau keluar).' : ''}',
      ),
      _ => (a.actorName, ''),
    };

    Widget leading;
    if (a.kind == 'payment') {
      leading = const IconTile('local_activity', size: 44, iconSize: 22, fill: AppColors.sunk);
    } else if (a.kind == 'trip_deleted') {
      leading = const IconTile('delete', size: 44, iconSize: 22, fill: AppColors.sunk);
    } else if (a.kind == 'trip_no_access') {
      leading = const IconTile('lock', size: 44, iconSize: 22, fill: AppColors.sunk);
    } else if (g.items.length > 1) {
      // Dua avatar bertumpuk untuk suka dari beberapa orang.
      leading = SizedBox.square(
        dimension: 44,
        child: Stack(
          children: [
            Avatar(g.items[1].actorName, size: 32, tint: tintOf(g.items[1].actorId), uid: g.items[1].actorId),
            Positioned(
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: fresh ? AppColors.surface : AppColors.ground, width: 2)),
                child: Avatar(a.actorName, size: 32, tint: tintOf(a.actorId), uid: a.actorId),
              ),
            ),
          ],
        ),
      );
    } else {
      leading = Avatar(a.actorName, size: 44, tint: tintOf(a.actorId), uid: a.actorId);
    }

    Widget? trailing;
    // Akun yang sudah dihapus: tanpa tombol Ikuti balik.
    if (a.kind == 'follow' && !accountDeleted(a.actorId)) {
      final on = app.isFollowing(actor);
      trailing = NgButton(on ? 'Mengikuti' : 'Ikuti balik', kind: on ? BtnKind.ghost : BtnKind.primary, size: BtnSize.md, onPressed: () => app.toggleFollow(actor));
    } else if (a.kind == 'like' || a.kind == 'comment') {
      trailing = Photo(cover, width: 48, height: 48, radius: 6, placeholderIcon: 'landscape');
    }

    return Material(
      color: fresh ? AppColors.surface : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 10),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: AppText.body,
                    children: [
                      TextSpan(text: lead, style: AppText.bodyStrong),
                      TextSpan(text: rest),
                      TextSpan(text: ' ${timeAgo(a.at, now)}', style: AppText.small.muted),
                    ],
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 12), trailing],
            ],
          ),
        ),
      ),
    );
  }
}

/// 10.2 Detail Notifikasi (pengingat aktivitas).
class NotificationDetailPage extends StatelessWidget {
  const NotificationDetailPage({super.key, required this.n});
  final AppNotification n;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final trip = app.runningTrip;
    final day = trip == null ? 0 : app.currentDay(trip);
    final idx = trip == null ? null : app.nextIndex(trip, day);
    final st = trip != null && idx != null ? trip.plan[day][idx] : null;
    final info = st == null ? null : travelInfo[st.name];
    final date = app.today;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(),
      body: ListView(
        // Tanpa trip tidak ada bar bawah: isi terakhir harus bisa digulir sampai di atas navigasi HP.
        padding: trip == null
            ? withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16))
            : const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
        children: [
          Gap(
            14,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: IconTile('alarm', size: 44, fill: AppColors.surface, iconSize: 24, border: AppColors.line),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(st == null ? 'Pengingat aktivitas' : '30 menit lagi: ${st.name}', style: AppText.h1),
                  const SizedBox(height: 4),
                  Text(
                    'Pengingat aktivitas, ${weekdaysLong[date.weekday - 1]} ${date.day} ${monthsShort[date.month - 1]} ${date.year} pukul ${n.time}',
                    style: AppText.small.muted,
                  ),
                ],
              ),
              if (st != null && trip != null) ...[
                Text(
                  'Aktivitas berikutnya di trip "${trip.title}" dimulai pukul ${st.start}.'
                  '${info != null ? ' Jarak tempuh sekitar ${info.$1} dari posisimu, estimasi ${info.$2} ${info.$3.toLowerCase()}.' : ''}',
                  style: AppText.body,
                ),
                NgCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Marker(idx! + 1, state: MarkerState.next),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(st.name, style: AppText.bodyStrong),
                            const SizedBox(height: 2),
                            MetaRow([
                              ('schedule', '${st.start}–${st.end}'),
                              (st.cat.icon, st.cat.label),
                              ('payments', st.cost > 0 ? rp(st.cost) : 'Gratis'),
                            ]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else
                Text('Semua aktivitas hari ini sudah selesai atau tidak ada trip yang berjalan.', style: AppText.body.muted),
            ],
          ),
        ],
      ),
      bottomNavigationBar: trip == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
                child: NgButton(
                  'Buka Travel Mode',
                  icon: 'near_me',
                  expand: true,
                  onPressed: () => push(context, TravelModePage(trip: trip), fullscreen: true),
                ),
              ),
            ),
    );
  }
}
