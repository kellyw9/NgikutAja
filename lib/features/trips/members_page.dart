import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

/// 5.11 Shared Trip: anggota, undang, detail anggota, cabut akses.
class MembersPage extends StatelessWidget {
  const MembersPage({super.key, required this.trip});
  final Trip trip;

  static PillKind _kind(MemberRole r) => switch (r) {
    MemberRole.owner => PillKind.solid,
    MemberRole.editor => PillKind.teal,
    MemberRole.viewer => PillKind.neutral,
  };


  Future<void> _remove(BuildContext context, Member m) async {
    final app = AppScope.read(context);
    final r = await showNgDialog(
      context,
      icon: 'person_remove',
      title: 'Hapus ${m.first} dari trip?',
      body: '${m.first} tidak bisa lagi membuka "${trip.title}". Pengeluaran yang dia catat tetap tersimpan.',
      actions: const [
        DialogAction('Hapus akses', kind: BtnKind.danger, value: true),
        DialogAction('Batal'),
      ],
    );
    if (r == true) {
      app.removeMember(trip, m);
      if (context.mounted) showNgSnack(context, 'Akses ${m.first} dicabut.');
    }
  }

  /// Pindahkan kepemilikan ke [m] (dengan konfirmasi). Pemilik lama (akun ini) jadi editor.
  Future<void> _makeOwner(BuildContext context, Member m) async {
    final app = AppScope.read(context);
    final r = await showNgDialog(
      context,
      icon: 'key',
      title: 'Jadikan ${m.first} pemilik?',
      body: '${m.first} jadi pemilik "${trip.title}" dan bisa mengelola anggota. Kamu tetap di trip ini dengan akses "Bisa edit".',
      actions: const [
        DialogAction('Jadikan pemilik', value: true),
        DialogAction('Batal'),
      ],
    );
    if (r != true || !context.mounted) return;
    try {
      await app.transferOwner(trip, m);
    } catch (e) {
      if (!context.mounted) return;
      showNgSnack(
        context,
        switch (e) {
          FeatureNotActiveException() => FeatureNotActiveException.message,
          OfflineException() => 'Tidak ada koneksi. Kepemilikan belum dipindahkan.',
          TripConflictException() => 'Trip baru saja diubah anggota lain. Muat ulang lalu coba lagi.',
          _ => 'Kepemilikan belum bisa dipindahkan. Coba lagi.',
        },
        kind: SnackKind.error,
      );
      return;
    }
    if (context.mounted) showNgSnack(context, '${m.first} sekarang pemilik trip ini.', kind: SnackKind.success);
  }

  void _detail(BuildContext context, Member m) {
    final app = AppScope.read(context);
    showNgSheet<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Gap(
          16,
          children: [
            Row(
              children: [
                Avatar(m.name, size: 52, tint: m.tint, uid: m.uid),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, style: AppText.h2),
                      const SizedBox(height: 2),
                      Text(
                        joinHandle(shownHandle(m.uid ?? m.invitedUid ?? '', m.handle), m.joined != null ? '${m.invitedUid != null ? 'diundang' : 'bergabung'} ${m.joined}' : ''),
                        style: AppText.small.muted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hak akses', style: AppText.bodyStrong),
                const SizedBox(height: 6),
                RadioRow(title: 'Lihat', selected: m.role == MemberRole.viewer, onTap: () => set(() => app.setRole(m, MemberRole.viewer))),
                RadioRow(title: 'Edit', selected: m.role == MemberRole.editor, onTap: () => set(() => app.setRole(m, MemberRole.editor))),
              ],
            ),
            // Hanya anggota yang sudah bergabung (punya akun) yang bisa jadi pemilik.
            if (m.uid != null)
              NgButton(
                'Jadikan pemilik',
                kind: BtnKind.secondary,
                icon: 'key',
                expand: true,
                onPressed: () {
                  Navigator.pop(ctx);
                  _makeOwner(context, m);
                },
              ),
            NgButton(
              'Hapus dari trip',
              kind: BtnKind.dangerText,
              icon: 'person_remove',
              expand: true,
              onPressed: () {
                Navigator.pop(ctx);
                _remove(context, m);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Anggota non-pemilik keluar dari trip. Berhasil: kembali ke halaman awal, trip hilang dari Trip Saya.
  Future<void> _leave(BuildContext context) async {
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

  Future<void> _cancelInvite(BuildContext context, TripInvite i) async {
    final app = AppScope.read(context);
    final r = await showNgDialog(
      context,
      icon: 'person_remove',
      title: 'Batalkan undangan ${i.toHandle}?',
      body: '${i.toName} tidak bisa lagi menerima undangan ke "${trip.title}".',
      actions: const [
        DialogAction('Batalkan undangan', kind: BtnKind.danger, value: true),
        DialogAction('Kembali'),
      ],
    );
    if (r != true) return;
    try {
      await app.cancelInvite(i);
      if (context.mounted) showNgSnack(context, 'Undangan ${i.toHandle} dibatalkan.');
    } catch (e) {
      if (context.mounted) {
        showNgSnack(context, e is OfflineException ? 'Tidak ada koneksi. Undangan belum dibatalkan.' : 'Undangan belum bisa dibatalkan. Coba lagi.', kind: SnackKind.error);
      }
    }
  }

  /// Undang anggota: username diperiksa ke profil akun, lalu dikirim sebagai undangan (invites/).
  /// Fitur undangan di server belum aktif: disimpan dengan cara sementara (anggota "Diundang").
  /// Link undangan belum ditampilkan karena belum bisa dipakai.
  void _invite(BuildContext context) {
    final app = AppScope.read(context);
    final input = TextEditingController();
    var role = MemberRole.editor;
    String? err;
    var checking = false;
    showNgSheet<void>(
      context,
      title: 'Undang anggota',
      dispose: [input],
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Gap(
          16,
          children: [
            NgField(label: 'Username', icon: 'person_add', controller: input, hint: '@username', error: err, autofocus: true),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hak akses', style: AppText.bodyStrong),
                const SizedBox(height: 6),
                RadioRow(
                  title: 'Lihat',
                  sub: 'Bisa membuka jadwal dan catatan',
                  selected: role == MemberRole.viewer,
                  onTap: () => set(() => role = MemberRole.viewer),
                ),
                RadioRow(
                  title: 'Edit',
                  sub: 'Bisa mengubah jadwal dan pengeluaran',
                  selected: role == MemberRole.editor,
                  onTap: () => set(() => role = MemberRole.editor),
                ),
              ],
            ),
            NgButton(
              'Kirim undangan',
              expand: true,
              loading: checking,
              onPressed: checking
                  ? null
                  : () async {
                      set(() {
                        checking = true;
                        err = null;
                      });
                      final (p, e) = await app.checkInvitee(trip, input.text);
                      if (!ctx.mounted) return;
                      if (p == null) {
                        set(() {
                          checking = false;
                          err = e;
                        });
                        return;
                      }
                      final bool sent;
                      try {
                        sent = await app.sendInvite(trip, p, role);
                      } catch (e) {
                        if (!ctx.mounted) return;
                        set(() {
                          checking = false;
                          err = e is OfflineException ? 'Tidak ada koneksi. Coba lagi setelah tersambung.' : 'Undangan belum terkirim. Coba lagi.';
                        });
                        return;
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        showNgSnack(
                          context,
                          sent
                              ? '${p.handle} diundang. Dia bergabung setelah menerima undangan.'
                              : '${p.handle} ditambahkan. Akses ke trip aktif setelah fitur undangan tersedia.',
                          kind: SnackKind.success,
                        );
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    // Pemilik ditentukan dari UID (ownerId), bukan dari handle yang bisa diganti.
    final ownerIsMe = app.isOwner(trip);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: 'Anggota trip', sub: trip.title),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
        children: [
          BoxList(
            inset: 56,
            children: [
              for (var i = 0; i < trip.members.length; i++)
                Tap(
                  onTap: i == 0 || !ownerIsMe ? null : () => _detail(context, trip.members[i]),
                  child: SizedBox(
                    height: 60,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 14, right: 12),
                      child: Row(
                        children: [
                          Avatar(trip.members[i].name, size: 36, tint: trip.members[i].tint, uid: trip.members[i].uid ?? trip.members[i].invitedUid),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  i == 0 && ownerIsMe ? '${trip.members[i].name} (kamu)' : trip.members[i].name,
                                  style: AppText.bodyStrong,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  joinHandle(
                                    shownHandle(trip.members[i].uid ?? trip.members[i].invitedUid ?? '', trip.members[i].handle),
                                    trip.members[i].invitedUid != null ? trip.members[i].role.label : '',
                                  ),
                                  style: AppText.small.muted,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          trip.members[i].invitedUid != null
                              ? const Pill('Diundang', kind: PillKind.warning)
                              : Pill(trip.members[i].role.label, kind: _kind(trip.members[i].role)),
                          const SizedBox(width: 8),
                          i > 0 && ownerIsMe ? const AppIcon('chevron_right', size: 20, color: AppColors.muted) : const SizedBox(width: 20),
                        ],
                      ),
                    ),
                  ),
                ),
              // Undangan yang belum dijawab (invites/).
              for (final inv in app.pendingInvitesOf(trip))
                SizedBox(
                  height: 60,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 14, right: 4),
                    child: Row(
                      children: [
                        Avatar(inv.toName, size: 36, tint: inv.toTint, uid: inv.toUid),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(inv.toName, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 2),
                              Text('${inv.toHandle}, ${inv.role.label}', style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                        const Pill('Diundang', kind: PillKind.warning),
                        if (ownerIsMe) NgButton('Batalkan', kind: BtnKind.text, size: BtnSize.md, onPressed: () => _cancelInvite(context, inv)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Anggota "Bisa edit" boleh mengubah jadwal dan menambah pengeluaran. "Hanya lihat" hanya bisa melihat trip.',
            style: AppText.small.muted,
          ),
        ],
      ),
      bottomNavigationBar: ownerIsMe
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
                child: NgButton('Undang anggota', icon: 'person_add', expand: true, onPressed: () => _invite(context)),
              ),
            )
          // Editor dan viewer boleh keluar sendiri; pemilik tidak.
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
                child: NgButton('Keluar dari trip', kind: BtnKind.dangerText, icon: 'logout', expand: true, onPressed: () => _leave(context)),
              ),
            ),
    );
  }
}
