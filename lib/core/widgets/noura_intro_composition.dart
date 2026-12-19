import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_mascot_stage.dart';
import 'noura_scene_background.dart';
import 'noura_wrap_text.dart';

abstract final class NouraOverlayAssets {
  static const wordmark = 'assets/overlays/noura_wordmark.png';
}

enum NouraIntroComposition { welcome, nutrition, progress, getStarted }

/// Responsive scene shared by the three intro pages and the Get Started page.
///
/// The background, brand, mascot, and illustration overlays stay as independent
/// proportional layers. The card and controls remain live Flutter widgets.
class NouraIntroCompositionScaffold extends StatelessWidget {
  const NouraIntroCompositionScaffold({
    required this.backgroundAsset,
    required this.composition,
    required this.mascotAsset,
    required this.mascotLabel,
    required this.bubbleLabel,
    required this.card,
    this.topAction,
    this.separatePrimaryAction,
    super.key,
  });

  final String backgroundAsset;
  final NouraIntroComposition composition;
  final String mascotAsset;
  final String mascotLabel;
  final String bubbleLabel;
  final Widget card;
  final Widget? topAction;
  final Widget? separatePrimaryAction;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, size) {
            final compact = size.maxHeight < 700;
            final scaled = MediaQuery.textScalerOf(context).scale(16) > 19;
            final heroHeight =
                (size.maxHeight *
                        (scaled
                            ? .26
                            : compact
                            ? .32
                            : .39))
                    .clamp(156.0, 360.0)
                    .toDouble();
            return Center(
              child: SizedBox(
                width: math.min(size.maxWidth, AppSizes.mobileMaxWidth),
                height: size.maxHeight,
                child: SingleChildScrollView(
                  key: const Key('intro-vertical-scroll'),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(0.0, size.maxHeight - 36),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppColors.of(context).isDark
                                      ? const Color(0xffe1ecff)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Image.asset(
                                  NouraOverlayAssets.wordmark,
                                  key: const Key('noura-wordmark'),
                                  semanticLabel: 'NOURA',
                                  width: 136,
                                  height: 48,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ),
                            if (topAction != null) ...[
                              const Spacer(),
                              Flexible(child: topAction!),
                            ],
                          ],
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: compact ? 12 : 20,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: NouraSceneBackground(
                                    asset: backgroundAsset,
                                  ),
                                ),
                                NouraIntroHero(
                                  height: heroHeight,
                                  composition: composition,
                                  mascotAsset: mascotAsset,
                                  mascotLabel: mascotLabel,
                                  bubbleLabel: bubbleLabel,
                                ),
                              ],
                            ),
                          ),
                        ),
                        card,
                        if (separatePrimaryAction != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: separatePrimaryAction!,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class NouraIntroContentCard extends StatelessWidget {
  const NouraIntroContentCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: child,
    );
  }
}

class NouraIntroHero extends StatelessWidget {
  const NouraIntroHero({
    required this.height,
    required this.composition,
    required this.mascotAsset,
    required this.mascotLabel,
    required this.bubbleLabel,
    super.key,
  });

  final double height;
  final NouraIntroComposition composition;
  final String mascotAsset;
  final String mascotLabel;
  final String bubbleLabel;

  @override
  Widget build(BuildContext context) {
    final spec = _HeroCompositionSpec.forComposition(composition);
    final bubble = _SpeechBubble(
      bubbleLabel,
      key: Key('intro-bubble-${composition.name}'),
    );
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 19;
    final stage = SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          Widget positioned(_FractionalRect rect, Widget child) => Positioned(
            left: size.width * rect.left,
            top: size.height * rect.top,
            width: size.width * rect.width,
            height: size.height * rect.height,
            child: child,
          );

          return Stack(
            key: Key('intro-hero-${composition.name}'),
            clipBehavior: Clip.none,
            children: [
              positioned(
                spec.mascotRect,
                NouraMascotStage(
                  key: Key('intro-mascot-${composition.name}'),
                  asset: mascotAsset,
                  semanticLabel: mascotLabel,
                  height: size.height * spec.mascotRect.height,
                  compactHeight: size.height * spec.mascotRect.height,
                  maxWidth: size.width * spec.mascotRect.width,
                  placement: NouraMascotPlacement.fullBodyCenter,
                ),
              ),
              if (spec.boardRect case final rect?)
                positioned(
                  rect,
                  _IllustrationBoard(
                    key: Key('intro-board-${composition.name}'),
                    nutrition: composition == NouraIntroComposition.nutrition,
                  ),
                ),
              if (!largeText)
                positioned(
                  spec.bubbleRect,
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topRight,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.max(
                          156.0,
                          size.width * spec.bubbleRect.width,
                        ),
                      ),
                      child: bubble,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
    if (!largeText) return stage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Align(alignment: Alignment.centerRight, child: bubble),
        ),
        const SizedBox(height: AppSpacing.xs),
        stage,
      ],
    );
  }
}

/// Labels stay live and selectable by screen readers. The original English
/// illustrations remain untouched in the asset archive.
class _SpeechBubble extends StatelessWidget {
  const _SpeechBubble(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: text,
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).hero,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(AppRadii.sheet),
          topRight: Radius.circular(AppRadii.sheet),
          bottomRight: Radius.circular(AppRadii.sheet),
          bottomLeft: Radius.circular(AppSpacing.xxs),
        ),
        boxShadow: AppShadows.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: NouraWrapText(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: AppColors.of(context).lime,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

class _IllustrationBoard extends StatelessWidget {
  const _IllustrationBoard({required this.nutrition, super.key});

  final bool nutrition;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    image: true,
    excludeSemantics: true,
    label: nutrition
        ? 'Minh họa năng lượng, chất đạm và tinh bột'
        : 'Minh họa biểu đồ tiến trình theo thời gian',
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.of(context).surfacePrimary,
          border: Border.all(
            color: AppColors.of(context).secondaryContainer,
            width: 3,
          ),
          borderRadius: BorderRadius.circular(AppRadii.dialog),
          boxShadow: AppShadows.raisedControl,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: DefaultTextStyle(
            style: Theme.of(
              context,
            ).textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w800),
            child: nutrition
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _NutrientLabel(
                        Icons.local_fire_department_rounded,
                        AppColors.of(context).metricFat,
                        'Calo',
                      ),
                      SizedBox(height: AppSpacing.xs),
                      _NutrientLabel(
                        Icons.egg_outlined,
                        AppColors.of(context).metricProtein,
                        'Đạm',
                      ),
                      SizedBox(height: AppSpacing.xs),
                      _NutrientLabel(
                        Icons.grass_rounded,
                        AppColors.of(context).metricCarbohydrate,
                        'Tinh bột',
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Text('Tiến trình'),
                      SizedBox(height: AppSpacing.xs),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.of(context).paleMint,
                          borderRadius: BorderRadius.all(
                            Radius.circular(AppRadii.small),
                          ),
                        ),
                        child: SizedBox(
                          width: 112,
                          height: 60,
                          child: Icon(
                            Icons.show_chart_rounded,
                            size: 60,
                            color: AppColors.of(context).fitnessSuccess,
                          ),
                        ),
                      ),
                      SizedBox(height: AppSpacing.xs),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.calendar_month_rounded,
                            color: AppColors.of(context).secondary,
                          ),
                          SizedBox(width: AppSpacing.sm),
                          Icon(
                            Icons.flag_rounded,
                            color: AppColors.of(context).metricFat,
                          ),
                          SizedBox(width: AppSpacing.sm),
                          Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.of(context).fitnessSuccess,
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}

class _NutrientLabel extends StatelessWidget {
  const _NutrientLabel(this.icon, this.color, this.label);

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: Icon(icon, size: AppSizes.iconStandard, color: color),
        ),
      ),
      const SizedBox(width: AppSpacing.xs),
      Text(label),
    ],
  );
}

class _HeroCompositionSpec {
  const _HeroCompositionSpec({
    required this.mascotRect,
    required this.bubbleRect,
    this.boardRect,
  });

  final _FractionalRect mascotRect;
  final _FractionalRect bubbleRect;
  final _FractionalRect? boardRect;

  factory _HeroCompositionSpec.forComposition(
    NouraIntroComposition composition,
  ) => switch (composition) {
    NouraIntroComposition.welcome => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(0, 0.14, 1, 0.86),
      bubbleRect: _FractionalRect(0.50, 0.05, 0.45, 0.27),
    ),
    NouraIntroComposition.nutrition => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(0.27, 0.18, 0.76, 0.82),
      bubbleRect: _FractionalRect(0.44, 0.05, 0.51, 0.26),
      boardRect: _FractionalRect(0.04, 0.20, 0.38, 0.60),
    ),
    NouraIntroComposition.progress => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(-0.08, 0.11, 0.82, 0.89),
      bubbleRect: _FractionalRect(0.42, 0.05, 0.53, 0.27),
      boardRect: _FractionalRect(0.60, 0.34, 0.34, 0.55),
    ),
    NouraIntroComposition.getStarted => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(0, 0.15, 1, 0.85),
      bubbleRect: _FractionalRect(0.39, 0.05, 0.56, 0.27),
    ),
  };
}

class _FractionalRect {
  const _FractionalRect(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;
}
