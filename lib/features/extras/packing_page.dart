import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

/// 7.2 Packing List: centang, ubah nama, geser untuk hapus, tambah barang.
class PackingPage extends StatefulWidget {
  const PackingPage({super.key, required this.trip});
  final Trip trip;

  @override
  State<PackingPage> createState() => _PackingPageState();
}

class _PackingPageState extends State<PackingPage> {
  final input = TextEditingController();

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
      var g = t.packing.where((g) => g.name == 'Lainnya').firstOrNull;
      if (g == null) {
        g = PackGroup('Lainnya', []);
        t.packing.add(g);
      }
      g.items.add(PackItem(v));
    });
    input.clear();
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
    final all = t.packing.expand((g) => g.items).toList();
    final done = all.where((x) => x.done).length;
    // Viewer (Hanya lihat): daftar hanya dibaca.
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
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('$done dari ${all.length} barang siap', style: AppText.bodyStrong)),
                      Text('${all.length - done} barang tersisa', style: AppText.small.muted),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Progress(all.isEmpty ? 0 : done / all.length),
                ],
              ),
              if (all.isEmpty) Text(canEdit ? 'Belum ada barang. Tambahkan di kolom bawah.' : 'Belum ada barang.', style: AppText.body.muted),
              for (final g in t.packing.where((g) => g.items.isNotEmpty))
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.name, style: AppText.bodyStrong),
                    const SizedBox(height: 6),
                    BoxList(
                      inset: 42,
                      padV: 0,
                      children: [
                        for (final it in g.items)
                          Dismissible(
                            key: ObjectKey(it),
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
                              checked: it.done,
                              child: Tap(
                                onTap: canEdit ? () => app.updateTrip(t, () => it.done = !it.done) : null,
                                child: SizedBox(
                                  height: 48,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 12),
                                    child: Row(
                                      children: [
                                        CheckMark(it.done),
                                        const SizedBox(width: 10),
                                        Expanded(child: Text(it.name, style: AppText.body.c(it.done ? AppColors.muted : AppColors.ink))),
                                        if (canEdit)
                                          IconBtn(
                                            'edit',
                                            label: 'Ubah ${it.name}',
                                            size: 40,
                                            iconSize: 18,
                                            color: AppColors.muted,
                                            onTap: () => _edit(g, it),
                                          ),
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
    );
  }
}
