import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_intro_composition.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
import '../../../core/widgets/noura_wrap_text.dart';

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return NouraIntroCompositionScaffold(
      backgroundAsset: NouraBackgroundAssets.getStarted,
      composition: NouraIntroComposition.getStarted,
      mascotAsset: NouraMascotAssets.thumbsUp,
      mascotLabel: 'NOURA giơ ngón tay cái khích lệ bạn',
      bubbleLabel: 'Mình sẵn sàng rồi!',
      card: NouraIntroContentCard(
        key: const Key('welcome-content-card'),
        child: ConstrainedBox(
          key: const Key('welcome-hero-content'),
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NouraWrapText(
                'Cùng bắt đầu nhé!',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              NouraWrapText(
                'Lập kế hoạch ăn uống theo mục tiêu của bạn.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: AppColors.of(context).textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.ml),
              NouraPrimaryButton(
                key: const Key('get-started'),
                label: 'Bắt đầu',
                onPressed: () =>
                    context.pushNamed(AppRoutes.onboardingNicknameName),
              ),
              const SizedBox(height: AppSpacing.sm),
              NouraOutlinedButton(
                key: const Key('welcome-sign-in'),
                label: 'Đăng nhập',
                onPressed: () => context.pushNamed(AppRoutes.signInName),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
