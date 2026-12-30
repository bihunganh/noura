import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';

/// Accessible, non-color-only selectable pill meeting 48 dp touch targets.
class M61eSelectPill extends StatelessWidget {
  const M61eSelectPill({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final enabled = onTap != null;
    final background = !enabled
        ? (selected
              ? AppColors.of(context).primary.withValues(alpha: 0.45)
              : AppColors.of(context).surfaceInteractive)
        : selected
        ? AppColors.of(context).primary
        : AppColors.of(context).surfacePrimary;
    final foreground = !enabled
        ? (selected
              ? AppColors.of(context).onPrimary
              : AppColors.of(context).textDisabled)
        : selected
        ? AppColors.of(context).onPrimary
        : AppColors.of(context).textPrimary;
    final border = !enabled
        ? AppColors.of(context).divider
        : selected
        ? AppColors.of(context).primary
        : AppColors.of(context).divider;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : AppDurations.micro,
        curve: AppMotion.standardCurve,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: border, width: selected ? 1.5 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: AppSizes.touchTarget,
                minHeight: AppSizes.touchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm + 2,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: foreground,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: AppSpacing.xxs + 2),
                      Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: enabled
                            ? AppColors.of(context).onPrimary
                            : AppColors.of(
                                context,
                              ).onPrimary.withValues(alpha: 0.85),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact pill badge with icon + label so status is never color-only.
class M61eStatusPill extends StatelessWidget {
  const M61eStatusPill({
    required this.label,
    required this.icon,
    required this.foregroundColor,
    required this.backgroundColor,
    this.borderColor,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color foregroundColor;
  final Color backgroundColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs + 2,
          vertical: AppSpacing.xxs + 1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: foregroundColor),
            const SizedBox(width: AppSpacing.xxs + 1),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: foregroundColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
