import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_metric_summary.dart';
import '../../../core/widgets/noura_progress_ring.dart';
import '../../../core/widgets/noura_surface.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import 'widgets/onboarding_step_scaffold.dart';

class DailyPlanPage extends ConsumerWidget {
  const DailyPlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(onboardingControllerProvider);
    final plan = profile.dailyPlan;
    if (plan == null || profile.goal == null || profile.activityLevel == null) {
      return const SizedBox.shrink();
    }

    return OnboardingStepScaffold(
      step: 4,
      stepLabel: 'Plan',
      title: 'Your daily plan',
      subtitle:
          'An estimated starting target based on the details you provided.',
      actionLabel: 'Start tracking',
      onAction: () {
        ref.read(onboardingControllerProvider.notifier).completeOnboarding();
        context.goNamed(AppRoutes.todayName);
      },
      children: [
        Center(
          child: NouraProgressRing(
            value: 1,
            label: 'daily target',
            valueLabel: '${plan.calorieTarget} kcal',
            size: 144,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        NouraMetricSummary(
          first: NouraMetricItem(
            label: 'Protein',
            value: '${plan.proteinGrams} g',
            color: AppColors.accentViolet,
          ),
          second: NouraMetricItem(
            label: 'Carbs',
            value: '${plan.carbohydrateGrams} g',
            color: AppColors.secondaryCyan,
          ),
          third: NouraMetricItem(
            label: 'Fat',
            value: '${plan.fatGrams} g',
            color: AppColors.accentOrange,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        NouraSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SummaryRow(label: 'Goal', value: profile.goal!.label),
              const SizedBox(height: AppSpacing.sm),
              _SummaryRow(
                label: 'Activity',
                value: profile.activityLevel!.label,
              ),
              const SizedBox(height: AppSpacing.sm),
              _SummaryRow(
                label: 'Target weight',
                value: '${_formatNumber(profile.targetWeightKg!)} kg',
              ),
            ],
          ),
        ),
        if (plan.lowerBoundaryApplied) ...[
          const SizedBox(height: AppSpacing.md),
          const Text(
            'A conservative lower calorie boundary was applied to this estimate.',
            key: Key('lower-boundary-note'),
            style: TextStyle(color: AppColors.warning),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        Text(
          'Estimated starting target for adults 18+. Not for pregnancy or '
          'breastfeeding and not medical advice. Your target may need adjustment '
          'with a qualified health professional.',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        TextButton.icon(
          key: const Key('edit-details'),
          onPressed: () => context.pushNamed(AppRoutes.bodyName),
          icon: const Icon(Icons.edit_rounded),
          label: const Text('Edit body details'),
        ),
      ],
    );
  }
}

String _formatNumber(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        Text(value, style: Theme.of(context).textTheme.labelLarge),
      ],
    );
  }
}
