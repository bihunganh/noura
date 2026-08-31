import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_metric_summary.dart';
import '../../../core/widgets/noura_progress_ring.dart';
import '../../../core/widgets/noura_surface.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import 'widgets/onboarding_step_scaffold.dart';

class DailyPlanPage extends ConsumerStatefulWidget {
  const DailyPlanPage({super.key});

  @override
  ConsumerState<DailyPlanPage> createState() => _DailyPlanPageState();
}

class _DailyPlanPageState extends ConsumerState<DailyPlanPage> {
  late final AuthController _authController;
  late final int _operationOwner;

  @override
  void initState() {
    super.initState();
    _authController = ref.read(authControllerProvider.notifier);
    _operationOwner = _authController.openTransientScope(
      AuthTransientScope.onboarding,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _authController.closeTransientScope(_operationOwner),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(onboardingControllerProvider);
    final auth = ref.watch(authControllerProvider);
    final plan = profile.dailyPlan;
    final goal = profile.goalSelection;
    if (plan == null || goal == null || profile.activityLevel == null) {
      return const SizedBox.shrink();
    }
    final isBodyComposition =
        goal.focus == NutritionFocus.muscleAndBodyComposition;
    final isSignedInIncomplete =
        auth.session.status == AuthStatus.signedInIncomplete;
    final pageError = auth.errorFor(
      AuthTransientScope.onboarding,
      _operationOwner,
    );

    return OnboardingStepScaffold(
      step: 4,
      stepLabel: 'Plan',
      title: 'Your daily plan',
      subtitle: 'Estimated starting target based on the details you provided.',
      actionLabel: isSignedInIncomplete
          ? 'Save plan'
          : 'Create account & save plan',
      actionIsLoading: isSignedInIncomplete && auth.isSubmitting,
      onAction: auth.isSubmitting
          ? null
          : () => _complete(context, ref, auth.session.status),
      children: [
        if (isSignedInIncomplete && pageError != null) ...[
          Text(
            pageError,
            key: const Key('onboarding-persistence-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Center(
          child: NouraProgressRing(
            value: 1,
            label: 'Daily calories',
            valueLabel: '${plan.calorieTarget} kcal',
            size: 144,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        NouraMetricSummary(
          first: isBodyComposition
              ? NouraMetricItem(
                  label: 'Daily protein',
                  value: '${plan.proteinGrams} g',
                  color: AppColors.accentViolet,
                )
              : NouraMetricItem(
                  label: 'Carbs',
                  value: '${plan.carbohydrateGrams} g',
                  color: AppColors.secondaryCyan,
                ),
          second: isBodyComposition
              ? NouraMetricItem(
                  label: 'Carbs',
                  value: '${plan.carbohydrateGrams} g',
                  color: AppColors.secondaryCyan,
                )
              : NouraMetricItem(
                  label: 'Protein',
                  value: '${plan.proteinGrams} g',
                  color: AppColors.accentViolet,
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
              _SummaryRow(label: 'Focus', value: goal.focus.label),
              const SizedBox(height: AppSpacing.sm),
              _SummaryRow(label: 'Goal', value: goal.label),
              const SizedBox(height: AppSpacing.sm),
              _SummaryRow(
                label: 'Activity',
                value: profile.activityLevel!.label,
              ),
              if (profile.resistanceTrainingFrequency != null) ...[
                const SizedBox(height: AppSpacing.sm),
                _SummaryRow(
                  label: 'Resistance training',
                  value: profile.resistanceTrainingFrequency!.label,
                ),
              ],
              if (profile.targetWeightKg != null) ...[
                const SizedBox(height: AppSpacing.sm),
                _SummaryRow(
                  label: 'Target weight',
                  value: '${_formatNumber(profile.targetWeightKg!)} kg',
                ),
              ],
              if (goal.weightGoal != null) ...[
                const SizedBox(height: AppSpacing.sm),
                _SummaryRow(
                  label: 'Weight direction',
                  value: goal.weightGoal!.directionLabel,
                ),
              ],
            ],
          ),
        ),
        if (isBodyComposition) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            goal.bodyCompositionGoal!.planExplanation,
            key: const Key('body-composition-plan-explanation'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Nutrition is only one part of body-composition progress. '
            'NOURA does not provide a workout schedule in this version.',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
        if (profile.resistanceTrainingFrequency ==
            ResistanceTrainingFrequency.notCurrently) ...[
          const SizedBox(height: AppSpacing.md),
          const Text(
            'Muscle-focused goals also require a consistent resistance-training '
            'stimulus. NOURA currently supports the nutrition side of your plan.',
            key: Key('resistance-training-note'),
            style: TextStyle(color: AppColors.warning),
          ),
        ],
        if (plan.lowerBoundaryApplied) ...[
          const SizedBox(height: AppSpacing.md),
          const Text(
            'A conservative lower calorie boundary was applied to this estimate.',
            key: Key('lower-boundary-note'),
            style: TextStyle(color: AppColors.warning),
          ),
        ],
        if (plan.proteinCapApplied) ...[
          const SizedBox(height: AppSpacing.md),
          const Text(
            'The protein target was capped at 30% of daily calories.',
            key: Key('protein-cap-note'),
            style: TextStyle(color: AppColors.warning),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        Text(
          'Estimated starting target for adults 18+. Not for pregnancy or '
          'breastfeeding and not medical advice. Individual needs and health '
          'conditions may require guidance from a qualified professional.',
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

  Future<void> _complete(
    BuildContext context,
    WidgetRef ref,
    AuthStatus status,
  ) async {
    if (status == AuthStatus.signedInComplete) {
      context.goNamed(AppRoutes.todayName);
      return;
    }
    if (status == AuthStatus.signedInIncomplete) {
      final success = await ref
          .read(authControllerProvider.notifier)
          .completeSignedInOnboarding(operationOwner: _operationOwner);
      if (context.mounted && success) {
        context.goNamed(AppRoutes.todayName);
      }
      return;
    }
    context.pushNamed(AppRoutes.signUpName);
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ],
    );
  }
}
