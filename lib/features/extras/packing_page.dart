import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

/// 7.2 Packing List.
/// - Semua anggota (termasuk viewer) mencentang. Centangnya PRIBADI ([Trip.packChecked]): A mencentang,
///   B tidak ikut tercentang. Disimpan TripStore di trips/{tripId}/packChecks/{uid}.
/// - Pemilik dan editor: tambah, ubah nama, geser untuk hapus barang; ubah nama dan hapus grup.
class PackingPage extends StatefulWidget {
  const PackingPage({super.key, required this.trip});
  final Trip trip;

  @override
  State<PackingPage> createState() => _PackingPageState();
}

class _PackingPageState extends State<PackingPage> {
  final input = TextEditingController();

  /// Grup tujuan barang baru. Grup yang belum ada dibuat saat barang pertamanya ditambahkan.
  String _group = 'Lainnya';

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _add() {
    final v = input.text.trim();
    if (v.isEmpty) return;
    final t = widget.trip;
    AppScope.read(context).updateTrip(t, () {
      var g = t.packing.where((g) => g.name == _group).firstOrNull;
      if (g == null) {
        g = PackGroup(_group, []);
        t.packing.add(g);
      }
      g.items.add(PackItem(v));
    });
    input.clear();
  }

  Future<void> _pickGroup() async {
    final c = TextEditingController();
    final names = {'Lainnya', for (final g in widget.trip.packing) g.name};
    final r = await showNgSheet<String>(
      context,
      title: 'Masukkan ke grup',
      dispose: [c],
      scroll: true,
      builder: (ctx) => Gap(
        16,
        children: [
          BoxList(
            children: [
              for (final n in names)
                Tap(
                  onTap: () => Navigator.pop(ctx, n),
                  child: SizedBox(
                    height: 48,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Expanded(child: Text(n, style: AppText.body)),
                          if (n == _group) const AppIcon('check', size: 18, color: AppColors.primaryStrong),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          NgField(label: 'Grup baru', hint: 'Mis. Perlengkapan mandi', controller: c),
          NgButton('Pakai grup baru', kind: BtnKind.secondary, expand: true, onPressed: () => Navigator.pop(ctx, c.text.trim())),
        ],
      ),
    );
    if (r == null || r.isEmpty || !mounted) return;
    setState(() => _group = r);
  }

  Future<void> _editGroup(PackGroup g) async {
    final c = TextEditingController(text: g.name);
    final r = await showNgSheet<String>(
      context,
      title: 'Ubah grup',
      sub: '${g.items.length} barang',
      dispose: [c],
      builder: (ctx) => Gap(
        16,
        children: [
          NgField(label: 'Nama grup', controller: c, autofocus: true),
          NgButton('Simpan', expand: true, onPressed: () => Navigator.pop(ctx, c.text.trim())),
          NgButton('Hapus grup beserta isinya', kind: BtnKind.dangerText, icon: 'delete', expand: true, onPressed: () => Navigator.pop(ctx, '')),
        ],
      ),
    );
    if (r == null || !mounted) return;
    final app = AppScope.read(context);
    final t = widget.trip;
    if (r.isEmpty) {
      final i = t.packing.indexOf(g);
      if (!app.updateTrip(t, () => t.packing.remove(g))) return;
      showNgSnack(
        context,
        'Grup ${g.name} dihapus.',
        action: 'Urungkan',
        onAction: () => app.updateTrip(t, () => t.packing.insert(i.clamp(0, t.packing.length), g)),
      );
      return;
    }
    if (r == g.name) return;
    if (t.packing.any((x) => x != g && x.name == r)) {
      showNgSnack(context, 'Grup $r sudah ada.', kind: SnackKind.error);
      return;
    }
    final old = g.name;
    app.updateTrip(t, () => g.name = r);
    if (_group == old) setState(() => _group = r);
  }

  Future<void> _edit(PackGroup g, PackItem it) async {
    final c = TextEditingController(text: it.name);
    final r = await showNgSheet<String>(
      context,
      title: 'Ubah barang',
      dispose: [c],
      builder: (ctx) => Gap(
        16,
        children: [
          NgField(label: 'Nama barang', controller: c, autofocus: true),
          NgButton('Simpan', expand: true, onPressed: () => Navigator.pop(ctx, c.text.trim())),
          NgButton('Hapus barang', kind: BtnKind.dangerText, icon: 'delete', expand: true, onPressed: () => Navigator.pop(ctx, '')),
        ],
      ),
    );
    if (r == null || !mounted) return;
    if (r.isEmpty) {
      _remove(g, it);
    } else {
      // Id barang tetap, jadi centang semua anggota ikut pada nama barunya.
      AppScope.read(context).updateTrip(widget.trip, () => it.name = r);
    }
  }

  void _remove(PackGroup g, PackItem it) {
    final i = g.items.indexOf(it);
    if (!AppScope.read(context).updateTrip(widget.trip, () => g.items.remove(it))) return;
    showNgSnack(
      context,
      '${it.name} dihapus.',
      action: 'Urungkan',
      onAction: () => AppScope.read(context).updateTrip(widget.trip, () => g.items.insert(i.clamp(0, g.items.length), it)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = widget.trip;
    final all = t.packCount;
    final done = t.packedCount;
    // Viewer (Hanya lihat): daftar hanya dibaca, tapi tetap bisa mencentang miliknya sendiri.
    final canEdit = app.canEdit(t);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(title: 'Packing list', sub: t.title),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24)),
        children: [
          Gap(
            16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('$done dari $all barang siap', style: AppText.bodyStrong)),
                      Text('${all - done} barang tersisa', style: AppText.small.muted),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Progress(all == 0 ? 0 : done / all),
                  if (app.isShared(t)) ...[
                    const SizedBox(height: 6),
                    Text('Centang hanya untukmu. Anggota lain mencentang bawaannya sendiri.', style: AppText.small.muted),
                  ],
                ],
              ),
              if (all == 0) Text(canEdit ? 'Belum ada barang. Tambahkan di kolom bawah.' : 'Belum ada barang.', style: AppText.body.muted),
              for (final g in t.packing.where((g) => g.items.isNotEmpty))
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(g.name, style: AppText.bodyStrong)),
                        if (canEdit)
                          IconBtn('edit', label: 'Ubah grup ${g.name}', size: 36, iconSize: 16, color: AppColors.muted, onTap: () => _editGroup(g)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    BoxList(
                      inset: 42,
                      padV: 0,
                      children: [
                        for (final it in g.items)
                          Dismissible(
                            key: ValueKey(it.id),
                            direction: canEdit ? DismissDirection.endToStart : DismissDirection.none,
                            background: Container(
                              color: AppColors.negative,
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const AppIcon('delete', size: 18, color: AppColors.white),
                                  const SizedBox(width: 6),
                                  Text('Hapus', style: AppText.smallStrong.white),
                                ],
                              ),
                            ),
                            onDismissed: (_) => _remove(g, it),
                            child: Semantics(
                              checked: t.isPacked(it),
                              child: Tap(
                                onTap: () => app.togglePacked(t, it),
                                child: SizedBox(
                                  height: 48,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 12),
                                    child: Row(
                                      children: [
                                        CheckMark(t.isPacked(it)),
                                        const SizedBox(width: 10),
                                        Expanded(child: Text(it.name, style: AppText.body.c(t.isPacked(it) ? AppColors.muted : AppColors.ink))),
                                        if (canEdit)
                                          IconBtn(
                                            'edit',
                                            label: 'Ubah ${it.name}',
                                            size: 40,
                                            iconSize: 18,
                                            color: AppColors.muted,
                                            onTap: () => _edit(g, it),
                                          )
                                        else
                                          const SizedBox(width: 12),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              if (canEdit)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextLink('Masuk ke grup: $_group', icon: 'keyboard_arrow_down', onTap: _pickGroup),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: NgField(
                            controller: input,
                            hint: 'Tambah barang bawaan...',
                            icon: 'add',
                            onSubmitted: (_) => _add(),
                            textInputAction: TextInputAction.done,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconBtn('check', label: 'Tambahkan barang', bg: AppColors.ink, color: AppColors.white, size: 48, onTap: _add),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
