import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

enum NouraSceneVariant { welcome, onboarding, auth, completion, application }

abstract final class NouraBackgroundAssets {
  static const splash = 'assets/backgrounds/00_splash_background.png';
  static const introWelcome =
      'assets/backgrounds/01_intro_welcome_background.png';
  static const introNutrition =
      'assets/backgrounds/02_intro_nutrition_background.png';
  static const introProgress =
      'assets/backgrounds/03_intro_progress_background.png';
  static const getStarted = 'assets/backgrounds/04_get_started_background.png';
  static const goal = 'assets/backgrounds/05_goal_background.png';
  static const bodyDetails =
      'assets/backgrounds/06_body_details_background.png';
  static const activity = 'assets/backgrounds/07_activity_background.png';
  static const dailyPlan = 'assets/backgrounds/08_daily_plan_background.png';
  static const signUp = 'assets/backgrounds/09_sign_up_background.png';
  static const signIn = 'assets/backgrounds/10_sign_in_background.png';
  static const otp = 'assets/backgrounds/11_otp_background.png';
}

/// Lightweight, semantic-free art direction shared by branded screens.
class NouraSceneBackground extends StatelessWidget {
  const NouraSceneBackground({
    this.variant = NouraSceneVariant.onboarding,
    this.asset,
    this.alignment = Alignment.topCenter,
    super.key,
  });

  final NouraSceneVariant variant;
  final String? asset;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: asset == null
            ? CustomPaint(
                key: ValueKey('noura-scene-${variant.name}'),
                painter: _NouraScenePainter(variant),
                child: const SizedBox.expand(),
              )
            : Image.asset(
                asset!,
                key: ValueKey('noura-scene-$asset'),
                fit: BoxFit.cover,
                alignment: alignment,
              ),
      ),
    );
  }
}

class _NouraScenePainter extends CustomPainter {
  const _NouraScenePainter(this.variant);

  final NouraSceneVariant variant;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()..color = AppColors.background;
    canvas.drawRect(Offset.zero & size, background);

    final blue = Paint()
      ..color = AppColors.secondaryContainer.withValues(alpha: 0.72);
    final mint = Paint()..color = AppColors.paleMint.withValues(alpha: 0.72);
    final navy = Paint()..color = AppColors.primary.withValues(alpha: 0.055);
    final accent = Paint()
      ..color = AppColors.energeticYellow.withValues(alpha: 0.72)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final isWide = size.width > 700;
    final scale = isWide ? 1.3 : 1.0;
    switch (variant) {
      case NouraSceneVariant.welcome:
        canvas.drawCircle(
          Offset(size.width * 0.88, size.height * 0.08),
          150 * scale,
          blue,
        );
        canvas.drawCircle(Offset(-20, size.height * 0.44), 112 * scale, mint);
        _drawWave(canvas, size, size.height * 0.67, navy, 64);
        _drawEnergyMarks(canvas, Offset(size.width * 0.76, 154), accent);
        break;
      case NouraSceneVariant.onboarding:
        canvas.drawCircle(
          Offset(size.width * 0.92, size.height * 0.02),
          128 * scale,
          blue,
        );
        _drawWave(canvas, size, size.height * 0.30, mint, 54);
        canvas.drawCircle(
          Offset(size.width * 0.08, size.height * 0.58),
          86 * scale,
          navy,
        );
        _drawLeaf(canvas, Offset(size.width * 0.88, size.height * 0.42));
        break;
      case NouraSceneVariant.auth:
        canvas.drawCircle(
          Offset(size.width * 0.90, size.height * 0.02),
          142 * scale,
          blue,
        );
        _drawWave(canvas, size, size.height * 0.37, mint, 70);
        canvas.drawCircle(Offset(-20, size.height * 0.69), 96 * scale, navy);
        _drawEnergyMarks(canvas, Offset(size.width * 0.75, 164), accent);
        break;
      case NouraSceneVariant.completion:
        canvas.drawCircle(
          Offset(size.width * 0.16, size.height * 0.20),
          100 * scale,
          mint,
        );
        canvas.drawCircle(
          Offset(size.width * 0.91, size.height * 0.10),
          138 * scale,
          blue,
        );
        _drawWave(canvas, size, size.height * 0.54, navy, 78);
        _drawEnergyMarks(canvas, Offset(size.width * 0.76, 150), accent);
        break;
      case NouraSceneVariant.application:
        _drawWave(canvas, size, size.height * 0.18, blue, 48);
        canvas.drawCircle(
          Offset(size.width * 0.92, size.height * 0.46),
          110 * scale,
          mint,
        );
        break;
    }
  }

  void _drawWave(
    Canvas canvas,
    Size size,
    double top,
    Paint paint,
    double depth,
  ) {
    final path = Path()
      ..moveTo(0, top)
      ..cubicTo(
        size.width * 0.24,
        top - depth,
        size.width * 0.68,
        top + depth,
        size.width,
        top - depth * 0.15,
      )
      ..lineTo(size.width, top + depth * 1.7)
      ..cubicTo(
        size.width * 0.72,
        top + depth * 2.0,
        size.width * 0.24,
        top + depth * 1.35,
        0,
        top + depth * 1.75,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  void _drawEnergyMarks(Canvas canvas, Offset anchor, Paint paint) {
    canvas.drawLine(anchor, anchor.translate(10, -18), paint);
    canvas.drawLine(anchor.translate(16, 7), anchor.translate(34, -3), paint);
    canvas.drawLine(
      anchor.translate(-10, -2),
      anchor.translate(-24, -14),
      paint,
    );
  }

  void _drawLeaf(Canvas canvas, Offset anchor) {
    final paint = Paint()
      ..color = AppColors.fitnessSuccess.withValues(alpha: 0.22);
    final path = Path()
      ..moveTo(anchor.dx, anchor.dy + 24)
      ..cubicTo(
        anchor.dx - 26,
        anchor.dy + 8,
        anchor.dx - 20,
        anchor.dy - 22,
        anchor.dx + 18,
        anchor.dy - 30,
      )
      ..cubicTo(
        anchor.dx + 26,
        anchor.dy + 2,
        anchor.dx + 14,
        anchor.dy + 20,
        anchor.dx,
        anchor.dy + 24,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_NouraScenePainter oldDelegate) =>
      oldDelegate.variant != variant;
}
