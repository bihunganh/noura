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
    final selected = ref.watch(onboardingControllerProvider).activityLevel;
    return OnboardingStepScaffold(
      step: 3,
      stepLabel: 'Activity',
      title: 'How active are you?',
      subtitle:
          'Choose the closest description. The multiplier remains part of the calculation model.',
      actionLabel: 'Calculate my plan',
      onAction: selected == null
          ? null
          : () {
              ref.read(onboardingControllerProvider.notifier).calculatePlan();
              context.pushNamed(AppRoutes.planName);
            },
      children: [
        for (final level in ActivityLevel.values) ...[
          OnboardingSelectionCard(
            key: Key('activity-${level.name}'),
            title: level.label,
            description: level.description,
            selected: selected == level,
            onTap: () => ref
                .read(onboardingControllerProvider.notifier)
                .selectActivity(level),
          ),
          if (level != ActivityLevel.values.last)
            const SizedBox(height: AppSpacing.xs),
        ],
      ],
    );
  }
}
