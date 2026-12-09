import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

/// 9.3 Daftar Follower dan 9.4 Daftar Following.
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.followers});
  final bool followers;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = widget.followers ? app.myFollowers : app.myFollowing;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: NgAppBar(
        title: widget.followers ? 'Pengikut' : 'Mengikuti',
        sub: widget.followers ? '${app.me.followers} pengikut' : '${app.me.following} mengikuti',
      ),
      body: ListView(
        padding: withNavInset(context, const EdgeInsets.symmetric(vertical: 8)),
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) const NgDivider(inset: kMargin + 52),
            SizedBox(
              height: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: kMargin),
                child: Row(
                  children: [
                    Avatar(list[i].name, size: 40, tint: list[i].tint),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(list[i].name, style: AppText.bodyStrong),
                          const SizedBox(height: 2),
                          Text(list[i].handle, style: AppText.small.muted),
                        ],
                      ),
                    ),
                    _btn(app, list[i]),
                  ],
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

  Widget _btn(AppState app, Person p) {
    final on = app.following.contains(p.id);
    final label = on ? 'Mengikuti' : (widget.followers ? 'Ikuti balik' : 'Ikuti');
    return NgButton(
      label,
      kind: on ? BtnKind.ghost : BtnKind.secondary,
      size: BtnSize.md,
      onPressed: () => app.toggleFollow(
        // Pakai objek creator yang sudah dimuat supaya angka pengikutnya ikut berubah.
        app.itineraries.where((x) => x.creator.id == p.id).firstOrNull?.creator ??
            Creator(id: p.id, name: p.name, handle: p.handle, tint: p.tint, bio: '', followers: 0, following: 0),
      ),
    );
  }
}
