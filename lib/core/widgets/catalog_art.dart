import 'package:flutter/material.dart';
export 'exercise_art.dart';

enum _Dish { rice, egg, banana, oil, raw, grilled, other }

_Dish _dish(String name) {
  final n = name.trim().toLowerCase();
  if (n.startsWith('cơm') && !n.contains('chiên')) return _Dish.rice;
  if (n.startsWith('trứng') && n.contains('luộc')) return _Dish.egg;
  if (n.startsWith('chuối')) return _Dish.banana;
  if (n.startsWith('dầu') &&
      (n.contains('ô liu') || n.contains('ôliu') || n.contains('olive'))) {
    return _Dish.oil;
  }
  if (n.startsWith('ức gà')) {
    if (n.contains('sống')) return _Dish.raw;
    if (n.contains('nướng')) return _Dish.grilled;
  }
  return _Dish.other;
}

/// Illustrations identify catalog items only. No scale or portion inference.
class FoodIllustration extends StatelessWidget {
  const FoodIllustration(this.name, {super.key, this.size = 60});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final dish = _dish(name);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: dish == _Dish.other
            ? const DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xffe9f2e7),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.restaurant_rounded, color: Color(0xff316458)),
              )
            : CustomPaint(painter: _FoodArt(dish)),
      ),
    );
  }
}

class _FoodArt extends CustomPainter {
  const _FoodArt(this.dish);
  final _Dish dish;
  @override
  bool shouldRepaint(_FoodArt old) => old.dish != dish;
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 100);
    Paint p(int v) => Paint()
      ..color = Color(0xff000000 | v)
      ..isAntiAlias = true;
    void oval(
      double x,
      double y,
      double w,
      double h,
      int color, [
      double a = 0,
    ]) {
      c.save();
      c.translate(x, y);
      c.rotate(a);
      c.drawOval(
        Rect.fromCenter(center: Offset.zero, width: w, height: h),
        p(color),
      );
      c.restore();
    }

    void line(double x, double y, double u, double v, double w, int color) =>
        c.drawLine(
          Offset(x, y),
          Offset(u, v),
          p(color)
            ..strokeWidth = w
            ..strokeCap = StrokeCap.round,
        );
    void fill(Path path, int color) => c.drawPath(path, p(color));
    void leaf(double x, double y, double a) {
      oval(x, y, 22, 10, 0x31865c, a);
      line(x - 3, y + 2, x + 3, y - 2, 1.6, 0x96cd72);
    }

    oval(50, 50, 100, 100, 0xe9f2e7);
    oval(50, 79, 55, 9, 0xcadfcd);
    switch (dish) {
      case _Dish.rice:
        oval(50, 44, 76, 30, 0x153e44);
        oval(50, 41, 69, 25, 0xfff4d5);
        oval(48, 35, 60, 31, 0xfffdfa);
        for (final (x, y) in [
          (24, 34),
          (31, 27),
          (41, 23),
          (51, 22),
          (62, 25),
          (70, 30),
          (76, 35),
        ]) {
          oval(x.toDouble(), y.toDouble(), 13, 10, 0xfffdfa);
        }
        for (final (x, y) in [
          (28, 38),
          (40, 30),
          (50, 40),
          (58, 29),
          (65, 38),
          (39, 44),
          (45, 25),
          (56, 46),
        ]) {
          oval(
            x.toDouble(),
            y.toDouble(),
            7,
            3,
            0xe8d6ac,
            x.isEven ? -.45 : .35,
          );
        }
        line(39, 77, 61, 77, 6, 0x143e44);
        fill(
          Path()
            ..moveTo(12, 44)
            ..quadraticBezierTo(50, 64, 88, 44)
            ..cubicTo(79, 90, 22, 90, 12, 44),
          0x166957,
        );
        fill(
          Path()
            ..moveTo(13, 45)
            ..quadraticBezierTo(30, 54, 48, 54)
            ..quadraticBezierTo(50, 67, 62, 74)
            ..quadraticBezierTo(28, 83, 13, 45),
          0x35967d,
        );
        c.drawPath(
          Path()
            ..moveTo(18, 54)
            ..quadraticBezierTo(50, 70, 82, 54),
          p(0xd4ee93)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      case _Dish.egg:
        oval(50, 62, 85, 41, 0x93c2b4);
        oval(50, 59, 85, 41, 0xd7ede6);
        oval(38, 48, 42, 59, 0xce8650, .32);
        oval(34, 45, 36, 52, 0xf1b779, .32);
        oval(30, 34, 9, 18, 0xfbd399, .48);
        oval(62, 54, 47, 59, 0xd3c6a2, .57);
        oval(62, 50, 46, 57, 0xfffef8, .57);
        oval(60, 54, 33, 34, 0xf99921);
        oval(59, 51, 31, 29, 0xffc338);
        oval(55, 46, 14, 6, 0xffdd65, -.6);
        leaf(33, 69, .4);
        leaf(38, 76, -.4);
      case _Dish.banana:
        for (var i = 0; i < 2; i++) {
          c.save();
          c.translate(i * 2.0, i * 12.0);
          fill(
            Path()
              ..moveTo(21, 23)
              ..cubicTo(45, 68, 76, 46, 85, 36)
              ..cubicTo(93, 66, 29, 101, 14, 27)
              ..close(),
            0xe59722,
          );
          fill(
            Path()
              ..moveTo(22, 23)
              ..cubicTo(43, 57, 71, 47, 85, 36)
              ..cubicTo(76, 74, 30, 77, 14, 27)
              ..close(),
            i == 0 ? 0xffcb39 : 0xffdd52,
          );
          c.drawPath(
            Path()
              ..moveTo(24, 36)
              ..quadraticBezierTo(43, 68, 74, 49),
            p(0xffef96)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3,
          );
          line(15, 17, 19, 27, 7, 0x95a544);
          line(14, 16, 17, 15, 4, 0x72532b);
          line(85, 37, 86, 39, 4, 0x78502c);
          c.restore();
        }
      case _Dish.oil:
        line(48, 22, 48, 42, 20, 0x306755);
        line(42, 16, 54, 16, 11, 0xca8c40);
        final bottle = Path()
          ..moveTo(38, 31)
          ..quadraticBezierTo(24, 35, 24, 48)
          ..lineTo(24, 73)
          ..quadraticBezierTo(24, 84, 48, 83)
          ..quadraticBezierTo(72, 84, 72, 73)
          ..lineTo(72, 48)
          ..quadraticBezierTo(72, 35, 58, 31)
          ..close();
        fill(bottle, 0x1d5648);
        oval(48, 48, 43, 20, 0x9ca525);
        line(36, 59, 60, 59, 19, 0xf5edb8);
        line(31, 42, 31, 68, 4, 0xd4d763);
        leaf(49, 57, -.6);
        leaf(78, 65, -1);
        oval(70, 76, 20, 14, 0x789530, -.6);
        oval(79, 78, 15, 11, 0x354833);
      case _Dish.raw || _Dish.grilled:
        final raw = dish == _Dish.raw;
        oval(50, 55, 90, 58, 0x99bbae);
        oval(50, 52, 90, 58, 0xfffdf6);
        leaf(31, 33, -.7);
        leaf(22, 41, .3);
        leaf(69, 66, -.5);
        final meat = Path()
          ..moveTo(22, 53)
          ..cubicTo(32, 35, 62, 21, 76, 36)
          ..cubicTo(95, 57, 59, 71, 30, 68)
          ..quadraticBezierTo(11, 66, 22, 53);
        c.save();
        c.translate(0, 4);
        fill(meat, raw ? 0xd67973 : 0xa4552b);
        c.restore();
        fill(meat, raw ? 0xf2a79a : 0xf3a344);
        if (raw) {
          c.drawPath(
            Path()
              ..moveTo(27, 60)
              ..quadraticBezierTo(58, 31, 71, 39),
            p(0xffcabe)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5,
          );
        } else {
          for (var i = 0; i < 4; i++) {
            line(
              30 + i * 11.0,
              49 - i * 4.0,
              42 + i * 11.0,
              62 - i * 4.0,
              4,
              0xa55328,
            );
          }
        }
        leaf(65, 28, -.35);
      case _Dish.other:
        break;
    }
  }
}
