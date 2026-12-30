import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_wrap_text.dart';

class NouraProgressHeader extends StatelessWidget {
  const NouraProgressHeader({
    required this.step,
    required this.totalSteps,
    required this.label,
    required this.onBack,
    this.trailing,
    this.backEnabled = true,
    super.key,
  });

  final int step;
  final int totalSteps;
  final String label;
  final VoidCallback? onBack;
  final Widget? trailing;
  final bool backEnabled;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.of(context).surfacePrimary.withAlpha(217),
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(
          dimension: AppSizes.touchTarget,
          child: IconButton(
            key: const Key('onboarding-back'),
            onPressed: backEnabled ? onBack : null,
            tooltip: 'Quay lại',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
      ),
      const SizedBox(width: AppSpacing.sm),
      Expanded(
        child: Semantics(
          label: '$label, bước $step trên $totalSteps',
          value: '$step trên $totalSteps',
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NouraWrapText(
                  '$label  $step/$totalSteps',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                _AnimatedStepProgress(step: step, totalSteps: totalSteps),
              ],
            ),
          ),
        ),
      ),
      if (trailing != null) ...[
        const SizedBox(width: AppSpacing.sm),
        trailing!,
      ],
    ],
  );
}

class _AnimatedStepProgress extends StatelessWidget {
  const _AnimatedStepProgress({required this.step, required this.totalSteps});

  final int step;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final target = step / totalSteps;
    final begin = ((step - 1).clamp(0, totalSteps)) / totalSteps;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: TweenAnimationBuilder<double>(
        key: ValueKey('onboarding-progress-$step'),
        tween: Tween(begin: reduceMotion ? target : begin, end: target),
        duration: reduceMotion ? Duration.zero : AppDurations.screen,
        curve: AppMotion.emphasizedCurve,
        builder: (context, value, child) => LinearProgressIndicator(
          key: const Key('onboarding-progress-indicator'),
          minHeight: 6,
          value: value,
          color: AppColors.of(context).fitnessSuccess,
        ),
      ),
    );
  }
}
