import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

enum NouraFeedbackTone { neutral, information, error }

class NouraEmptyState extends StatelessWidget {
  const NouraEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.tone = NouraFeedbackTone.neutral,
    this.isLoading = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final NouraFeedbackTone tone;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final color = switch (tone) {
      NouraFeedbackTone.neutral => AppColors.of(context).primary,
      NouraFeedbackTone.information => AppColors.of(context).information,
      NouraFeedbackTone.error => AppColors.of(context).error,
    };
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                  border: Border.all(color: color.withValues(alpha: 0.22)),
                ),
                child: isLoading
                    ? Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: CircularProgressIndicator(
                          color: color,
                          strokeWidth: 3,
                        ),
                      )
                    : Icon(icon, size: AppSizes.iconLarge, color: color),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (action != null) ...[
                const SizedBox(height: AppSpacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
