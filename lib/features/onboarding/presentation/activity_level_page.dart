import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_tokens.dart';
import '../application/onboarding_controller.dart';
import '../domain/onboarding_profile.dart';
import 'widgets/onboarding_guide.dart';
import 'widgets/onboarding_step_scaffold.dart';
import '../../../core/widgets/noura_wrap_text.dart';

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
      stepLabel: 'Vận động',
      title: 'Bạn vận động ở mức nào?',
      subtitle:
          'Chọn theo một tuần điển hình, tính cả công việc, đi lại và tập luyện.',
      actionLabel: 'Tính kế hoạch',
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
          ),
          if (level != ActivityLevel.values.last)
            const SizedBox(height: AppSpacing.xs),
        ],
        const SizedBox(height: AppSpacing.xs),
        const OnboardingGuide(
          key: Key('activity-guide'),
          title: 'Tôi tập đúng 3 ngày thì chọn mức nào?',
          children: [
            NouraWrapText(
              'Nếu bạn ngồi nhiều và chỉ đi bộ thư thả, chọn Vận động nhẹ. Nếu cả ba buổi đều tập ở mức vừa, như đạp xe đều đến khi thở nhanh hơn, chọn Vận động vừa.',
            ),
          ],
        ),
        if (needsResistanceFrequency) ...[
          const SizedBox(height: AppSpacing.lg),
          NouraWrapText(
            'Bạn tập sức mạnh mấy ngày mỗi tuần?',
            key: const Key('resistance-frequency-heading'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xs),
          NouraWrapText(
            'Ví dụ như tập tạ, chống đẩy hoặc tập với dây kháng lực.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final frequency in ResistanceTrainingFrequency.values) ...[
            OnboardingSelectionCard(
              key: Key('resistance-${frequency.name}'),
              title: frequency.label,
              selected: profile.resistanceTrainingFrequency == frequency,
              onTap: () =>
                  controller.selectResistanceTrainingFrequency(frequency),
              icon: Icons.fitness_center_rounded,
            ),
            if (frequency != ResistanceTrainingFrequency.values.last)
              const SizedBox(height: AppSpacing.xs),
          ],
        ],
      ],
    );
  }
}
