import 'package:flutter/material.dart';

import '../../widgets/ui.dart';

/// Suara video dan musik postingan, berlaku di feed Explore dan postingan layar penuh.
/// Awalnya mati, seperti Instagram; pilihan penonton diingat selama aplikasi terbuka.
final postSound = ValueNotifier<bool>(false);

/// Tombol speaker bulat di atas foto atau video: nyalakan atau matikan suara postingan.
class SoundToggle extends StatelessWidget {
  const SoundToggle({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: postSound,
    builder: (context, on, _) => Semantics(
      button: true,
      toggled: on,
      label: on ? 'Matikan suara' : 'Nyalakan suara',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => postSound.value = !on,
          customBorder: const CircleBorder(),
          focusColor: AppColors.white.withValues(alpha: .25),
          // Area sentuh 44 x 44; lingkaran yang terlihat lebih kecil.
          child: SizedBox.square(
            dimension: size < 44 ? 44 : size,
            child: Center(
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                child: AppIcon(on ? 'volume_up' : 'volume_off', size: size * .56, color: AppColors.white),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
