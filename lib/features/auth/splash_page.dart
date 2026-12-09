import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import '../../widgets/wordmark.dart' as brand;

/// 1.1 Splash. Splash bawaan HP hanya warna tinta (lihat flutter_native_splash di pubspec),
/// jadi komposisi logo.png ini muncul memudar dari layar tinta yang sama, lalu satu jejak kuning
/// menelusuri rute sampai titik 3 dan titik itu berubah selesai: "ngikut" rute sampai tujuan.
/// Setelah itu [onDone] dipanggil dan AuthWrapper pindah halaman.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key, required this.onDone, this.waiting = false, this.still = false});
  final VoidCallback onDone;

  /// Langsung tampil di bingkai akhir tanpa animasi (dipakai selama data akun dimuat).
  final bool still;

  /// Status login dari Firebase belum terbaca. Indikator muat baru muncul kalau animasi sudah selesai.
  final bool waiting;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  // 0-0.18 komposisi muncul, 0.18-0.72 jejak berjalan, 0.72-1 titik 3 selesai dan jejak memudar.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  /// Tahap pertama: maskot Tunas meloncat masuk dan melambai, sebelum logo muncul.
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.still || reduceMotion(context)) {
      _intro.value = 1;
      _c.value = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    } else {
      _intro.forward().whenComplete(() {
        if (mounted) _c.forward().whenComplete(_finish);
      });
    }
  }

  void _finish() {
    if (!mounted) return;
    setState(() {}); // indikator muat bisa tampil kalau masih menunggu Firebase
    widget.onDone();
  }

  @override
  void dispose() {
    _intro.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion(
      value: kLightIcons,
      child: Scaffold(
        backgroundColor: AppColors.ink,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_intro, _c]),
                    builder: (context, logo) {
                      // Tunas meloncat masuk (membesar dengan pantulan), lalu logo tumbuh di bawahnya.
                      final pop = Curves.easeOutBack.transform(_intro.value);
                      final logoIn = Curves.easeOut.transform((_c.value / .18).clamp(0.0, 1.0));
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: (_intro.value * 4).clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: .3 + .7 * pop,
                              child: const Mascot(mood: MascotMood.wave, size: 120, semanticLabel: 'Tunas, maskot NgikutAja, melambai'),
                            ),
                          ),
                          ClipRect(
                            child: Align(
                              alignment: Alignment.topCenter,
                              heightFactor: logoIn,
                              child: Opacity(
                                opacity: logoIn,
                                child: Padding(padding: const EdgeInsets.only(top: 20), child: logo),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 240,
                          height: 64,
                          child: AnimatedBuilder(
                            animation: _c,
                            builder: (context, _) {
                              final t = _c.value;
                              final trace = Curves.easeInOutCubic.transform(((t - .18) / .54).clamp(0.0, 1.0));
                              final fade = 1 - ((t - .78) / .22).clamp(0.0, 1.0);
                              final arrived = t >= .72;
                              // Titik 3 membesar sedikit saat jejak tiba, lalu kembali.
                              final pop = arrived ? 1 + .18 * Curves.easeOut.transform(1 - ((t - .72) / .28).clamp(0.0, 1.0)) : 1.0;
                              return Stack(
                                children: [
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _RoutePainter(trace: trace, traceOpacity: fade),
                                    ),
                                  ),
                                  const Positioned(left: 1, top: 37, child: Marker(1, state: MarkerState.done, size: 26)),
                                  const Positioned(left: 107, top: 1, child: Marker(2, state: MarkerState.done, size: 26)),
                                  Positioned(
                                    left: 213,
                                    top: 17,
                                    child: Transform.scale(
                                      scale: pop,
                                      child: Marker(3, state: arrived ? MarkerState.done : MarkerState.next, size: 26),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 28),
                        // Sama dengan logo.png: "Ngikut" putih, "Aja" kuning, tanpa titik.
                        const brand.Wordmark(size: 36, mainColor: AppColors.white),
                        const SizedBox(height: 10),
                        Text('Liburan tinggal ngikut.', style: AppText.title.white),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 68,
                child: widget.waiting && _c.isCompleted
                    ? const Padding(
                        padding: EdgeInsets.only(bottom: 40),
                        child: SpinIcon(size: 28, color: AppColors.white),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter({this.trace = 0, this.traceOpacity = 1});
  final double trace;
  final double traceOpacity;

  // M14 50 C 60 50, 70 14, 120 14 S 180 50, 226 30 (sama dengan desain 1.1 dan logo.png)
  static final Path _route = Path()
    ..moveTo(14, 50)
    ..cubicTo(60, 50, 70, 14, 120, 14)
    ..cubicTo(170, 14, 180, 50, 226, 30);
  static final PathMetric _metric = _route.computeMetrics().first;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(_route, stroke..color = AppColors.teal);
    if (trace > 0 && traceOpacity > 0) {
      canvas.drawPath(_metric.extractPath(0, _metric.length * trace), stroke..color = AppColors.yellow.withValues(alpha: traceOpacity));
    }
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.trace != trace || old.traceOpacity != traceOpacity;
}
