import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

// Hapus draft, hapus trip, serahkan trip lalu keluar, dan keluar dari trip. Dipakai Trip Saya (menu kartu),
// Detail Trip (menu), Anggota, dan halaman Buat itinerary (draft).

/// Menu kartu draft di Trip Saya.
void showDraftMenu(BuildContext context, Itinerary d, {required VoidCallback onOpen}) => showNgSheet<void>(
  context,
  title: d.title.trim().isEmpty ? 'Tanpa judul' : d.title,
  builder: (ctx) => Column(
    children: [
      ListRow(
        icon: 'edit',
        title: 'Lanjutkan draft',
        padH: 0,
        onTap: () {
          Navigator.pop(ctx);
          onOpen();
        },
      ),
      const NgDivider(inset: 36, color: AppColors.line),
      ListRow(
        icon: 'delete',
        title: 'Hapus draft',
        danger: true,
        trailing: null,
        padH: 0,
        onTap: () {
          Navigator.pop(ctx);
          confirmDeleteDraft(context, d);
        },
      ),
    ],
  ),
);

/// "Hapus draft" dengan konfirmasi. Draft hilang dari Trip Saya dan dari users/{uid}/drafts (TripStore
/// menghapus dokumennya karena draft tidak lagi ada di daftar). True kalau dihapus.
Future<bool> confirmDeleteDraft(BuildContext context, Itinerary d) async {
  final app = AppScope.read(context);
  final name = d.title.trim();
  final r = await showNgDialog(
    context,
    icon: 'delete',
    title: name.isEmpty ? 'Hapus draft ini?' : 'Hapus draft "$name"?',
    body: 'Draft dihapus dari Trip Saya dan dari akunmu, juga di HP lain. Draft yang sudah dihapus tidak bisa dikembalikan.',
    actions: const [
      DialogAction('Hapus draft', kind: BtnKind.danger, value: true),
      DialogAction('Batal'),
    ],
  );
  if (r != true) return false;
  app.deleteDraft(d);
  if (context.mounted) showNgSnack(context, 'Draft dihapus.');
  return true;
}

/// Menu kartu trip di Trip Saya: pemilik menghapus, anggota lain keluar.
void showTripMenu(BuildContext context, Trip t) {
  final owner = AppScope.read(context).isOwner(t);
  showNgSheet<void>(
    context,
    title: t.title,
    builder: (ctx) => ListRow(
      icon: owner ? 'delete' : 'logout',
      title: owner ? 'Hapus trip' : 'Keluar dari trip',
      danger: true,
      trailing: null,
      padH: 0,
      onTap: () {
        Navigator.pop(ctx);
        owner ? deleteTripFlow(context, t) : leaveTripFlow(context, t);
      },
    ),
  );
}

/// Kalimat tambahan untuk trip yang sudah berjalan atau selesai: catatan perjalanan ikut hilang.
String _lostText(AppState app, Trip t) => switch (app.statusOf(t)) {
  TripStatus.berjalan => '\n\nTrip ini sedang berjalan. Check-in, foto, jurnal, split budget, dan packing list ikut terhapus.',
  TripStatus.selesai => '\n\nTrip ini sudah selesai. Check-in, foto, jurnal, split budget, dan packing list ikut terhapus.',
  _ => '',
};

/// "Hapus trip" (hanya pemilik). Trip pribadi: satu konfirmasi. Trip bersama: pilih hapus untuk semua anggota
/// atau serahkan ke anggota lalu keluar.
Future<void> deleteTripFlow(BuildContext context, Trip t) async {
  final app = AppScope.read(context);
  if (!app.isOwner(t)) return;
  if (!app.isShared(t)) {
    final r = await showNgDialog(
      context,
      icon: 'delete',
      title: 'Hapus trip "${t.title}"?',
      body: 'Trip ini hilang dari Trip Saya, juga di HP lain, dan tidak bisa dikembalikan. '
          'Itinerary asalnya tidak ikut terhapus.${_lostText(app, t)}',
      actions: const [
        DialogAction('Hapus trip', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r == true && context.mounted) await _delete(context, t);
    return;
  }
  final others = app.heirsOf(t).length;
  final choice = await showNgSheet<String>(
    context,
    title: 'Hapus trip bersama',
    sub: 'Ada $others anggota lain di "${t.title}".',
    builder: (ctx) => Column(
      children: [
        ListRow(
          icon: 'key',
          title: 'Serahkan ke anggota lalu keluar',
          sub: 'Trip tetap ada untuk anggota lain.',
          padH: 0,
          onTap: () => Navigator.pop(ctx, 'handover'),
        ),
        const NgDivider(inset: 36, color: AppColors.line),
        ListRow(
          icon: 'delete',
          title: 'Hapus untuk semua anggota',
          sub: 'Trip hilang dari Trip Saya semua anggota.',
          danger: true,
          trailing: null,
          padH: 0,
          onTap: () => Navigator.pop(ctx, 'delete'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  if (choice == 'handover') return _handOver(context, t);
  if (choice != 'delete') return;
  final pending = app.pendingInvitesOf(t).length + t.members.where((m) => m.uid == null && m.invitedUid != null).length;
  final r = await showNgDialog(
    context,
    icon: 'delete',
    title: 'Hapus trip untuk $others anggota lain?',
    body: '"${t.title}" akan dihapus untuk kamu dan $others anggota lain. Mereka mendapat pemberitahuan '
        'bahwa trip ini dihapus pemiliknya.${pending > 0 ? ' $pending undangan yang belum dijawab ikut dibatalkan.' : ''} '
        'Trip yang sudah dihapus tidak bisa dikembalikan.${_lostText(app, t)}',
    actions: [
      DialogAction('Ya, hapus untuk ${others + 1} orang', kind: BtnKind.danger, value: true),
      const DialogAction('Batal'),
    ],
  );
  if (r == true && context.mounted) await _delete(context, t);
}

Future<void> _delete(BuildContext context, Trip t) async {
  final app = AppScope.read(context);
  try {
    await app.deleteTrip(t);
  } catch (e) {
    if (!context.mounted) return;
    showNgSnack(
      context,
      switch (e) {
        OfflineException() => 'Tidak ada koneksi. Trip bersama hanya bisa dihapus saat online.',
        FeatureNotActiveException() => 'Server menolak menghapus trip ini. Coba lagi nanti.',
        _ => 'Trip belum bisa dihapus. Coba lagi.',
      },
      kind: SnackKind.error,
    );
    return;
  }
  if (!context.mounted) return;
  showNgSnack(context, 'Trip "${t.title}" dihapus.');
  Navigator.of(context).popUntil((r) => r.isFirst);
}

/// "Serahkan ke anggota lalu keluar": pilih anggota, konfirmasi, lalu pindah pemilik dan keluar.
Future<void> _handOver(BuildContext context, Trip t) async {
  final app = AppScope.read(context);
  final m = await showNgSheet<Member>(
    context,
    title: 'Serahkan ke siapa?',
    sub: 'Pemilik baru bisa mengelola anggota dan menghapus trip.',
    builder: (ctx) => Column(
      children: [
        for (final x in app.heirsOf(t))
          ListRow(
            lead: Avatar(x.name, size: 36, tint: x.tint, uid: x.uid),
            title: x.name,
            sub: x.role.label,
            padH: 0,
            onTap: () => Navigator.pop(ctx, x),
          ),
      ],
    ),
  );
  if (m == null || !context.mounted) return;
  final r = await showNgDialog(
    context,
    icon: 'key',
    title: 'Serahkan ke ${m.first} lalu keluar?',
    body: '${m.first} jadi pemilik "${t.title}". Kamu keluar dari trip ini dan tidak bisa membukanya lagi sampai diundang.',
    actions: const [
      DialogAction('Serahkan dan keluar', kind: BtnKind.danger, value: true),
      DialogAction('Batal'),
    ],
  );
  if (r != true || !context.mounted) return;
  try {
    await app.handOverAndLeave(t, m);
  } catch (e) {
    if (!context.mounted) return;
    showNgSnack(
      context,
      switch (e) {
        HandOverLeaveException() => '${m.first} sudah jadi pemilik, tapi kamu belum bisa keluar. Coba "Keluar dari trip" di halaman Anggota.',
        FeatureNotActiveException() => FeatureNotActiveException.message,
        OfflineException() => 'Tidak ada koneksi. Trip belum diserahkan.',
        TripConflictException() => 'Trip baru saja diubah anggota lain. Muat ulang lalu coba lagi.',
        _ => 'Trip belum bisa diserahkan. Coba lagi.',
      },
      kind: SnackKind.error,
    );
    return;
  }
  if (!context.mounted) return;
  showNgSnack(context, 'Trip diserahkan ke ${m.first} dan kamu sudah keluar.');
  Navigator.of(context).popUntil((r) => r.isFirst);
}

/// Anggota non-pemilik keluar dari trip. Berhasil: kembali ke halaman awal, trip hilang dari Trip Saya.
Future<void> leaveTripFlow(BuildContext context, Trip trip) async {
  final app = AppScope.read(context);
  final r = await showNgDialog(
    context,
    icon: 'logout',
    title: 'Keluar dari trip?',
    body: 'Kamu tidak bisa lagi membuka "${trip.title}" sampai diundang lagi oleh pemiliknya. Pengeluaran yang kamu catat tetap tersimpan di trip.',
    actions: const [
      DialogAction('Keluar dari trip', kind: BtnKind.danger, value: true),
      DialogAction('Batal'),
    ],
  );
  if (r != true || !context.mounted) return;
  try {
    await app.leaveTrip(trip);
  } catch (e) {
    if (!context.mounted) return;
    showNgSnack(
      context,
      switch (e) {
        FeatureNotActiveException() => FeatureNotActiveException.message,
        OfflineException() => 'Tidak ada koneksi. Kamu masih anggota trip ini.',
        _ => 'Belum bisa keluar dari trip. Coba lagi.',
      },
      kind: SnackKind.error,
    );
    return;
  }
  if (!context.mounted) return;
  showNgSnack(context, 'Kamu keluar dari trip "${trip.title}".');
  Navigator.of(context).popUntil((r) => r.isFirst);
}
