import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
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
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.lg + bottomInset,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - AppSpacing.lg,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            SizedBox.square(
                              dimension: AppSizes.touchTarget,
                              child: IconButton(
                                key: const Key('onboarding-back'),
                                onPressed: blockGoalBack
                                    ? null
                                    : () => _handleBack(
                                        context,
                                        auth.session.status,
                                      ),
                                tooltip: 'Back',
                                icon: const Icon(Icons.arrow_back_rounded),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: _StepProgress(
                                step: step,
                                stepLabel: stepLabel,
                              ),
                            ),
                            if (canSignOut) ...[
                              const SizedBox(width: AppSpacing.sm),
                              TextButton(
                                key: const Key(
                                  'incomplete-onboarding-sign-out',
                                ),
                                onPressed: auth.isSubmitting
                                    ? null
                                    : () => _confirmSignOut(context, ref),
                                child: const Text('Sign out'),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          title,
                          style: Theme.of(context).textTheme.displaySmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        ...children,
                        const Spacer(),
                        const SizedBox(height: AppSpacing.lg),
                        NouraPrimaryButton(
                          label: actionLabel,
                          onPressed: onAction,
                          isLoading: actionIsLoading,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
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
    <= 1 => AppRoutes.welcomePath,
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

class _StepProgress extends StatelessWidget {
  const _StepProgress({required this.step, required this.stepLabel});

  final int step;
  final String stepLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$stepLabel, step $step of 4',
      value: '$step of 4',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$stepLabel  $step/4',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: LinearProgressIndicator(
                minHeight: AppSpacing.xxs,
                value: step / 4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OnboardingSelectionCard extends StatelessWidget {
  const OnboardingSelectionCard({
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
    this.icon,
    super.key,
  });

  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: title,
      hint: description,
      child: Material(
        color: selected
            ? AppColors.primary.withValues(alpha: 0.14)
            : AppColors.surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.divider,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: selected ? AppColors.primary : null),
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
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected
                        ? AppColors.primary
                        : AppColors.textSecondary,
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
