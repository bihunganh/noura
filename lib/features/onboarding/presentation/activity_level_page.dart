import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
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
            ),
            if (frequency != ResistanceTrainingFrequency.values.last)
              const SizedBox(height: AppSpacing.xs),
          ],
        ],
      ],
    );
  }
}
