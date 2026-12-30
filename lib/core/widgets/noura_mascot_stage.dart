import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

enum NouraMascotPlacement {
  fullBodyCenter,
  fullBodyLeading,
  fullBodyTrailing,
  bustLeading,
  bustTrailing,
  cardOverlap,
  bottomCrop,
  cameo,
}

abstract final class NouraMascotAssets {
  static const mainHero = 'assets/mascot/noura_mascot_main_hero.png';
  static const thumbsUp = 'assets/mascot/noura_mascot_thumbs_up.png';
  static const pointingUp = 'assets/mascot/noura_mascot_pointing_up.png';
  static const holdingDumbbell =
      'assets/mascot/noura_mascot_holding_dumbbell.png';
  static const presentingNutrition =
      'assets/mascot/noura_mascot_presenting_nutrition.png';
  static const holdingShaker = 'assets/mascot/noura_mascot_holding_shaker.png';
  static const encouraging = 'assets/mascot/noura_mascot_encouraging.png';
  static const curious = 'assets/mascot/noura_mascot_curious.png';
  static const celebratingProgress =
      'assets/mascot/noura_mascot_celebrating_progress.png';
}

class NouraMascotStage extends StatelessWidget {
  const NouraMascotStage({
    required this.asset,
    this.semanticLabel,
    this.height = 208,
    this.compactHeight = 144,
    this.maxWidth = 260,
    this.alignment,
    this.collapseWhenKeyboardVisible = false,
    this.placement = NouraMascotPlacement.fullBodyCenter,
    super.key,
  });

  final String asset;
  final String? semanticLabel;
  final double height;
  final double compactHeight;
  final double maxWidth;
  final Alignment? alignment;
  final bool collapseWhenKeyboardVisible;
  final NouraMascotPlacement placement;

  @override
  Widget build(BuildContext context) {
    if (collapseWhenKeyboardVisible &&
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final availableHeight = MediaQuery.sizeOf(context).height < 700
        ? compactHeight
        : height;
    // Constrain decode by the actual maximum width, including cropped poses.
    // Round upward to reuse nearby cache entries without losing pixel density.
    final width = _effectiveMaxWidth * MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = width > 0 && width <= 1024
        ? (width / 64).ceil() * 64
        : null;
    final image = Image.asset(
      cacheWidth: decodeWidth,
      asset,
      key: ValueKey(asset),
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      semanticLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
    );
    final alignedImage = Align(
      alignment: alignment ?? _alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: _effectiveMaxWidth),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: image,
        ),
      ),
    );
    final deliberatelyCropped = switch (placement) {
      NouraMascotPlacement.bustLeading ||
      NouraMascotPlacement.bustTrailing ||
      NouraMascotPlacement.bottomCrop => true,
      _ => false,
    };
    final content = deliberatelyCropped
        ? ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: availableHeight * 1.42,
              child: SizedBox(
                height: availableHeight * 1.42,
                child: alignedImage,
              ),
            ),
          )
        : alignedImage;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: availableHeight,
      child: AnimatedSwitcher(
        duration: reduceMotion ? Duration.zero : AppDurations.illustration,
        switchInCurve: AppMotion.standardCurve,
        switchOutCurve: AppMotion.standardCurve,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey('$asset-${placement.name}'),
          child: content,
        ),
      ),
    );
  }

  Alignment get _alignment => switch (placement) {
    NouraMascotPlacement.fullBodyLeading ||
    NouraMascotPlacement.bustLeading ||
    NouraMascotPlacement.bottomCrop => Alignment.bottomLeft,
    NouraMascotPlacement.fullBodyTrailing ||
    NouraMascotPlacement.bustTrailing ||
    NouraMascotPlacement.cameo => Alignment.bottomRight,
    _ => Alignment.bottomCenter,
  };

  double get _effectiveMaxWidth => switch (placement) {
    NouraMascotPlacement.cameo => maxWidth * 0.62,
    NouraMascotPlacement.bustLeading ||
    NouraMascotPlacement.bustTrailing => maxWidth * 1.08,
    _ => maxWidth,
  };
}
