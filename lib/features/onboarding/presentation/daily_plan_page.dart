import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_metric_summary.dart';
import '../../../core/widgets/noura_inline_message.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_progress_ring.dart';
import '../../../core/widgets/noura_surface.dart';
import '../../../core/widgets/noura_scene_background.dart';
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
      mascotAsset: NouraMascotAssets.holdingShaker,
      mascotLabel: 'NOURA presents your daily nutrition plan',
      mascotPlacement: NouraMascotPlacement.fullBodyLeading,
      // Mascot: x (-1 left, 0 center, 1 right), y (-1 top, 1 bottom).
      mascotAlignment: const Alignment(1.5, 1),
      mascotHeight: 284,
      compactMascotHeight: 112,
      mascotMaxWidth: 260,
      cardOverlap: 144,
      backgroundAsset: NouraBackgroundAssets.dailyPlan,
      actionIsLoading: isSignedInIncomplete && auth.isSubmitting,
      onAction: auth.isSubmitting
          ? null
          : () => _complete(context, ref, auth.session.status),
      children: [
        if (isSignedInIncomplete && pageError != null) ...[
          NouraInlineMessage(
            key: const Key('onboarding-persistence-error'),
            message: pageError,
            tone: NouraMessageTone.error,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Center(
          child: NouraProgressRing(
            value: 1,
            label: 'Daily calories',
            valueLabel: '${plan.calorieTarget} kcal',
            color: const Color.fromARGB(255, 255, 117, 48),
            size: 144,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        NouraMetricSummary(
          first: isBodyComposition
              ? NouraMetricItem(
                  label: 'Daily protein',
                  value: '${plan.proteinGrams} g',
                  color: AppColors.metricProtein,
                  iconWidget: const _ChickenDrumstickIcon(
                    color: AppColors.metricProtein,
                  ),
                )
              : NouraMetricItem(
                  label: 'Carbs',
                  value: '${plan.carbohydrateGrams} g',
                  color: AppColors.metricCarbohydrate,
                  icon: Icons.bolt_rounded,
                ),
          second: isBodyComposition
              ? NouraMetricItem(
                  label: 'Carbs',
                  value: '${plan.carbohydrateGrams} g',
                  color: AppColors.metricCarbohydrate,
                  icon: Icons.bolt_rounded,
                )
              : NouraMetricItem(
                  label: 'Protein',
                  value: '${plan.proteinGrams} g',
                  color: AppColors.metricProtein,
                  iconWidget: const _ChickenDrumstickIcon(
                    color: AppColors.metricProtein,
                  ),
                ),
          third: NouraMetricItem(
            label: 'Fat',
            value: '${plan.fatGrams} g',
            color: AppColors.metricFat,
            icon: Icons.water_drop_outlined,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        NouraSurface(
          color: const Color(0xFFE7F3FC),
          borderColor: const Color(0xFFB9D9EF),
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
          const NouraInlineMessage(
            message:
                'Muscle-focused goals also require a consistent resistance-training '
                'stimulus. NOURA currently supports the nutrition side of your plan.',
            key: Key('resistance-training-note'),
            tone: NouraMessageTone.warning,
          ),
        ],
        if (plan.lowerBoundaryApplied) ...[
          const SizedBox(height: AppSpacing.md),
          const NouraInlineMessage(
            message:
                'A conservative lower calorie boundary was applied to this estimate.',
            key: Key('lower-boundary-note'),
            tone: NouraMessageTone.warning,
          ),
        ],
        if (plan.proteinCapApplied) ...[
          const SizedBox(height: AppSpacing.md),
          const NouraInlineMessage(
            message: 'The protein target was capped at 30% of daily calories.',
            key: Key('protein-cap-note'),
            tone: NouraMessageTone.warning,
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
        SizedBox(
          width: 150,
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.left,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ],
    );
  }
}

class _ChickenDrumstickIcon extends StatelessWidget {
  const _ChickenDrumstickIcon({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: CustomPaint(
      size: const Size(24, 24),
      painter: _ChickenDrumstickPainter(color),
    ),
  );
}

class _ChickenDrumstickPainter extends CustomPainter {
  const _ChickenDrumstickPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    canvas.scale(scale);
    final meat = Path()
      ..moveTo(3.2, 14.4)
      ..cubicTo(3.2, 9.8, 6.5, 6.5, 10.4, 6.5)
      ..cubicTo(14.7, 6.5, 17.4, 9.3, 17.4, 13.0)
      ..cubicTo(17.4, 17.3, 13.7, 20.1, 9.5, 20.1)
      ..cubicTo(5.8, 20.1, 3.2, 17.8, 3.2, 14.4)
      ..close();
    canvas.drawPath(meat, Paint()..color = color);

    final bone = Paint()
      ..color = color
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(14.8, 9.3), const Offset(20.2, 4.1), bone);
    canvas.drawCircle(const Offset(20.8, 3.5), 2.0, Paint()..color = color);
    canvas.drawCircle(const Offset(18.9, 5.2), 1.7, Paint()..color = color);

    final shine = Paint()..color = Colors.white.withValues(alpha: 0.55);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(8.3, 11.3), width: 3.1, height: 5.2),
      shine,
    );
  }

  @override
  bool shouldRepaint(covariant _ChickenDrumstickPainter oldDelegate) =>
      oldDelegate.color != color;
}
