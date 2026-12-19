import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import 'widgets/onboarding_guide.dart';
import 'widgets/onboarding_step_scaffold.dart';
import '../../../core/widgets/noura_wrap_text.dart';

class GoalPage extends ConsumerWidget {
  const GoalPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(onboardingControllerProvider);
    final controller = ref.read(onboardingControllerProvider.notifier);
    return OnboardingStepScaffold(
      step: 1,
      stepLabel: 'Mục tiêu',
      title: 'Bạn muốn đạt mục tiêu gì?',
      subtitle: 'Chọn điều quan trọng nhất với bạn lúc này.',
      actionLabel: 'Tiếp tục',
      mascotAsset:
          profile.nutritionFocus == NutritionFocus.muscleAndBodyComposition
          ? NouraMascotAssets.holdingDumbbell
          : NouraMascotAssets.pointingUp,
      mascotLabel: 'NOURA giúp bạn chọn mục tiêu dinh dưỡng',
      onAction: profile.hasValidGoal
          ? () => context.pushNamed(AppRoutes.bodyName)
          : null,
      children: [
        const OnboardingGuide(
          key: Key('goal-guide'),
          title: 'Tôi chưa biết nên chọn mục tiêu nào',
          children: [
            NouraWrapText(
              'Bạn muốn thấy con số trên cân thay đổi? Hãy chọn Giảm cân hoặc Tăng cân. Nếu muốn cân nặng ổn định, chọn Giữ cân.',
            ),
            SizedBox(height: AppSpacing.xs),
            NouraWrapText(
              'Bạn quan tâm đến vóc dáng hơn số cân? Chọn Giảm mỡ, Tăng cơ hoặc kết hợp cả hai. Bạn có thể quay lại đổi lựa chọn trước khi lưu.',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final goal in const [
          NutritionGoalSelection.weightManagement(WeightGoal.loseWeight),
          NutritionGoalSelection.bodyComposition(BodyCompositionGoal.loseFat),
          NutritionGoalSelection.weightManagement(WeightGoal.gainWeight),
          NutritionGoalSelection.bodyComposition(
            BodyCompositionGoal.buildMuscle,
          ),
          NutritionGoalSelection.weightManagement(WeightGoal.maintainWeight),
          NutritionGoalSelection.bodyComposition(
            BodyCompositionGoal.recomposition,
          ),
        ]) ...[
          if (goal.weightGoal case final weight?)
            OnboardingSelectionCard(
              key: Key('weight-goal-${weight.name}'),
              title: weight.label,
              description: weight.description,
              selected: profile.weightGoal == weight,
              onTap: () => controller.selectWeightGoal(weight),
              icon: switch (weight) {
                WeightGoal.loseWeight => Icons.south_east_rounded,
                WeightGoal.maintainWeight => Icons.balance_rounded,
                WeightGoal.gainWeight => Icons.north_east_rounded,
              },
            )
          else if (goal.bodyCompositionGoal case final body?)
            OnboardingSelectionCard(
              key: Key('body-goal-${body.name}'),
              title: body.label,
              description: body.description,
              selected: profile.bodyCompositionGoal == body,
              onTap: () => controller.selectBodyCompositionGoal(body),
              icon: switch (body) {
                BodyCompositionGoal.loseFat => Icons.trending_down_rounded,
                BodyCompositionGoal.buildMuscle => Icons.fitness_center_rounded,
                BodyCompositionGoal.recomposition => Icons.sync_rounded,
              },
            ),
          const SizedBox(height: AppSpacing.xs),
        ],
      ],
    );
  }
}
