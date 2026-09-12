import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_mascot_stage.dart';
import 'noura_scene_background.dart';

class NouraBrandedPage extends StatelessWidget {
  const NouraBrandedPage({
    required this.child,
    this.header,
    this.mascotAsset,
    this.mascotLabel,
    this.mascotHeight = 208,
    this.compactMascotHeight = 144,
    this.mascotMaxWidth = 260,
    this.mascotAlignment,
    this.collapseMascotForKeyboard = false,
    this.mascotPlacement = NouraMascotPlacement.cardOverlap,
    this.sceneVariant = NouraSceneVariant.onboarding,
    this.backgroundAsset,
    this.backgroundAlignment = Alignment.topCenter,
    this.cardOverlap = 32,
    this.mascotKey,
    this.cardKey,
    super.key,
  });

  final Widget child;
  final Widget? header;
  final String? mascotAsset;
  final String? mascotLabel;
  final double mascotHeight;
  final double compactMascotHeight;
  final double mascotMaxWidth;
  final Alignment? mascotAlignment;
  final bool collapseMascotForKeyboard;
  final NouraMascotPlacement mascotPlacement;
  final NouraSceneVariant sceneVariant;
  final String? backgroundAsset;
  final Alignment backgroundAlignment;
  final double cardOverlap;
  final Key? mascotKey;
  final Key? cardKey;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: NouraSceneBackground(
              variant: sceneVariant,
              asset: backgroundAsset,
              alignment: backgroundAlignment,
            ),
          ),
          if (backgroundAsset != null)
            const Positioned.fill(child: _ScenicContrastWash()),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final mascotIsCollapsed =
                    collapseMascotForKeyboard &&
                    (bottomInset > 0 || constraints.maxHeight < 600);
                final compact = constraints.maxHeight < 700;
                final reservedMascotHeight = mascotIsCollapsed
                    ? 0.0
                    : compact
                    ? compactMascotHeight
                    : mascotHeight;
                final double overlap = mascotIsCollapsed
                    ? 0.0
                    : cardOverlap
                          .clamp(0.0, reservedMascotHeight * 0.42)
                          .toDouble();
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.ml,
                    AppSpacing.sm,
                    AppSpacing.ml,
                    AppSpacing.lg + bottomInset,
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: AppSizes.mobileMaxWidth,
                        minHeight: constraints.maxHeight - AppSpacing.lg,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (header != null) ...[
                            header!,
                            const SizedBox(height: AppSpacing.xs),
                          ],
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              if (mascotAsset != null && !mascotIsCollapsed)
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  height: reservedMascotHeight,
                                  child: NouraMascotStage(
                                    key: mascotKey,
                                    asset: mascotAsset!,
                                    semanticLabel: mascotLabel,
                                    height: mascotHeight,
                                    compactHeight: compactMascotHeight,
                                    maxWidth: mascotMaxWidth,
                                    alignment: mascotAlignment,
                                    collapseWhenKeyboardVisible:
                                        collapseMascotForKeyboard,
                                    placement: mascotPlacement,
                                  ),
                                ),
                              Padding(
                                padding: EdgeInsets.only(
                                  top: mascotAsset == null
                                      ? 0
                                      : reservedMascotHeight - overlap,
                                ),
                                child: NouraBrandedCard(
                                  key: cardKey,
                                  child: child,
                                ),
                              ),
                            ],
                          ),
                        ],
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
}

class _ScenicContrastWash extends StatelessWidget {
  const _ScenicContrastWash();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.04),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.18),
          ],
          stops: const [0, 0.48, 1],
        ),
      ),
    ),
  );
}

class NouraBrandedCard extends StatelessWidget {
  const NouraBrandedCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.surfacePrimary,
      borderRadius: BorderRadius.circular(AppRadii.sheet),
      border: Border.all(color: AppColors.divider),
      boxShadow: AppShadows.surface,
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: EdgeInsets.all(
          constraints.maxWidth <= 340 ? AppSpacing.ml : AppSpacing.lg,
        ),
        child: child,
      ),
    ),
  );
}
