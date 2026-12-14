import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/ui.dart';
import 'friends_pages.dart';

/// Teks itinerary untuk dibagikan ke aplikasi lain.
String itineraryShareText(Itinerary it) =>
    '${it.title}\n${it.days} hari di ${it.region}, oleh ${handleOrName(it.creator.id, it.creator.handle, it.creator.name)}. Lihat dan adopt rutenya di aplikasi NgikutAja.';

/// Bagikan itinerary: kirim ke teman lewat chat (pilih beberapa sekaligus), atau ke aplikasi lain.
Future<void> showShareSheet(BuildContext context, Itinerary it) {
  final app = AppScope.read(context);
  // Tamu belum punya teman: langsung ke lembar bagikan bawaan HP.
  if (!app.loggedIn) return shareText(itineraryShareText(it), subject: it.title);
  return showNgSheet<void>(context, title: 'Bagikan', builder: (_) => _ShareBody(it));
}

class _ShareBody extends StatefulWidget {
  const _ShareBody(this.it);
  final Itinerary it;

  @override
  State<_ShareBody> createState() => _ShareBodyState();
}

class _ShareBodyState extends State<_ShareBody> {
  final search = TextEditingController();
  final note = TextEditingController();
  final picked = <String>{};

  @override
  void dispose() {
    search.dispose();
    note.dispose();
    super.dispose();
  }

  void _send(AppState app) {
    final to = app.friends.where((p) => picked.contains(p.id)).toList();
    final n = app.shareItinerary(widget.it, to, note: note.text);
    Navigator.pop(context);
    showNgSnack(context, n == 1 ? 'Dikirim ke ${to.first.name}.' : 'Dikirim ke $n teman.', kind: SnackKind.success);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final q = search.text.trim().toLowerCase();
    final friends = app.friendsByChat.where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || p.handle.toLowerCase().contains(q)).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (app.friends.isNotEmpty) ...[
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
                    controller: search,
                    style: AppText.body,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration.collapsed(hintText: 'Cari teman', hintStyle: AppText.body.muted),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .35),
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 4,
                runSpacing: 12,
                children: [
                  for (final p in friends)
                    _FriendPick(
                      p,
                      picked: picked.contains(p.id),
                      online: app.isOnline(p.id),
                      onTap: () => setState(() => picked.contains(p.id) ? picked.remove(p.id) : picked.add(p.id)),
                    ),
                  if (friends.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text('Tidak ada teman dengan nama itu.', style: AppText.body.muted)),
                ],
              ),
            ),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Tambahkan teman dulu untuk berbagi itinerary lewat chat.', style: AppText.body.muted),
          ),
        const SizedBox(height: 12),
        if (picked.isNotEmpty) ...[
          TextField(
            controller: note,
            maxLength: 1000,
            style: AppText.body,
            decoration: InputDecoration(
              hintText: 'Tulis pesan (opsional)',
              hintStyle: AppText.body.muted,
              counterText: '',
              isDense: true,
              filled: true,
              fillColor: AppColors.surfaceSoft,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.control), borderSide: const BorderSide(color: AppColors.control)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.control), borderSide: const BorderSide(color: AppColors.control)),
            ),
          ),
          const SizedBox(height: 12),
          NgButton(picked.length == 1 ? 'Kirim' : 'Kirim ke ${picked.length} teman', icon: 'arrow_forward', expand: true, onPressed: () => _send(app)),
        ] else
          Row(
            children: [
              _ShareAction(
                icon: 'share',
                label: 'Aplikasi lain',
                onTap: () {
                  Navigator.pop(context);
                  shareText(itineraryShareText(widget.it), subject: widget.it.title);
                },
              ),
              const SizedBox(width: 8),
              _ShareAction(
                icon: 'content_copy',
                label: 'Salin teks',
                onTap: () {
                  Clipboard.setData(ClipboardData(text: itineraryShareText(widget.it)));
                  Navigator.pop(context);
                  showNgSnack(context, 'Teks itinerary disalin.');
                },
              ),
              if (app.friends.isEmpty) ...[
                const SizedBox(width: 8),
                _ShareAction(
                  icon: 'person_add',
                  label: 'Tambah teman',
                  onTap: () {
                    Navigator.pop(context);
                    push(context, const AddFriendPage());
                  },
                ),
              ],
            ],
          ),
      ],
    );
  }
}

/// Satu teman di grid: avatar dengan tanda centang saat dipilih, nama di bawahnya.
class _FriendPick extends StatelessWidget {
  const _FriendPick(this.p, {required this.picked, required this.online, required this.onTap});
  final Person p;
  final bool picked;
  final bool online;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: picked,
    label: p.name,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 76,
        child: ExcludeSemantics(
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  OnlineAvatar(p.name, size: 56, tint: p.tint, online: online && !picked, uid: p.id),
                  if (picked)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(color: AppColors.ink, shape: BoxShape.circle, border: Border.all(color: AppColors.surface, width: 2)),
                        child: const AppIcon('check', size: 14, color: AppColors.white),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(p.name, style: picked ? AppText.smallStrong : AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ShareAction extends StatelessWidget {
  const _ShareAction({required this.icon, required this.label, required this.onTap});
  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Tap(
      onTap: onTap,
      radius: 8,
      label: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: AppColors.sunk, shape: BoxShape.circle),
              child: AppIcon(icon),
            ),
            const SizedBox(height: 6),
            Text(label, style: AppText.small, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
