import 'package:flutter/material.dart';

import '../core/colors.dart';

/// Setelan "kurangi gerakan" di HP aktif: animasi dilewati, isi langsung tampil.
bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Muncul dengan memudar dan naik sedikit. [delay] untuk menampilkan beberapa bagian berurutan.
class Entrance extends StatelessWidget {
  const Entrance({super.key, required this.child, this.delay = Duration.zero, this.dy = 12, this.duration = const Duration(milliseconds: 280)});
  final Widget child;
  final Duration delay;
  final double dy;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final total = delay + duration;
    final start = delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * dy), child: c),
      ),
    );
  }
}

/// Membesar dengan sedikit pantulan. Untuk ikon di momen berhasil (pembayaran, publish).
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    const run = Duration(milliseconds: 420);
    final total = delay + run;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(delay.inMicroseconds / total.inMicroseconds, 1, curve: Curves.easeOutBack),
      child: child,
      builder: (_, t, c) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: .6 + .4 * t, child: c),
      ),
    );
  }
}

/// Pudar-silang dengan sedikit membesar (pola "fade through" Material) untuk pergantian
/// konteks yang tidak berhierarki: splash ke onboarding, login ke Explore, logout.
/// Navigasi biasa (buka detail, kembali) tetap memakai transisi bawaan HP.
Widget fadeThrough(Widget child, Animation<double> animation) => FadeTransition(
  opacity: CurvedAnimation(
    parent: animation,
    curve: const Interval(.3, 1, curve: Curves.easeOut),
  ),
  child: ScaleTransition(
    scale: Tween(begin: .96, end: 1.0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
    child: child,
  ),
);

/// Ganti isi satu layar dengan [fadeThrough]. Kunci [id] menentukan kapan isinya dianggap berganti.
class FadeSwitch extends StatelessWidget {
  const FadeSwitch({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 400),
    transitionBuilder: fadeThrough,
    // Halaman penuh: isi lama dan baru sama-sama mengisi layar selama transisi. Latar krem
    // di belakangnya supaya saat keduanya setengah transparan yang terlihat bukan latar jendela HP.
    layoutBuilder: (current, previous) => ColoredBox(
      color: AppColors.ground,
      child: Stack(fit: StackFit.expand, children: [...previous, ?current]),
    ),
    child: KeyedSubtree(key: ValueKey(id), child: child),
  );
}

/// Rute dengan [fadeThrough]. Dipakai resetTo (ganti seluruh tumpukan halaman).
class FadeThroughRoute<T> extends PageRouteBuilder<T> {
  FadeThroughRoute({required WidgetBuilder builder})
    : super(
        transitionDuration: const Duration(milliseconds: 400),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (context, _, _) => builder(context),
        // Tumpukan lama sudah dilepas saat resetTo, jadi halaman baru memudar di atas latar krem,
        // bukan di atas latar jendela HP (putih/hitam) atau splash HTML di web.
        transitionsBuilder: (context, animation, _, child) => reduceMotion(context)
            ? child
            : ColoredBox(color: AppColors.ground, child: fadeThrough(child, animation)),
      );
}

/// Isi tab bawah muncul dengan memudar saat tab berganti, supaya perpindahan tab terbaca
/// tanpa menggeser layar. Isi tab tetap hidup (IndexedStack), hanya tampilannya yang dipudarkan.
class TabFade extends StatefulWidget {
  const TabFade({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<TabFade> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 220), value: 1);

  @override
  void didUpdateWidget(TabFade old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && !reduceMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut),
    child: ScaleTransition(
      scale: Tween(begin: .985, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic)),
      child: widget.child,
    ),
  );
}

/// Centang yang tergambar dari kiri ke kanan. Untuk momen "berhasil" (bayar, publish,
/// adopt, check-in): mata mengikuti garisnya, jadi statusnya terbaca sebelum teksnya dibaca.
class DrawnCheck extends StatelessWidget {
  const DrawnCheck({super.key, this.size = 28, required this.color, this.delay = const Duration(milliseconds: 160)});
  final double size;
  final Color color;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    const run = Duration(milliseconds: 380);
    final total = delay + run;
    return Semantics(
      label: 'Berhasil',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? 1 : 0, end: 1),
        duration: still ? Duration.zero : total,
        curve: Interval(still ? 0 : delay.inMicroseconds / total.inMicroseconds, 1, curve: Curves.easeOutCubic),
        builder: (_, t, _) => CustomPaint(size: Size.square(size), painter: _CheckPainter(t, color)),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    if (t <= 0) return;
    // Bentuk mengikuti ikon "check" Material: dua ruas, ruas pendek lalu ruas panjang.
    final path = Path()
      ..moveTo(s.width * .2, s.height * .53)
      ..lineTo(s.width * .41, s.height * .73)
      ..lineTo(s.width * .82, s.height * .3);
    final m = path.computeMetrics().first;
    canvas.drawPath(
      m.extractPath(0, m.length * t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s.width * .1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t || old.color != color;
}
