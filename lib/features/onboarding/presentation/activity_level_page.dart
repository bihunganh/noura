import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import 'widgets/onboarding_step_scaffold.dart';

class ActivityLevelPage extends ConsumerWidget {
  const ActivityLevelPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(onboardingControllerProvider);
    final controller = ref.read(onboardingControllerProvider.notifier);
    final needsResistanceFrequency =
        profile.nutritionFocus == NutritionFocus.muscleAndBodyComposition;
    return OnboardingStepScaffold(
      step: 3,
      stepLabel: 'Activity',
      title: 'How active are you?',
      subtitle:
          'Choose the closest description. Activity sets one TDEE multiplier.',
      actionLabel: 'Calculate my plan',
      mascotAsset: needsResistanceFrequency
          ? NouraMascotAssets.holdingDumbbell
          : NouraMascotAssets.presentingNutrition,
      mascotLabel: 'NOURA supports your activity plan',
      mascotPlacement: NouraMascotPlacement.bustTrailing,
      // Mascot: x (-1 left, 0 center, 1 right), y (-1 top, 1 bottom).
      mascotAlignment: const Alignment(1, 1),
      mascotHeight: 224,
      compactMascotHeight: 112,
      mascotMaxWidth: 460,
      cardOverlap: 54,
      backgroundAsset: NouraBackgroundAssets.activity,
      onAction: profile.hasValidActivity
          ? () {
              controller.calculatePlan();
              context.pushNamed(AppRoutes.planName);
            }
          : null,
      children: [
        for (final level in ActivityLevel.values) ...[
          OnboardingSelectionCard(
            key: Key('activity-${level.name}'),
            title: level.label,
            description: level.description,
            selected: profile.activityLevel == level,
            onTap: () => controller.selectActivity(level),
            icon: switch (level) {
              ActivityLevel.sedentary => Icons.chair_alt_outlined,
              ActivityLevel.light => Icons.directions_walk_rounded,
              ActivityLevel.moderate => Icons.directions_run_rounded,
              ActivityLevel.veryActive => Icons.fitness_center_rounded,
            },
            iconColor: switch (level) {
              ActivityLevel.sedentary => const Color(0xFF6D8EAD),
              ActivityLevel.light => const Color(0xFF42A877),
              ActivityLevel.moderate => const Color(0xFFF08A3C),
              ActivityLevel.veryActive => const Color(0xFF8069C5),
            },
            iconBackgroundColor: switch (level) {
              ActivityLevel.sedentary => const Color(0xFFE8F1F8),
              ActivityLevel.light => const Color(0xFFE2F6EA),
              ActivityLevel.moderate => const Color(0xFFFFEEDF),
              ActivityLevel.veryActive => const Color(0xFFF0EBFC),
            },
          ),
          if (level != ActivityLevel.values.last)
            const SizedBox(height: AppSpacing.xs),
        ],
        if (needsResistanceFrequency) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            'How often do you do resistance training?',
            key: const Key('resistance-frequency-heading'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'This adds profile context only. It does not change your activity multiplier or add calories.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final frequency in ResistanceTrainingFrequency.values) ...[
            OnboardingSelectionCard(
              key: Key('resistance-${frequency.name}'),
              title: frequency.label,
              description: 'Resistance-training frequency',
              selected: profile.resistanceTrainingFrequency == frequency,
              onTap: () =>
                  controller.selectResistanceTrainingFrequency(frequency),
              icon: Icons.fitness_center_rounded,
              iconColor: switch (frequency) {
                ResistanceTrainingFrequency.notCurrently => const Color(
                  0xFF8291A3,
                ),
                ResistanceTrainingFrequency.oneToTwo => const Color(0xFF5A9FD3),
                ResistanceTrainingFrequency.threeToFour => const Color(
                  0xFF42A877,
                ),
                ResistanceTrainingFrequency.fivePlus => const Color(0xFF8069C5),
              },
              iconBackgroundColor: switch (frequency) {
                ResistanceTrainingFrequency.notCurrently => const Color(
                  0xFFF0F4F8,
                ),
                ResistanceTrainingFrequency.oneToTwo => const Color(0xFFE6F3FC),
                ResistanceTrainingFrequency.threeToFour => const Color(
                  0xFFE2F6EA,
                ),
                ResistanceTrainingFrequency.fivePlus => const Color(0xFFF0EBFC),
              },
            ),
            if (frequency != ResistanceTrainingFrequency.values.last)
              const SizedBox(height: AppSpacing.xs),
          ],
        ],
      ],
    );
  }
}
