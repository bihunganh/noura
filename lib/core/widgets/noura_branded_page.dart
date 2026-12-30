import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_intro_composition.dart';
import 'noura_mascot_stage.dart';
import 'noura_scene_background.dart';
import 'noura_wrap_text.dart';

class NouraBrandedPage extends StatelessWidget {
  const NouraBrandedPage({
    required this.child,
    this.header,
    this.title,
    this.subtitle,
    this.titleKey,
    this.mascotAsset,
    this.mascotLabel,
    this.mascotPlacement = NouraMascotPlacement.bustTrailing,
    this.sceneVariant = NouraSceneVariant.onboarding,
    this.cardKey,
    super.key,
  });

  final Widget child;
  final Widget? header;
  final String? title;
  final Key? titleKey;
  final String? subtitle;
  final String? mascotAsset;
  final String? mascotLabel;
  final NouraMascotPlacement mascotPlacement;
  final NouraSceneVariant sceneVariant;
  final Key? cardKey;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    final auth = sceneVariant == NouraSceneVariant.auth;
    final type = Theme.of(context).textTheme;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: .12,
              child: NouraSceneBackground(variant: sceneVariant),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.mobileMaxWidth,
                ),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (header != null)
                        if (auth)
                          Row(
                            children: [
                              Expanded(child: header!),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppColors.of(context).isDark
                                      ? const Color(0xffe1ecff)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Image.asset(
                                  NouraOverlayAssets.wordmark,
                                  width: 102,
                                  height: 42,
                                  fit: BoxFit.contain,
                                  semanticLabel: 'NOURA',
                                ),
                              ),
                            ],
                          )
                        else
                          header!,
                      SizedBox(
                        height: keyboard
                            ? 8
                            : auth
                            ? 24
                            : 16,
                      ),
                      Row(
                        children: [
                          if (title != null)
                            Expanded(
                              child: NouraWrapText(
                                title!,
                                key: titleKey,
                                style: type.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          if (mascotAsset != null && !keyboard && !large) ...[
                            const SizedBox(width: 12),
                            ClipOval(
                              child: ColoredBox(
                                color: AppColors.of(context).lime,
                                child: SizedBox.square(
                                  dimension: auth ? 86 : 72,
                                  child: NouraMascotStage(
                                    asset: mascotAsset!,
                                    semanticLabel: mascotLabel,
                                    height: auth ? 86 : 72,
                                    compactHeight: auth ? 86 : 72,
                                    placement: mascotPlacement,
                                    alignment: Alignment.topCenter,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 8),
                        NouraWrapText(subtitle!, style: type.bodyMedium),
                      ],
                      SizedBox(height: keyboard ? 16 : 24),
                      KeyedSubtree(key: cardKey, child: child),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
