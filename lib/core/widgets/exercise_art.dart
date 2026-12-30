import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Decorative companion to an exercise title. Match only known catalog items.
class ExerciseIllustration extends StatelessWidget {
  const ExerciseIllustration(this.name, {this.size = 60, super.key});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _ExercisePainter(name.trim().toLowerCase()),
    ),
  );
}

class _ExercisePainter extends CustomPainter {
  const _ExercisePainter(this.name);
  final String name;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 100;
    canvas.save();
    canvas.translate(
      (size.width - 100 * unit) / 2,
      (size.height - 100 * unit) / 2,
    );
    canvas.scale(unit);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 100, 100),
        const Radius.circular(23),
      ),
      Paint()..color = AppColors.paleMint,
    );
    final athlete = _Athlete(canvas);
    switch (name) {
      case 'đẩy ngực với thanh đòn':
        athlete.benchPress();
      case 'squat với thanh đòn':
        athlete.squat();
      case 'kéo tạ đơn một bên':
        athlete.row();
      case 'chống đẩy':
        athlete.pushUp();
      default:
        athlete.dumbbell(50, 50, -.65, 2.35);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ExercisePainter oldDelegate) => name != oldDelegate.name;
}

/// Side views, drawn back to front on a 100-unit square. Coordinates refer
/// to joint centres so hands can wrap the bar and feet can meet the floor.
class _Athlete {
  _Athlete(this.c);
  final Canvas c;

  static const ink = AppColors.primary;
  static const shirt = Color(0xFF138976);
  static const seam = Color(0xFF0A625C);
  static const shorts = Color(0xFF22495E);
  static const metal = Color(0xFF6B9191);
  static const skin = Color(0xFFDE8851);
  static const shade = Color(0xFFAB5839);
  static const light = Color(0xFFF2AA6C);

  void _line(
    Color color,
    double width,
    double x,
    double y,
    double endX,
    double endY,
  ) {
    c.drawLine(
      Offset(x, y),
      Offset(endX, endY),
      Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  void _block(Color color, double x, double y, double w, double h, double r) {
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      Paint()..color = color,
    );
  }

  void _floor(double y) {
    c.drawOval(
      Rect.fromCenter(center: Offset(50, y), width: 84, height: 7),
      Paint()..color = const Color(0xFFB5DCCB),
    );
  }

  void _head(double x, double y, double angle) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    // Profile with ear, fringe and a small sweep of hair above the forehead.
    _block(skin, -6, -6, 12, 14, 4);
    _line(skin, 2, 5, 0, 6.6, 2);
    c.drawPath(
      Path()
        ..moveTo(-6, 5)
        ..quadraticBezierTo(-12, -6, -3, -8)
        ..quadraticBezierTo(1, -10, 7, -8)
        ..quadraticBezierTo(8, -3, 1, -3)
        ..lineTo(-2, 1)
        ..lineTo(-3, 4)
        ..close(),
      Paint()..color = ink,
    );
    _line(shorts, 1.6, -5, -5, -1, -6.5);
    c.drawCircle(const Offset(-2, 2), 1.8, Paint()..color = light);
    c.drawCircle(const Offset(3.6, -.1), .85, Paint()..color = ink);
    c.restore();
  }

  void _torso(double hx, double hy, double sx, double sy) {
    final axis = Offset(sx - hx, sy - hy);
    final length = axis.distance;
    c.save();
    c.translate(hx, hy);
    c.rotate(axis.direction);
    _line(shirt, 15, 1, 0, length, 0);
    _line(shirt, 17, length - 7, 0, length, 0);
    _line(seam, 3, 3, 6, length - 5, 6);
    _line(AppColors.lime, 1.6, 5, -5, length - 3, -6);
    _line(shorts, 3, 0, -6, 0, 6);
    c.restore();
  }

  void _arm(
    double sx,
    double sy,
    double ex,
    double ey,
    double wx,
    double wy, {
    bool far = false,
  }) {
    final tone = far ? shade : skin;
    _line(tone, 6.3, ex, ey, wx, wy);
    _line(tone, 7.1, sx, sy, ex, ey);
    _line(
      far ? seam : shirt,
      10,
      sx,
      sy,
      sx + (ex - sx) * .39,
      sy + (ey - sy) * .39,
    );
    if (!far) {
      _line(light, 1.5, ex, ey, ex + (wx - ex) * .72, ey + (wy - ey) * .72);
    }
    c.drawCircle(Offset(wx, wy), 3.5, Paint()..color = tone);
  }

  void _leg(
    double hx,
    double hy,
    double kx,
    double ky,
    double ax,
    double ay, {
    bool far = false,
    double angle = 0,
  }) {
    final tone = far ? shade : skin;
    _line(tone, 7, kx, ky, ax, ay);
    _line(tone, 9, kx, ky, kx + (ax - kx) * .5, ky + (ay - ky) * .5);
    _line(tone, 10, hx, hy, kx, ky);
    _line(
      far ? ink : shorts,
      15,
      hx,
      hy,
      hx + (kx - hx) * .55,
      hy + (ky - hy) * .55,
    );
    if (!far) {
      _line(
        metal,
        1.7,
        hx,
        hy - 4,
        hx + (kx - hx) * .58,
        hy - 4 + (ky - hy) * .58,
      );
    }
    c.save();
    c.translate(ax, ay);
    c.rotate(angle);
    _line(Colors.white, 7, -.2, -2, 0, 1);
    _block(ink, -4.5, .2, 10, 6.7, 2.4);
    _line(ink, 5.3, 0, 4, 9, 5);
    _line(far ? metal : AppColors.lime, 2, -4, 7, 11, 7);
    _line(Colors.white, 1.5, 1, 4, 4, 2);
    c.restore();
  }

  void _bench(double x, double width, double top) {
    for (final leg in [x + 9, x + width - 9]) {
      _line(metal, 5, leg, top + 5, leg, 82);
      _line(ink, 4, leg - 6, 82, leg + 6, 82);
    }
    _block(ink, x, top, width, 7, 3);
    _block(shorts, x, top, width, 3, 1.5);
  }

  void _bar(double x, double y, double angle, double halfLength) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    _line(metal, 4, -halfLength - 6, 0, halfLength + 6, 0);
    _line(Colors.white, 1.2, -halfLength, -1, halfLength, -1);
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.scale(side, 1);
      _block(ink, halfLength - 6, -12, 9, 24, 3);
      _block(shorts, halfLength - 6, -12, 5, 24, 2.5);
      _block(AppColors.lime, halfLength - 5, -7, 1.6, 14, .8);
      _block(ink, halfLength - 9, -5, 3, 10, 1);
      c.restore();
    }
    c.restore();
  }

  void dumbbell(double x, double y, double angle, double scale) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    c.scale(scale);
    _line(metal, 3.5, -12, 0, 12, 0);
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.scale(side, 1);
      _block(ink, 6, -7, 6.5, 14, 2);
      _block(shorts, 6, -7, 3, 14, 1.5);
      _block(AppColors.lime, 7, -4, 1.4, 8, .7);
      c.restore();
    }
    c.restore();
  }

  void squat() {
    _floor(89);
    _leg(37, 53, 69, 55, 59, 78, far: true);
    _arm(50, 31, 64, 42, 66, 29, far: true);
    _line(shade, 8, 46, 32, 53, 20);
    _head(55, 17, .15);
    _torso(33, 56, 47, 31);
    _leg(33, 56, 59, 60, 43, 81);
    _arm(46, 31, 34, 44, 30, 31);
    _bar(48, 30, -.06, 35);
    _line(light, 5, 28, 31, 32, 31);
    _line(skin, 5, 64, 29, 68, 29);
  }

  void benchPress() {
    _floor(84);
    _bench(7, 58, 61);
    _leg(55, 54, 69, 44, 70, 73, far: true);
    _arm(37, 48, 52, 35, 54, 19, far: true);
    _line(shade, 8, 21, 54, 35, 53);
    _head(18, 53, -1.55);
    _torso(56, 54, 32, 51);
    _leg(56, 54, 78, 49, 82, 77);
    _arm(31, 51, 26, 36, 28, 21);
    _bar(42, 20, -.07, 30);
    _line(light, 5, 26, 21, 30, 21);
    _line(skin, 5, 52, 19, 56, 19);
  }

  void pushUp() {
    _floor(79);
    _leg(43, 49, 29, 56, 12, 63, far: true, angle: .9);
    _arm(71, 38, 66, 55, 76, 71, far: true);
    _line(shade, 5, 75, 72, 83, 72);
    _line(shade, 7, 67, 38, 81, 37);
    _head(83, 39, 1.1);
    _torso(41, 50, 68, 37);
    _leg(41, 50, 26, 58, 9, 66, angle: 1);
    _arm(67, 39, 56, 58, 62, 75);
    _line(skin, 5, 61, 76, 71, 76);
  }

  void row() {
    _floor(89);
    _bench(15, 75, 60);
    _leg(37, 33, 40, 55, 17, 54, far: true, angle: 1.36);
    _arm(68, 35, 77, 46, 80, 57, far: true);
    _line(shade, 5, 79, 57, 86, 57);
    _line(shade, 8, 67, 34, 79, 37);
    _head(82, 38, .92);
    _torso(36, 32, 66, 34);
    _leg(36, 32, 40, 56, 32, 81);
    _arm(65, 34, 49, 19, 54, 42);
    dumbbell(54, 43, -.15, 1.05);
    _line(light, 5, 52, 43, 56, 43);
  }
}
