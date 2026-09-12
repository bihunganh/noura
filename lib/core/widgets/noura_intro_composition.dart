import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_mascot_stage.dart';
import 'noura_scene_background.dart';

abstract final class NouraOverlayAssets {
  static const wordmark = 'assets/overlays/noura_wordmark.png';
  static const growStronger = 'assets/overlays/bubble_grow_stronger.png';
  static const goodFuel = 'assets/overlays/bubble_good_fuel.png';
  static const smallSteps = 'assets/overlays/bubble_small_steps.png';
  static const ready = 'assets/overlays/bubble_ready.png';
  static const nutritionBoard = 'assets/overlays/nutrition_macro_board.png';
  static const progressBoard = 'assets/overlays/progress_board.png';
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
    this.topActionOnLeading = false,
    this.separatePrimaryAction,
    this.contentLift = 0,
    super.key,
  });

  final String backgroundAsset;
  final NouraIntroComposition composition;
  final String mascotAsset;
  final String mascotLabel;
  final String bubbleLabel;
  final Widget card;
  final Widget? topAction;
  final bool topActionOnLeading;
  final Widget? separatePrimaryAction;
  final double contentLift;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: NouraSceneBackground(asset: backgroundAsset)),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final tokens = _IntroLayoutTokens.resolve(
                  Size(constraints.maxWidth, constraints.maxHeight),
                  textScale,
                );
                final canvasWidth = math.min(
                  constraints.maxWidth,
                  AppSizes.mobileMaxWidth,
                );
                return Center(
                  child: SizedBox(
                    width: canvasWidth,
                    height: constraints.maxHeight,
                    child: Theme(
                      data: _introTheme(context),
                      child: SingleChildScrollView(
                        key: const Key('intro-vertical-scroll'),
                        padding: EdgeInsets.fromLTRB(
                          tokens.horizontalPadding,
                          tokens.topPadding,
                          tokens.horizontalPadding,
                          tokens.bottomPadding,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight:
                                constraints.maxHeight -
                                tokens.topPadding -
                                tokens.bottomPadding,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _IntroHeader(
                                height: tokens.headerHeight,
                                topAction: topAction,
                                topActionOnLeading: topActionOnLeading,
                              ),
                              SizedBox(
                                height:
                                    tokens.heroHeight *
                                    (composition ==
                                            NouraIntroComposition.getStarted
                                        ? 0.94
                                        : 1),
                                child: NouraIntroHero(
                                  composition: composition,
                                  mascotAsset: mascotAsset,
                                  mascotLabel: mascotLabel,
                                  bubbleLabel: bubbleLabel,
                                ),
                              ),
                              Transform.translate(
                                offset: Offset(
                                  0,
                                  -tokens.cardLift - contentLift,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    card,
                                    if (separatePrimaryAction != null) ...[
                                      SizedBox(
                                        height:
                                            tokens.actionGap - tokens.cardLift,
                                      ),
                                      separatePrimaryAction!,
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  ThemeData _introTheme(BuildContext context) {
    final base = Theme.of(context);
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadii.pill)),
    );
    return base.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: base.filledButtonTheme.style?.copyWith(
          minimumSize: const WidgetStatePropertyAll(
            Size.fromHeight(_IntroLayoutTokens.actionHeight),
          ),
          shape: const WidgetStatePropertyAll(shape),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: base.outlinedButtonTheme.style?.copyWith(
          minimumSize: const WidgetStatePropertyAll(
            Size.fromHeight(_IntroLayoutTokens.actionHeight),
          ),
          shape: const WidgetStatePropertyAll(shape),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.primary, width: 1.5),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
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
    final compactWidth = MediaQuery.sizeOf(context).width <= 370;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfacePrimary,
        borderRadius: BorderRadius.circular(AppRadii.sheet),
        border: Border.all(color: AppColors.divider),
        boxShadow: AppShadows.surface,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compactWidth ? AppSpacing.md : AppSpacing.lg,
          vertical: compactWidth ? AppSpacing.md : AppSpacing.ml,
        ),
        child: child,
      ),
    );
  }
}

class NouraIntroHero extends StatelessWidget {
  const NouraIntroHero({
    required this.composition,
    required this.mascotAsset,
    required this.mascotLabel,
    required this.bubbleLabel,
    super.key,
  });

  final NouraIntroComposition composition;
  final String mascotAsset;
  final String mascotLabel;
  final String bubbleLabel;

  @override
  Widget build(BuildContext context) {
    final spec = _HeroCompositionSpec.forComposition(composition);
    return LayoutBuilder(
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
            if (spec.boardAsset != null)
              positioned(
                spec.boardRect!,
                Semantics(
                  image: true,
                  label: spec.boardLabel,
                  child: ExcludeSemantics(
                    child: Image.asset(
                      spec.boardAsset!,
                      key: Key('intro-board-${composition.name}'),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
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
            positioned(
              spec.bubbleRect,
              Semantics(
                image: true,
                label: bubbleLabel,
                child: ExcludeSemantics(
                  child: Image.asset(
                    spec.bubbleAsset,
                    key: Key('intro-bubble-${composition.name}'),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _IntroHeader extends StatelessWidget {
  const _IntroHeader({
    required this.height,
    this.topAction,
    this.topActionOnLeading = false,
  });

  final double height;
  final Widget? topAction;
  final bool topActionOnLeading;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            image: true,
            label: 'NOURA',
            child: ExcludeSemantics(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  width: math.min(MediaQuery.sizeOf(context).width * 0.48, 204),
                  height: height * 0.82,
                  child: Image.asset(
                    NouraOverlayAssets.wordmark,
                    key: const Key('noura-wordmark'),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (topAction != null)
          Positioned(
            top: 0,
            left: topActionOnLeading ? 0 : null,
            right: topActionOnLeading ? null : 0,
            child: topAction!,
          ),
      ],
    ),
  );
}

class _IntroLayoutTokens {
  const _IntroLayoutTokens({
    required this.horizontalPadding,
    required this.topPadding,
    required this.bottomPadding,
    required this.headerHeight,
    required this.heroHeight,
    required this.cardLift,
    required this.actionGap,
  });

  static const actionHeight = 56.0;

  final double horizontalPadding;
  final double topPadding;
  final double bottomPadding;
  final double headerHeight;
  final double heroHeight;
  final double cardLift;
  final double actionGap;

  factory _IntroLayoutTokens.resolve(Size size, double textScale) {
    final landscape = size.width > size.height;
    final compact = size.height < 700;
    final tall = size.height >= 880;
    final textReduction = textScale <= 1.2
        ? 1.0
        : (1 - ((textScale - 1.2) * 0.42)).clamp(0.72, 1.0).toDouble();

    if (landscape) {
      return _IntroLayoutTokens(
        horizontalPadding: AppSpacing.ml,
        topPadding: AppSpacing.xxs,
        bottomPadding: AppSpacing.md,
        headerHeight: 70,
        heroHeight: 170 * textReduction,
        cardLift: 0,
        actionGap: AppSpacing.md,
      );
    }
    if (compact) {
      return _IntroLayoutTokens(
        horizontalPadding: AppSpacing.md,
        topPadding: AppSpacing.xxs,
        bottomPadding: AppSpacing.md,
        headerHeight: 86,
        heroHeight: size.height * 0.38 * textReduction,
        cardLift: 0,
        actionGap: AppSpacing.md,
      );
    }
    return _IntroLayoutTokens(
      horizontalPadding: AppSpacing.ml,
      topPadding: AppSpacing.xs,
      bottomPadding: tall ? AppSpacing.xl : AppSpacing.lg,
      headerHeight: tall ? 120 : 112,
      heroHeight: math.min(size.height * 0.47, 430) * textReduction,
      cardLift: 0,
      actionGap: tall ? AppSpacing.lg : AppSpacing.ml,
    );
  }
}

class _HeroCompositionSpec {
  const _HeroCompositionSpec({
    required this.mascotRect,
    required this.bubbleAsset,
    required this.bubbleRect,
    this.boardAsset,
    this.boardRect,
    this.boardLabel,
  });

  final _FractionalRect mascotRect;
  final String bubbleAsset;
  final _FractionalRect bubbleRect;
  final String? boardAsset;
  final _FractionalRect? boardRect;
  final String? boardLabel;

  factory _HeroCompositionSpec.forComposition(
    NouraIntroComposition composition,
  ) => switch (composition) {
    NouraIntroComposition.welcome => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(-0.09, 0.01, 1.16, 1.08),
      bubbleAsset: NouraOverlayAssets.growStronger,
      bubbleRect: _FractionalRect(0.57, -0.1, 0.48, 0.38),
    ),
    NouraIntroComposition.nutrition => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(0.1, 0.10, 1, 1.02),
      bubbleAsset: NouraOverlayAssets.goodFuel,
      bubbleRect: _FractionalRect(0.45, -0.16, 0.60, 0.47),
      boardAsset: NouraOverlayAssets.nutritionBoard,
      boardRect: _FractionalRect(0.00, -0.1, 0.54, 0.76),
      boardLabel:
          'Illustrated nutrition board showing calories, protein, and carbs',
    ),
    NouraIntroComposition.progress => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(-0.20, 0.03, 1.02, 1.06),
      bubbleAsset: NouraOverlayAssets.smallSteps,
      bubbleRect: _FractionalRect(0.54, -0.12, 0.49, 0.36),
      boardAsset: NouraOverlayAssets.progressBoard,
      boardRect: _FractionalRect(0.48, 0.32, 0.56, 0.58),
      boardLabel: 'Illustrated board showing steady progress toward goals',
    ),
    NouraIntroComposition.getStarted => const _HeroCompositionSpec(
      mascotRect: _FractionalRect(-0.09, 0.08, 1.18, 1.10),
      bubbleAsset: NouraOverlayAssets.ready,
      bubbleRect: _FractionalRect(0.55, -0.1, 0.48, 0.38),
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
