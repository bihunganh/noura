import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_intro_composition.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return NouraIntroCompositionScaffold(
      backgroundAsset: NouraBackgroundAssets.getStarted,
      composition: NouraIntroComposition.getStarted,
      mascotAsset: NouraMascotAssets.thumbsUp,
      mascotLabel: 'NOURA gives you a thumbs up',
      bubbleLabel: 'Ready when you are!',
      card: NouraIntroContentCard(
        key: const Key('welcome-content-card'),
        child: ConstrainedBox(
          key: const Key('welcome-hero-content'),
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Fuel your progress.',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Smarter calorie tracking, built around you.',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.ml),
              const _WelcomePromise(),
              const SizedBox(height: AppSpacing.ml),
              NouraPrimaryButton(
                key: const Key('get-started'),
                label: 'Get Started',
                onPressed: () =>
                    context.pushNamed(AppRoutes.onboardingNicknameName),
              ),
              const SizedBox(height: AppSpacing.sm),
              NouraOutlinedButton(
                key: const Key('welcome-sign-in'),
                label: 'Sign In',
                onPressed: () => context.pushNamed(AppRoutes.signInName),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WelcomePromise extends StatelessWidget {
  const _WelcomePromise();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.paleMint,
      borderRadius: BorderRadius.circular(AppRadii.pill),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.eco_rounded,
            color: AppColors.fitnessSuccess,
            size: AppSizes.iconMedium,
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              'Eat well. Train smart. Live better.',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    ),
  );
}
