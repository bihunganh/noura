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

class GoalPage extends ConsumerWidget {
  const GoalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(onboardingControllerProvider);
    final controller = ref.read(onboardingControllerProvider.notifier);
    return OnboardingStepScaffold(
      step: 1,
      stepLabel: 'Goal',
      title: 'What should your nutrition plan support?',
      subtitle:
          'Choose a focus, then select the outcome that matters most to you.',
      actionLabel: 'Continue',
      mascotAsset:
          profile.nutritionFocus == NutritionFocus.muscleAndBodyComposition
          ? NouraMascotAssets.holdingDumbbell
          : NouraMascotAssets.pointingUp,
      mascotLabel: 'NOURA helps you choose a nutrition goal',
      mascotPlacement: NouraMascotPlacement.fullBodyTrailing,
      // Mascot: x (-1 left, 0 center, 1 right), y (-1 top, 1 bottom).
      mascotAlignment: const Alignment(1, 1),
      mascotHeight: 380,
      compactMascotHeight: 172,
      mascotMaxWidth: 420,
      cardOverlap: 350,
      backgroundAsset: NouraBackgroundAssets.goal,
      onAction: profile.hasValidGoal
          ? () => context.pushNamed(AppRoutes.bodyName)
          : null,
      children: [
        Text('Nutrition focus', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: AppSpacing.xs),
        for (final focus in NutritionFocus.values) ...[
          OnboardingSelectionCard(
            key: Key('focus-${focus.name}'),
            title: focus.label,
            description: focus.description,
            selected: profile.nutritionFocus == focus,
            onTap: () => controller.selectFocus(focus),
            icon: focus == NutritionFocus.weightManagement
                ? Icons.monitor_weight_outlined
                : Icons.accessibility_new_rounded,
          ),
          if (focus != NutritionFocus.values.last)
            const SizedBox(height: AppSpacing.xs),
        ],
        if (profile.nutritionFocus != null) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Choose an outcome',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          if (profile.nutritionFocus == NutritionFocus.weightManagement)
            for (final goal in WeightGoal.values) ...[
              OnboardingSelectionCard(
                key: Key('weight-goal-${goal.name}'),
                title: goal.label,
                description: goal.description,
                selected: profile.weightGoal == goal,
                onTap: () => controller.selectWeightGoal(goal),
                icon: switch (goal) {
                  WeightGoal.loseWeight => Icons.south_east_rounded,
                  WeightGoal.maintainWeight => Icons.balance_rounded,
                  WeightGoal.gainWeight => Icons.north_east_rounded,
                },
              ),
              if (goal != WeightGoal.values.last)
                const SizedBox(height: AppSpacing.xs),
            ]
          else
            for (final goal in BodyCompositionGoal.values) ...[
              OnboardingSelectionCard(
                key: Key('body-goal-${goal.name}'),
                title: goal.label,
                description: goal.description,
                selected: profile.bodyCompositionGoal == goal,
                onTap: () => controller.selectBodyCompositionGoal(goal),
                icon: switch (goal) {
                  BodyCompositionGoal.loseFat => Icons.trending_down_rounded,
                  BodyCompositionGoal.buildMuscle =>
                    Icons.fitness_center_rounded,
                  BodyCompositionGoal.recomposition => Icons.sync_rounded,
                },
              ),
              if (goal != BodyCompositionGoal.values.last)
                const SizedBox(height: AppSpacing.xs),
            ],
        ],
      ],
    );
  }
}
