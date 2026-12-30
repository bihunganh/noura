import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

/// The waterline follows the consumed fraction. A full vessel stays full
/// even when the independent numeric readout shows an overage.
class LiquidEnergyGauge extends StatelessWidget {
  const LiquidEnergyGauge({
    super.key,
    required this.ratio,
    required this.child,
    required this.size,
  });
  final double? ratio;
  final Widget child;
  final double size;

  EnergyLevel get level => (ratio ?? 0) > 1
      ? EnergyLevel.over
      : ratio == 1
      ? EnergyLevel.met
      : EnergyLevel.filling;
  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final end = (ratio ?? 0).clamp(0.0, 1.0);
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: end),
          duration: reduced ? Duration.zero : const Duration(milliseconds: 650),
          curve: const Cubic(.22, .05, .18, 1),
          builder: (context, t, child) => CustomPaint(
            painter: _LiquidPaint(palette, t, level, end),
            child: child,
          ),
          child: Padding(
            padding: EdgeInsets.all(size * .115),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

enum EnergyLevel { filling, met, over }

class _LiquidPaint extends CustomPainter {
  const _LiquidPaint(this.palette, this.progress, this.level, this.end);
  final NouraPalette palette;
  final double progress, end;
  final EnergyLevel level;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 160, size.height / 160);
    const center = Offset(80, 80);
    const r = 73.0;
    final dark = palette.isDark;
    final (rim, top, bottom, base) = switch (level) {
      EnergyLevel.filling =>
        dark
            ? (
                const Color(0xff4bbdff),
                const Color(0xff006ca9),
                const Color(0xff1245cc),
                const Color(0xff112d54),
              )
            : (
                const Color(0xff0969dc),
                const Color(0xff42dcff),
                const Color(0xff2689fa),
                const Color(0xffdeefff),
              ),
      EnergyLevel.met => (
        dark ? const Color(0xff62efab) : const Color(0xff22ba7d),
        const Color(0xffa5f6c8),
        const Color(0xff02aa71),
        const Color(0xffbef9de),
      ),
      EnergyLevel.over => (
        dark ? const Color(0xffff7b82) : const Color(0xfffa616b),
        const Color(0xffffc6ac),
        const Color(0xfff34568),
        const Color(0xffffcfca),
      ),
    };
    if (level == EnergyLevel.over) {
      // Approximate the outer glow with the falloff of a 5-unit Gaussian
      // sampled every half sigma. The rim covers the inner edge.
      const extent = 94.0;
      final opacity = dark ? .4 : .26;
      canvas.drawCircle(
        center,
        extent,
        Paint()
          ..shader = RadialGradient(
            stops: const [
              78 / extent,
              79 / extent,
              81.5 / extent,
              84 / extent,
              86.5 / extent,
              89 / extent,
              91.5 / extent,
              1,
            ],
            colors: [
              for (final factor in const [
                0.0,
                .49,
                .30,
                .15,
                .064,
                .022,
                .006,
                0.0,
              ])
                rim.withValues(alpha: opacity * factor),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: extent)),
      );
    }
    canvas.drawCircle(
      center,
      77.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..color = rim,
    );
    if (progress < 1) canvas.drawCircle(center, r, Paint()..color = base);
    if (progress > 0) {
      final waterline = 80 + r - 2 * r * progress;
      final water = Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-.45, -1),
          end: const Alignment(.45, 1),
          stops: const [0, .56, 1],
          colors: [
            top,
            switch (level) {
              EnergyLevel.met => const Color(0xff50dc9c),
              EnergyLevel.over => const Color(0xffff8582),
              EnergyLevel.filling =>
                dark ? const Color(0xff0a5bb6) : const Color(0xff45bbff),
            },
            bottom,
          ],
        ).createShader(Rect.fromLTRB(0, waterline, 160, 160));
      if (progress == 1) {
        // The water is opaque and fills the entire disk. No wave or clip.
        canvas.drawCircle(center, r, water);
      } else {
        // One damped wave during the fill. No idle ticker or continuous repaint.
        final remaining = (end - progress).abs();
        final travel = (remaining / math.max(end, .1)).clamp(0.0, 1.0);
        final sway =
            math.sin(2.25 * math.pi * math.sqrt(travel)) *
            math.min(1.0, remaining * 8);
        final amplitude =
            math.min(5.5, math.min(progress, 1 - progress) * r) *
            (1 + 1.5 * sway);
        Path wave(double h) => Path()
          ..moveTo(0, waterline)
          ..cubicTo(
            44,
            waterline - h * 3,
            107,
            waterline + h * 3,
            160,
            waterline,
          )
          ..lineTo(160, 160)
          ..lineTo(0, 160)
          ..close();
        canvas.clipPath(
          Path()..addOval(Rect.fromCircle(center: center, radius: r)),
        );
        canvas.drawPath(
          wave(-amplitude),
          Paint()..color = top.withValues(alpha: dark ? .6 : .5),
        );
        canvas.drawPath(wave(amplitude), water);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LiquidPaint old) =>
      old.palette != palette ||
      old.progress != progress ||
      old.level != level ||
      old.end != end;
}
