import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_branded_page.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_mascot_stage.dart';
import '../../../../core/widgets/noura_progress_header.dart';
import '../../../../core/widgets/noura_scene_background.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../auth/domain/auth_models.dart';

class OnboardingStepScaffold extends ConsumerWidget {
  const OnboardingStepScaffold({
    required this.step,
    required this.stepLabel,
    required this.title,
    required this.subtitle,
    required this.children,
    required this.actionLabel,
    required this.onAction,
    this.onBack,
    this.actionIsLoading = false,
    this.mascotAsset = NouraMascotAssets.pointingUp,
    this.mascotLabel,
    this.mascotPlacement = NouraMascotPlacement.cardOverlap,
    this.mascotHeight = 184,
    this.compactMascotHeight = 112,
    this.mascotMaxWidth = 260,
    this.mascotAlignment,
    this.cardOverlap = 44,
    this.sceneVariant = NouraSceneVariant.onboarding,
    required this.backgroundAsset,
    super.key,
  });

  final int step;
  final String stepLabel;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final String actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onBack;
  final bool actionIsLoading;
  final String mascotAsset;
  final String? mascotLabel;
  final NouraMascotPlacement mascotPlacement;
  final double mascotHeight;
  final double compactMascotHeight;
  final double mascotMaxWidth;
  final Alignment? mascotAlignment;
  final double cardOverlap;
  final NouraSceneVariant sceneVariant;
  final String backgroundAsset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final canSignOut = auth.session.status == AuthStatus.signedInIncomplete;
    final blockGoalBack = step == 1 && canSignOut;
    return PopScope<void>(
      canPop: context.canPop() && !blockGoalBack,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              _handleBack(context, auth.session.status);
            }
          });
        }
      },
      child: NouraBrandedPage(
        header: NouraProgressHeader(
          step: step,
          totalSteps: 4,
          label: stepLabel,
          backEnabled: !blockGoalBack,
          onBack: () => _handleBack(context, auth.session.status),
          trailing: canSignOut
              ? TextButton(
                  key: const Key('incomplete-onboarding-sign-out'),
                  onPressed: auth.isSubmitting
                      ? null
                      : () => _confirmSignOut(context, ref),
                  child: const Text('Sign out'),
                )
              : null,
        ),
        mascotAsset: mascotAsset,
        mascotLabel: mascotLabel,
        mascotPlacement: mascotPlacement,
        mascotHeight: mascotHeight,
        compactMascotHeight: compactMascotHeight,
        mascotMaxWidth: mascotMaxWidth,
        mascotAlignment: mascotAlignment,
        sceneVariant: sceneVariant,
        backgroundAsset: backgroundAsset,
        cardOverlap: cardOverlap,
        cardKey: const Key('onboarding-content-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: AppSpacing.xs),
            Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.lg),
            ...children,
            const SizedBox(height: AppSpacing.xl),
            NouraPrimaryButton(
              label: actionLabel,
              onPressed: onAction,
              isLoading: actionIsLoading,
            ),
          ],
        ),
      ),
    );
  }

  void _handleBack(BuildContext context, AuthStatus status) {
    if (step == 1 && status == AuthStatus.signedInIncomplete) return;
    if (onBack != null) {
      onBack!();
      return;
    }
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go(_fallbackPath());
  }

  String _fallbackPath() => switch (step) {
    <= 1 => AppRoutes.onboardingNicknamePath,
    2 => AppRoutes.goalPath,
    3 => AppRoutes.bodyPath,
    _ => AppRoutes.activityPath,
  };

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your unsaved onboarding details will be cleared.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final success = await ref.read(authControllerProvider.notifier).signOut();
    if (context.mounted && success) {
      context.goNamed(AppRoutes.welcomeName);
    }
  }
}

class OnboardingSelectionCard extends StatelessWidget {
  const OnboardingSelectionCard({
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
    this.icon,
    this.iconColor,
    this.iconBackgroundColor,
    super.key,
  });

  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? iconColor;
  final Color? iconBackgroundColor;

  @override
  Widget build(BuildContext context) {
    final selectionDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppDurations.selection;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: title,
      hint: description,
      child: AnimatedScale(
        scale: selected ? 1 : 0.995,
        duration: selectionDuration,
        curve: AppMotion.standardCurve,
        child: AnimatedContainer(
          duration: selectionDuration,
          curve: AppMotion.standardCurve,
          decoration: BoxDecoration(
            color: selected
                ? AppColors.surfaceSelected
                : AppColors.surfacePrimary,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(
              color: selected ? AppColors.fitnessSuccess : AppColors.divider,
              width: selected ? 2 : 1,
            ),
            boxShadow: selected ? AppShadows.surface : null,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadii.card),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSizes.touchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      if (icon != null) ...[
                        AnimatedContainer(
                          duration: selectionDuration,
                          curve: AppMotion.standardCurve,
                          width: AppSizes.touchTarget,
                          height: AppSizes.touchTarget,
                          decoration: BoxDecoration(
                            color:
                                iconBackgroundColor ??
                                (selected
                                    ? AppColors.paleMint
                                    : AppColors.surfaceInteractive),
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                          ),
                          child: Icon(
                            icon,
                            color:
                                iconColor ??
                                (selected
                                    ? AppColors.fitnessSuccess
                                    : AppColors.textSecondary),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              description,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      AnimatedSwitcher(
                        duration: selectionDuration,
                        switchInCurve: AppMotion.standardCurve,
                        switchOutCurve: AppMotion.standardCurve,
                        child: Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          key: ValueKey(selected),
                          color: selected
                              ? AppColors.fitnessSuccess
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
