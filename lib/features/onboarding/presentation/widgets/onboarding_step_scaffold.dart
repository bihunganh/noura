import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_branded_page.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_progress_header.dart';
import '../../../auth/application/auth_controller.dart';
import '../../../auth/domain/auth_models.dart';
import '../../../../core/widgets/noura_wrap_text.dart';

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
    this.afterAction = const [],
    this.mascotAsset,
    this.mascotLabel,
    super.key,
  });

  final int step;
  final String stepLabel;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final String actionLabel;
  final List<Widget> afterAction;
  final VoidCallback? onAction;
  final VoidCallback? onBack;
  final bool actionIsLoading;
  final String? mascotAsset;
  final String? mascotLabel;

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
                  child: const NouraWrapText('Đăng xuất'),
                )
              : null,
        ),
        mascotAsset: mascotAsset,
        mascotLabel: mascotLabel,
        title: title,
        subtitle: subtitle,
        cardKey: const Key('onboarding-content-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...children,
            const SizedBox(height: AppSpacing.lg),
            NouraPrimaryButton(
              label: actionLabel,
              onPressed: onAction,
              isLoading: actionIsLoading,
            ),
            ...afterAction,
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
        title: const NouraWrapText('Đăng xuất?'),
        content: const NouraWrapText('Thông tin thiết lập chưa lưu sẽ bị xóa.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const NouraWrapText('Tiếp tục chỉnh sửa'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const NouraWrapText('Đăng xuất'),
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
    this.description,
    required this.selected,
    required this.onTap,
    this.icon,
    super.key,
  });

  final String title;
  final String? description;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: selected
            ? AppColors.of(context).primary
            : AppColors.of(context).divider,
        width: selected ? 2 : 1,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected
            ? AppColors.of(context).surfaceSelected
            : AppColors.of(context).surfacePrimary,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppDurations.selection,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  if (icon != null && !large) ...[
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: selected
                          ? AppColors.of(context).mint
                          : AppColors.of(context).surfaceInteractive,
                      child: Icon(
                        icon,
                        color: selected
                            ? AppColors.of(context).onAccent
                            : AppColors.of(context).primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NouraWrapText(title, style: type.titleMedium),
                        if (description != null) ...[
                          const SizedBox(height: 2),
                          NouraWrapText(description!, style: type.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected
                        ? AppColors.of(context).primary
                        : AppColors.of(context).borderStrong,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
