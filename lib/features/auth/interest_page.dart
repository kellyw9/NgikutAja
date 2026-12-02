import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../shell/home_shell.dart';

/// Onboarding halaman 3: pilih minat. Muncul sekali, tepat setelah Register.
class InterestPage extends StatefulWidget {
  const InterestPage({super.key});

  @override
  State<InterestPage> createState() => _InterestPageState();
}

class _InterestPageState extends State<InterestPage> {
  final Set<String> picked = {'Kuliner', 'Budaya'};

  static const interests = [
    ('Alam', 'Danau, bukit, dan pantai', 'toba'),
    ('Kuliner', 'Sarapan pasar sampai makan malam', 'soto'),
    ('Budaya', 'Istana, rumah tua, dan museum', 'maimun'),
  ];

  void _finish() {
    AppScope.read(context).setInterests(picked.isEmpty ? {'Alam', 'Kuliner', 'Budaya'} : picked);
    resetTo(context, const HomeShell());
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion(
      value: kDarkIcons,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 56,
                child: Padding(
                  padding: const EdgeInsets.only(left: kMargin, right: 8),
                  child: Row(
                    children: [
                      const Spacer(),
                      NgButton('Lewati', kind: BtnKind.text, size: BtnSize.md, onPressed: _finish),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Kamu suka liburan yang seperti apa?', style: AppText.h1),
                      const SizedBox(height: 12),
                      Text('Pilih satu atau lebih. Feed Explore akan mendahulukan itinerary yang sesuai.', style: AppText.body.muted),
                      const SizedBox(height: 24),
                      for (final (t, sub, img) in interests) ...[
                        _InterestCard(
                          title: t,
                          sub: sub,
                          photo: img,
                          on: picked.contains(t),
                          onTap: () => setState(() => picked.contains(t) ? picked.remove(t) : picked.add(t)),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Text(picked.isEmpty ? 'Pilih minimal satu minat' : '${picked.length} minat dipilih', style: AppText.small.muted),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 24),
                child: NgButton('Mulai cari itinerary', expand: true, onPressed: picked.isEmpty ? null : _finish),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InterestCard extends StatelessWidget {
  const _InterestCard({required this.title, required this.sub, required this.photo, required this.on, required this.onTap});
  final String title;
  final String sub;
  final String photo;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: on,
    child: NgCard(
      onTap: onTap,
      padding: const EdgeInsets.all(10),
      border: on ? AppColors.teal : AppColors.surface,
      borderWidth: on ? 2 : 0,
      child: Row(
        children: [
          Photo(photo, width: 104, height: 84, radius: AppRadius.inner),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.title),
                const SizedBox(height: 2),
                Text(sub, style: AppText.small.muted),
              ],
            ),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: AppIcon(on ? 'check_circle' : 'radio_button_unchecked', size: 26, filled: on, color: on ? AppColors.teal : AppColors.muted),
            ),
          ),
        ],
      ),
    ),
  );
}