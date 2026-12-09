import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'motion.dart';

/// Ekspresi maskot Tunas.
enum MascotMood {
  /// Diam: bernapas, tunas bergoyang, berkedip dan melirik sendiri.
  idle,

  /// Senang: senyum lebar, melompat kecil.
  happy,

  /// Bicara: mulut membuka-menutup, tangan ikut bergerak (chatbot menjawab).
  talking,

  /// Berpikir: mata ke atas, mulut kecil, tunas berputar seperti baling-baling.
  thinking,

  /// Melambai dengan tangan kanan.
  wave,

  /// Mengedip berulang sambil tersenyum.
  wink,

  /// Kaget: mata membesar, mulut bulat, melompat.
  surprised,

  /// Sedih: alis turun, mulut cemberut, tunas layu.
  sad,

  /// Jatuh cinta: mata hati berdenyut.
  love,

  /// Sorak: kedua tangan terangkat, melompat-lompat.
  cheer,
}

/// Maskot NgikutAja: tunas teal berdaun kuning. Digambar langsung (bukan gambar diam) supaya bisa
/// bergerak: bernapas, berkedip, melirik, tunasnya bergoyang, dan bereaksi saat diketuk. Gerak
/// berjalan 5 detik setiap maskot muncul, diketuk, atau berganti ekspresi, lalu diam.
/// Dengan "kurangi gerakan", maskot diam pada pose ekspresinya.
class Mascot extends StatefulWidget {
  const Mascot({super.key, this.mood = MascotMood.idle, this.size = 160, this.onTap, this.semanticLabel = 'Maskot Tunas'});

  final MascotMood mood;

  /// Lebar maskot; tingginya 1,3 kali lebar.
  final double size;

  /// Dipanggil setelah maskot bereaksi pada ketukan.
  final VoidCallback? onTap;
  final String semanticLabel;

  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _rand = math.Random();
  double _t = 0;

  // Kedip dan lirik acak.
  double _nextBlink = 1.6;
  double _blinkAt = -1;
  double _nextGlance = 1.2;
  Offset _look = Offset.zero;
  Offset _lookFrom = Offset.zero;
  Offset _lookTo = Offset.zero;
  double _glanceAt = -10;

  // Reaksi saat diketuk.
  double _tapAt = -10;

  /// Gerak otomatis berhenti setelah 5 detik (WCAG 2.2.2, dan supaya beranda tidak menggambar ulang
  /// terus-menerus). Maskot bangun lagi saat diketuk atau saat ekspresinya berganti.
  static const _awakeFor = 5.0;
  double _awakeUntil = _awakeFor;

  /// Waktu yang sudah berjalan sebelum ticker terakhir dimulai (ticker mulai dari nol setiap start).
  double _base = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = reduceMotion(context);
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive && _t < _awakeUntil) _ticker.start();
  }

  @override
  void didUpdateWidget(Mascot old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood) _wake();
  }

  void _wake() {
    _awakeUntil = _t + _awakeFor;
    if (!_ticker.isActive && !reduceMotion(context)) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final t = _base + elapsed.inMicroseconds / 1e6;
    if (t >= _nextBlink) {
      _blinkAt = t;
      // Kadang kedip dua kali.
      _nextBlink = t + (_rand.nextDouble() < .25 ? .28 : 2.2 + _rand.nextDouble() * 2.8);
    }
    if (t >= _nextGlance) {
      _lookFrom = _look;
      _lookTo = _rand.nextDouble() < .35 ? Offset.zero : Offset(_rand.nextDouble() * 2 - 1, (_rand.nextDouble() * 2 - 1) * .6);
      _glanceAt = t;
      _nextGlance = t + 1.6 + _rand.nextDouble() * 2.6;
    }
    final g = ((t - _glanceAt) / .22).clamp(0.0, 1.0);
    _look = Offset.lerp(_lookFrom, _lookTo, Curves.easeOut.transform(g))!;
    setState(() => _t = t);
    // Berhenti di luar kedipan dan reaksi ketuk, supaya tidak membeku dengan mata setengah tertutup.
    if (t >= _awakeUntil && t - _blinkAt >= .16 && t - _tapAt >= 1.1) {
      _base = t;
      _ticker.stop();
    }
  }

  void _tap() {
    HapticFeedback.lightImpact();
    _tapAt = _t;
    _wake();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final pose = _Pose.of(widget.mood, still ? 0 : _t, still: still, blinkAt: _blinkAt, look: still ? Offset.zero : _look, tapAge: _t - _tapAt);
    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: GestureDetector(
        onTap: _tap,
        child: SizedBox(
          width: widget.size,
          height: widget.size * 1.3,
          child: CustomPaint(painter: _MascotPainter(pose)),
        ),
      ),
    );
  }
}

enum _Mouth { smile, open, o, frown }

/// Semua angka yang dibutuhkan untuk menggambar satu bingkai.
class _Pose {
  _Pose();

  double bob = 0, jump = 0, squash = 0, tilt = 0;
  double sprout = 0, spin = 0, flap = 0, droop = 0;
  double armL = .7, armR = -.7;

  /// Tangan kanan di depan wajah (tangan ke dagu saat berpikir).
  bool armRFront = false;
  double eyeL = 1, eyeR = 1, eyeScale = 1;
  Offset look = Offset.zero;
  _Mouth mouth = _Mouth.open;
  double open = .45;
  double cheeks = .55;
  bool hearts = false;
  double heartPulse = 1;
  double brows = 0; // 0 tanpa alis, >0 terangkat, <0 khawatir
  bool happyEyes = false; // mata melengkung ^ ^

  static double _s(double t, double hz, [double phase = 0]) => math.sin((t * hz + phase) * 2 * math.pi);

  /// Lompatan berirama: 0 di tanah, 1 di puncak.
  static double _hop(double t, double period) {
    final p = (t % period) / period;
    return p < .45 ? math.sin(p / .45 * math.pi) : 0;
  }

  factory _Pose.of(MascotMood mood, double t, {required bool still, required double blinkAt, required Offset look, required double tapAge}) {
    final p = _Pose();
    p.look = look;
    // Dasar untuk semua ekspresi: napas dan goyang tunas.
    p.bob = _s(t, .45) * 2.5;
    p.sprout = _s(t, .62) * .14;
    p.flap = _s(t, 1.1, .2) * .12;
    p.armL = .72 + _s(t, .45, .1) * .06;
    p.armR = -.72 - _s(t, .45, .1) * .06;

    switch (mood) {
      case MascotMood.idle:
        p.mouth = _Mouth.open;
        p.open = .4;
      case MascotMood.happy:
        p.mouth = _Mouth.open;
        p.open = .85;
        p.cheeks = .9;
        p.jump = _hop(t, 1.1) * 10;
        p.armL = .9 + _hop(t, 1.1) * .5;
        p.armR = -.9 - _hop(t, 1.1) * .5;
      case MascotMood.talking:
        p.mouth = _Mouth.open;
        // Mulut bergerak tidak beraturan seperti orang bicara.
        p.open = (.25 + .65 * ((_s(t, 3.1) * .6 + _s(t, 4.7, .3) * .4).abs())).clamp(.15, 1.0);
        p.tilt = _s(t, .7) * .05;
        p.armR = -.75 - (_s(t, .9) * .5 + .5) * .9;
        p.armL = .75 + (_s(t, .9, .5) * .5 + .5) * .3;
      case MascotMood.thinking:
        p.mouth = _Mouth.o;
        p.open = .45;
        p.look = const Offset(-.7, -.9);
        p.brows = .6;
        p.tilt = -.06;
        p.spin = t * 7; // tunas berputar seperti baling-baling
        p.armR = 2.62 + _s(t, .5) * .06; // tangan ke dagu, di depan badan
        p.armRFront = true;
      case MascotMood.wave:
        p.mouth = _Mouth.open;
        p.open = .8;
        p.cheeks = .8;
        p.armR = -2.0 + _s(t, 2.2) * .32;
        p.tilt = _s(t, 1.1) * .04;
      case MascotMood.wink:
        p.mouth = _Mouth.smile;
        final w = (t % 1.8) / 1.8;
        p.eyeR = w < .25 ? 0 : 1;
        p.cheeks = .8;
        p.tilt = .05;
        p.armR = -1.75 + _s(t, .6) * .1;
      case MascotMood.surprised:
        p.mouth = _Mouth.o;
        p.open = 1;
        p.eyeScale = 1.22;
        p.brows = 1;
        p.jump = _hop(t, 1.6) * 7;
        p.armL = 1.6;
        p.armR = -1.6;
        p.sprout = 0;
        p.flap = -.3;
      case MascotMood.sad:
        p.mouth = _Mouth.frown;
        p.brows = -1;
        p.cheeks = .2;
        p.droop = .55;
        p.bob = _s(t, .3) * 1.5;
        p.armL = .35;
        p.armR = -.35;
        p.look = const Offset(0, .6);
      case MascotMood.love:
        p.mouth = _Mouth.open;
        p.open = .7;
        p.hearts = true;
        p.heartPulse = 1 + _s(t, 1.6).abs() * .22;
        p.cheeks = 1;
        p.tilt = _s(t, .5) * .08;
      case MascotMood.cheer:
        p.mouth = _Mouth.open;
        p.open = 1;
        p.cheeks = .9;
        p.happyEyes = true;
        final h = _hop(t, .7);
        p.jump = h * 16;
        p.squash = h > 0 ? -h * .6 : _s(t, 1.4).abs() * .3;
        p.armL = 2.0 + _s(t, 1.4) * .22;
        p.armR = -2.0 - _s(t, 1.4, .5) * .22;
        p.spin = t * 9;
    }

    // Kedip (kecuali saat mata hati atau mata ^ ^).
    if (!still && !p.hearts && !p.happyEyes) {
      final b = t - blinkAt;
      if (b >= 0 && b < .16) {
        final k = 1 - math.sin(b / .16 * math.pi);
        p.eyeL = math.min(p.eyeL, k);
        p.eyeR = math.min(p.eyeR, k);
      }
    }

    // Diketuk: melompat, tertawa dengan mata ^ ^, tunas berputar.
    if (tapAge >= 0 && tapAge < 1.1) {
      final k = tapAge / 1.1;
      p.jump = math.max(p.jump, math.sin(math.min(1, tapAge / .45) * math.pi) * 18);
      p.happyEyes = tapAge < .8;
      p.mouth = _Mouth.open;
      p.open = 1;
      p.cheeks = 1;
      p.spin = tapAge * 14;
      p.armL = .72 + math.sin(k * math.pi) * 1.3;
      p.armR = -.72 - math.sin(k * math.pi) * 1.3;
      p.armRFront = false;
    }
    return p;
  }
}

class _MascotPainter extends CustomPainter {
  _MascotPainter(this.p);
  final _Pose p;

  static const _tealLight = Color(0xFF3FA7B5);
  static const _teal = Color(0xFF258C9B);
  static const _tealDark = Color(0xFF176975);
  static const _ink = Color(0xFF0C4A57);
  static const _leafLight = Color(0xFFFFE07A);
  static const _leaf = Color(0xFFFEBF12);
  static const _vein = Color(0xFFD9A000);
  static const _face = Color(0xFFFFFDF7);
  static const _faceEdge = Color(0xFFF3E8D2);
  static const _eyeColor = Color(0xFF111111);
  static const _mouth = Color(0xFF2A1A1A);
  static const _tongue = Color(0xFFF07C6E);
  static const _blush = Color(0xFFF29C93);

  Paint _radial(Rect r, List<Color> c, [List<double>? stops]) =>
      Paint()..shader = RadialGradient(center: const Alignment(-.3, -.4), radius: .9, colors: c, stops: stops).createShader(r);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200);

    // Bayangan mengecil saat melompat.
    final lift = (p.jump / 30).clamp(0.0, 1.0);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(100, 250), width: 80 * (1 - lift * .45), height: 12 * (1 - lift * .45)),
      Paint()..color = _ink.withValues(alpha: .13 * (1 - lift * .5)),
    );

    canvas.save();
    canvas.translate(0, -p.jump + p.bob);
    // Squash: membesar ke samping saat mendarat, memanjang saat melayang.
    canvas.translate(100, 246);
    canvas.scale(1 - p.squash * .08, 1 + p.squash * .08);
    canvas.translate(-100, -246);

    final bodyPaint = _radial(const Rect.fromLTWH(34, 60, 132, 190), const [_tealLight, _teal, _tealDark], const [0, .6, 1]);

    // Kaki.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(86, 222, 11, 24), const Radius.circular(5.5)), bodyPaint);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(103, 222, 11, 24), const Radius.circular(5.5)), bodyPaint);

    // Tangan (kapsul yang berputar di bahu).
    _arm(canvas, const Offset(80, 186), p.armL, bodyPaint);
    if (!p.armRFront) _arm(canvas, const Offset(120, 186), p.armR, bodyPaint);

    // Badan.
    final body = Path()
      ..moveTo(76, 176)
      ..cubicTo(76, 168, 124, 168, 124, 176)
      ..lineTo(126, 214)
      ..cubicTo(126, 230, 74, 230, 74, 214)
      ..close();
    canvas.drawPath(body, bodyPaint);

    // Kepala, wajah, dan tunas, sedikit miring di leher.
    canvas.save();
    canvas.translate(100, 172);
    canvas.rotate(p.tilt);
    canvas.translate(-100, -172);
    _sprout(canvas);
    canvas.drawOval(Rect.fromCenter(center: const Offset(100, 122), width: 132, height: 120), _radial(const Rect.fromLTWH(34, 62, 132, 120), const [_tealLight, _teal, _tealDark], const [0, .6, 1]));
    final face = Path()
      ..moveTo(44, 126)
      ..cubicTo(44, 98, 62, 84, 80, 84)
      ..cubicTo(88, 84, 94, 90, 100, 100)
      ..cubicTo(106, 90, 112, 84, 120, 84)
      ..cubicTo(138, 84, 156, 98, 156, 126)
      ..cubicTo(156, 154, 132, 168, 100, 168)
      ..cubicTo(68, 168, 44, 154, 44, 126)
      ..close();
    canvas.drawPath(face, _radial(const Rect.fromLTWH(44, 84, 112, 84), const [_face, _faceEdge]));

    _brows(canvas);
    _eye(canvas, const Offset(79, 126), p.eyeL, left: true);
    _eye(canvas, const Offset(121, 126), p.eyeR, left: false);
    if (p.cheeks > 0) {
      final blush = Paint()..color = _blush.withValues(alpha: .55 * p.cheeks.clamp(0.0, 1.0));
      canvas.drawOval(Rect.fromCenter(center: const Offset(66, 146), width: 14, height: 8), blush);
      canvas.drawOval(Rect.fromCenter(center: const Offset(134, 146), width: 14, height: 8), blush);
    }
    _mouthShape(canvas);
    canvas.restore();
    if (p.armRFront) _arm(canvas, const Offset(120, 190), p.armR, bodyPaint, length: 30);

    canvas.restore();
    canvas.restore();
  }

  /// Tangan memanjang saat diangkat, supaya ujungnya tetap terlihat di samping kepala.
  void _arm(Canvas canvas, Offset shoulder, double angle, Paint paint, {double? length}) {
    final raised = ((angle.abs() - 1.2) / .8).clamp(0.0, 1.0);
    final len = length ?? 34 + raised * 8;
    canvas.save();
    canvas.translate(shoulder.dx, shoulder.dy);
    canvas.rotate(angle);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-5.5, -4, 11, len), const Radius.circular(5.5)), paint);
    canvas.restore();
  }

  void _sprout(Canvas canvas) {
    canvas.save();
    // Tunas berayun di pangkalnya, layu kalau sedih, dan bisa berputar (dilihat dari depan: menyempit lalu melebar).
    canvas.translate(100, 66);
    canvas.rotate(p.sprout + p.droop * .5);
    canvas.scale(math.cos(p.spin).abs() * .85 + .15, 1);
    canvas.translate(-100, -66);

    final leafPaint = Paint()
      ..shader = const LinearGradient(colors: [_leafLight, _leaf], begin: Alignment.topLeft, end: Alignment.bottomRight).createShader(const Rect.fromLTWH(50, 20, 104, 40));
    final vein = Paint()
      ..color = _vein.withValues(alpha: .75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(
      Path()
        ..moveTo(100, 66)
        ..cubicTo(100, 58, 101, 52, 103, 46),
      Paint()
        ..color = _vein
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );

    // Daun kiri.
    canvas.save();
    canvas.translate(102, 50);
    canvas.rotate(-p.flap - p.droop * .9);
    canvas.translate(-102, -50);
    canvas.drawPath(
      Path()
        ..moveTo(102, 50)
        ..cubicTo(88, 34, 64, 34, 52, 40)
        ..cubicTo(64, 54, 86, 58, 102, 50)
        ..close(),
      leafPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(102, 50)
        ..cubicTo(88, 44, 72, 42, 58, 41),
      vein,
    );
    canvas.restore();

    // Daun kanan.
    canvas.save();
    canvas.translate(103, 48);
    canvas.rotate(p.flap + p.droop * 1.1);
    canvas.translate(-103, -48);
    canvas.drawPath(
      Path()
        ..moveTo(103, 48)
        ..cubicTo(112, 28, 136, 20, 152, 26)
        ..cubicTo(144, 44, 122, 54, 103, 48)
        ..close(),
      leafPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(103, 48)
        ..cubicTo(116, 38, 132, 32, 148, 28),
      vein,
    );
    canvas.restore();
    canvas.restore();
  }

  void _brows(Canvas canvas) {
    if (p.brows == 0) return;
    final paint = Paint()
      ..color = _tealDark
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    if (p.brows > 0) {
      final y = 108 - p.brows * 3;
      canvas.drawPath(Path()..moveTo(71, y + 2)..quadraticBezierTo(79, y - 4, 87, y + 1), paint);
      canvas.drawPath(Path()..moveTo(113, y + 1)..quadraticBezierTo(121, y - 4, 129, y + 2), paint);
    } else {
      // Khawatir: ujung dalam alis naik.
      canvas.drawPath(Path()..moveTo(71, 110)..quadraticBezierTo(80, 109, 87, 104), paint);
      canvas.drawPath(Path()..moveTo(113, 104)..quadraticBezierTo(120, 109, 129, 110), paint);
    }
  }

  void _eye(Canvas canvas, Offset c, double open, {required bool left}) {
    final at = c + Offset(p.look.dx * 3.2, p.look.dy * 3);
    if (p.hearts) {
      final s = 13 * p.heartPulse;
      final heart = Path()
        ..moveTo(at.dx, at.dy + s * .55)
        ..cubicTo(at.dx - s * 1.1, at.dy - s * .05, at.dx - s * .55, at.dy - s * .95, at.dx, at.dy - s * .35)
        ..cubicTo(at.dx + s * .55, at.dy - s * .95, at.dx + s * 1.1, at.dy - s * .05, at.dx, at.dy + s * .55)
        ..close();
      canvas.drawPath(heart, Paint()..color = const Color(0xFFE8505B));
      canvas.drawCircle(at + Offset(-s * .32, -s * .38), s * .13, Paint()..color = Colors.white.withValues(alpha: .85));
      return;
    }
    final line = Paint()
      ..color = _eyeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round;
    if (p.happyEyes) {
      // Mata ^ ^ saat tertawa.
      canvas.drawPath(Path()..moveTo(at.dx - 9, at.dy + 3)..quadraticBezierTo(at.dx, at.dy - 9, at.dx + 9, at.dy + 3), line);
      return;
    }
    if (open < .15) {
      canvas.drawPath(Path()..moveTo(at.dx - 9, at.dy)..quadraticBezierTo(at.dx, at.dy + 5, at.dx + 9, at.dy), line);
      return;
    }
    final rx = 10 * p.eyeScale, ry = 12.5 * p.eyeScale * open;
    final rect = Rect.fromCenter(center: at, width: rx * 2, height: ry * 2);
    canvas.drawOval(rect, _radial(rect, const [Color(0xFF3A3A3A), _eyeColor]));
    final shine = Paint()..color = Colors.white.withValues(alpha: .9);
    canvas.drawOval(Rect.fromCenter(center: at + Offset(-3 * p.eyeScale, -5 * open * p.eyeScale), width: 6.8 * p.eyeScale, height: 8 * open * p.eyeScale), shine);
    canvas.drawCircle(at + Offset(3 * p.eyeScale, 6 * open * p.eyeScale), 1.6 * p.eyeScale, Paint()..color = Colors.white.withValues(alpha: .7));
  }

  void _mouthShape(Canvas canvas) {
    final fill = Paint()..color = _mouth;
    final stroke = Paint()
      ..color = _mouth
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    switch (p.mouth) {
      case _Mouth.smile:
        canvas.drawPath(Path()..moveTo(91, 147)..quadraticBezierTo(100, 156, 109, 147), stroke);
      case _Mouth.frown:
        canvas.drawPath(Path()..moveTo(92, 155)..quadraticBezierTo(100, 147, 108, 155), stroke);
      case _Mouth.o:
        canvas.drawOval(Rect.fromCenter(center: const Offset(100, 152), width: 9 + p.open * 3, height: 6 + p.open * 8), fill);
      case _Mouth.open:
        // Mulut terbuka berbentuk D; makin terbuka makin lebar dan dalam.
        final w = 8 + p.open * 4;
        final depth = 6 + p.open * 14;
        final mouth = Path()
          ..moveTo(100 - w, 146)
          ..quadraticBezierTo(100, 146 + depth, 100 + w, 146)
          ..quadraticBezierTo(100, 150, 100 - w, 146)
          ..close();
        canvas.drawPath(mouth, fill);
        if (p.open > .3) {
          canvas.save();
          canvas.clipPath(mouth);
          canvas.drawOval(Rect.fromCenter(center: Offset(100, 146 + depth * .78), width: w * 1.2, height: depth * .55), Paint()..color = _tongue);
          canvas.restore();
        }
    }
  }

  @override
  bool shouldRepaint(_MascotPainter old) => true;
}
