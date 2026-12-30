import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_wrap_text.dart';

enum NouraMessageTone { information, success, warning, error }

class NouraInlineMessage extends StatelessWidget {
  const NouraInlineMessage({
    required this.message,
    this.tone = NouraMessageTone.information,
    super.key,
  });

  final String message;
  final NouraMessageTone tone;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (tone) {
      NouraMessageTone.information => (
        AppColors.of(context).information,
        Icons.info_outline_rounded,
      ),
      NouraMessageTone.success => (
        AppColors.of(context).fitnessSuccess,
        Icons.check_circle_outline_rounded,
      ),
      NouraMessageTone.warning => (
        AppColors.of(context).warning,
        Icons.warning_amber_rounded,
      ),
      NouraMessageTone.error => (
        AppColors.of(context).error,
        Icons.error_outline_rounded,
      ),
    };
    return Semantics(
      container: true,
      liveRegion: tone == NouraMessageTone.error,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: AppSizes.iconMedium),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: NouraWrapText(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.of(context).textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
