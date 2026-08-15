import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import 'widgets/onboarding_step_scaffold.dart';

class GoalPage extends ConsumerWidget {
  const GoalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedGoal = ref.watch(onboardingControllerProvider).goal;
    return OnboardingStepScaffold(
      step: 1,
      stepLabel: 'Goal',
      title: 'What is your goal?',
      subtitle: 'Choose one focus. You can edit it before accepting your plan.',
      actionLabel: 'Continue',
      onAction: selectedGoal == null
          ? null
          : () => context.pushNamed(AppRoutes.bodyName),
      children: [
        for (final goal in NutritionGoal.values) ...[
          OnboardingSelectionCard(
            key: Key('goal-${goal.name}'),
            title: goal.label,
            description: goal.description,
            selected: selectedGoal == goal,
            onTap: () => ref
                .read(onboardingControllerProvider.notifier)
                .selectGoal(goal),
            icon: switch (goal) {
              NutritionGoal.lose => Icons.south_east_rounded,
              NutritionGoal.maintain => Icons.balance_rounded,
              NutritionGoal.gain => Icons.north_east_rounded,
            },
          ),
          if (goal != NutritionGoal.values.last) const SizedBox(height: 12),
        ],
      ],
    );
  }
}
