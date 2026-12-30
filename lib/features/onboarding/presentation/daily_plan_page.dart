import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/vi_format.dart';
import '../../../core/widgets/noura_metric_summary.dart';
import '../../../core/widgets/noura_inline_message.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import '../domain/fiber_target.dart';
import 'widgets/onboarding_guide.dart';
import 'widgets/onboarding_step_scaffold.dart';
import '../../../core/widgets/noura_wrap_text.dart';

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
      stepLabel: 'Kế hoạch',
      title: 'Kế hoạch hằng ngày',
      subtitle: '${goal.label} · Mức ước tính cho cả ngày',
      actionLabel: isSignedInIncomplete
          ? 'Lưu kế hoạch'
          : 'Tạo tài khoản và lưu kế hoạch',
      mascotAsset: NouraMascotAssets.holdingShaker,
      mascotLabel: 'NOURA giới thiệu kế hoạch dinh dưỡng hằng ngày',
      actionIsLoading: isSignedInIncomplete && auth.isSubmitting,
      onAction: auth.isSubmitting
          ? null
          : () => _complete(context, ref, auth.session.status),
      afterAction: [
        const SizedBox(height: AppSpacing.sm),
        NouraWrapText(
          'Sau khi lưu · Hôm nay → Ghi món ăn',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const Divider(height: 24),
        NouraWrapText(
          'Hiểu kế hoạch',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        OnboardingGuide(
          key: const Key('nutrient-guide'),
          title: 'Những con số này có nghĩa gì?',
          children: [
            const NouraWrapText(
              'kcal là đơn vị đo năng lượng. NOURA cộng năng lượng từ đồ ăn và thức uống bạn ghi trong ngày.',
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraWrapText(
              '${plan.proteinGrams} g chất đạm không đồng nghĩa với ${plan.proteinGrams} g thịt. Cá, trứng và đậu phụ cũng có đạm.',
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraWrapText(
              '${plan.carbohydrateGrams} g tinh bột và đường không đồng nghĩa với ${plan.carbohydrateGrams} g cơm. Khoai, bánh mì và trái cây cũng có nhóm chất này.',
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraWrapText(
              '${plan.fatGrams} g chất béo là tổng lượng chất béo từ các món, kể cả dầu ăn và các loại hạt.',
            ),
          ],
        ),
        const OnboardingGuide(
          key: Key('portion-guide'),
          title: 'Tôi không có cân thực phẩm thì sao?',
          children: [
            NouraWrapText(
              'Thử ghi một món quen thuộc trước. Nếu có bao bì, xem khối lượng ghi trên nhãn và ước lượng phần bạn đã ăn.',
            ),
            SizedBox(height: AppSpacing.xs),
            NouraWrapText(
              'Một bát cơm có thể đầy hoặc vơi. Nếu chưa biết số gam và món chưa có gợi ý khẩu phần, hãy kiểm tra lại lượng ăn trước khi lưu.',
            ),
          ],
        ),
        OnboardingGuide(
          key: const Key('calculation-guide'),
          title: 'NOURA tính thế nào?',
          children: [
            NouraWrapText(
              'Từ tuổi, chiều cao, cân nặng và cách tính bạn đã chọn, công thức Mifflin–St Jeor ước tính cơ thể dùng khoảng ${viInteger(plan.reeKcal.round())} kcal mỗi ngày khi nghỉ ngơi.',
            ),
            const SizedBox(height: AppSpacing.sm),
            NouraWrapText(
              'Khi tính cả vận động, mức duy trì cân nặng ước tính là ${viInteger(plan.tdeeKcal.round())} kcal mỗi ngày. NOURA điều chỉnh theo mục tiêu và làm tròn kết quả.',
            ),
            const SizedBox(height: AppSpacing.md),
            _SummaryRow(label: 'Mục tiêu', value: goal.label),
            const SizedBox(height: AppSpacing.sm),
            _SummaryRow(label: 'Vận động', value: profile.activityLevel!.label),
            if (profile.resistanceTrainingFrequency != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _SummaryRow(
                label: 'Tập sức mạnh',
                value: profile.resistanceTrainingFrequency!.label,
              ),
              const SizedBox(height: AppSpacing.xs),
              const NouraWrapText(
                'Số ngày tập sức mạnh chỉ để bạn theo dõi, không cộng thêm năng lượng.',
              ),
            ],
            if (profile.targetWeightKg != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _SummaryRow(
                label: 'Cân nặng mục tiêu',
                value: '${_formatNumber(profile.targetWeightKg!)} kg',
              ),
            ],
            if (goal.weightGoal != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _SummaryRow(
                label: 'Hướng thay đổi cân nặng',
                value: goal.weightGoal!.directionLabel,
              ),
            ],
          ],
        ),
      ],
      children: [
        if (isSignedInIncomplete && pageError != null) ...[
          NouraInlineMessage(
            key: const Key('onboarding-persistence-error'),
            message: pageError,
            tone: NouraMessageTone.error,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.of(context).hero,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NouraWrapText(
                'Năng lượng mỗi ngày',
                style: TextStyle(color: AppColors.of(context).onHero),
              ),
              const SizedBox(height: 4),
              NouraWrapText(
                '${viInteger(plan.calorieTarget)} kcal',
                style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: AppColors.of(context).lime,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        NouraMetricSummary(
          first: isBodyComposition
              ? NouraMetricItem(
                  label: 'Chất đạm',
                  value: '${plan.proteinGrams} g',
                  color: AppColors.of(context).metricProtein,
                  iconWidget: _ChickenDrumstickIcon(
                    color: AppColors.of(context).metricProtein,
                  ),
                )
              : NouraMetricItem(
                  label: 'Tinh bột và đường',
                  value: '${plan.carbohydrateGrams} g',
                  color: AppColors.of(context).metricCarbohydrate,
                  icon: Icons.bolt_rounded,
                ),
          second: isBodyComposition
              ? NouraMetricItem(
                  label: 'Tinh bột và đường',
                  value: '${plan.carbohydrateGrams} g',
                  color: AppColors.of(context).metricCarbohydrate,
                  icon: Icons.bolt_rounded,
                )
              : NouraMetricItem(
                  label: 'Chất đạm',
                  value: '${plan.proteinGrams} g',
                  color: AppColors.of(context).metricProtein,
                  iconWidget: _ChickenDrumstickIcon(
                    color: AppColors.of(context).metricProtein,
                  ),
                ),
          third: NouraMetricItem(
            label: 'Chất béo',
            value: '${plan.fatGrams} g',
            color: AppColors.of(context).metricFat,
            icon: Icons.water_drop_outlined,
          ),
          fourth: NouraMetricItem(
            label: 'Chất xơ',
            value: '${fiberTargetGrams(plan.calorieTarget)} g',
            color: AppColors.of(context).secondary,
            icon: Icons.eco_rounded,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        NouraWrapText(
          'Số gam là tổng lượng mỗi chất trong ngày.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (isBodyComposition) ...[
          const SizedBox(height: AppSpacing.md),
          NouraWrapText(
            goal.bodyCompositionGoal!.planExplanation,
            key: const Key('body-composition-plan-explanation'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        if (profile.resistanceTrainingFrequency ==
            ResistanceTrainingFrequency.notCurrently) ...[
          const SizedBox(height: AppSpacing.md),
          const NouraInlineMessage(
            message:
                'Kế hoạch này tập trung vào ăn uống. Tập sức mạnh đều đặn, chẳng hạn như chống đẩy, cũng giúp phát triển cơ.',
            key: Key('resistance-training-note'),
          ),
        ],
        if (plan.lowerBoundaryApplied) ...[
          const SizedBox(height: AppSpacing.md),
          const NouraInlineMessage(
            message:
                'NOURA đã nâng mức ước tính lên mức năng lượng tối thiểu của kế hoạch.',
            key: Key('lower-boundary-note'),
            tone: NouraMessageTone.warning,
          ),
        ],
        if (plan.proteinCapApplied) ...[
          const SizedBox(height: AppSpacing.md),
          const NouraInlineMessage(
            message:
                'Mục tiêu chất đạm được giới hạn ở 30% năng lượng mỗi ngày.',
            key: Key('protein-cap-note'),
            tone: NouraMessageTone.warning,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        NouraWrapText(
          'Dành cho người từ 18 tuổi. Không áp dụng khi mang thai hoặc cho con bú. '
          'Ước tính không thay thế tư vấn y tế. '
          'Hỏi chuyên gia nếu cần.',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        TextButton.icon(
          key: const Key('edit-details'),
          onPressed: () => context.pushNamed(AppRoutes.bodyName),
          icon: const Icon(Icons.edit_rounded),
          label: const NouraWrapText('Sửa chỉ số cơ thể'),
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
    : value.toString().replaceAll('.', ',');

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    if (MediaQuery.sizeOf(context).width < 370 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NouraWrapText(label, style: theme.bodyMedium),
          NouraWrapText(value, style: theme.labelLarge),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: NouraWrapText(label, style: theme.bodyMedium)),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: NouraWrapText(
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
