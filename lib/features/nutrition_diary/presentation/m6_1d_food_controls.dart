import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

/// Accessible, high-contrast selectable pill that never relies on color alone.
class M61dSelectPill extends StatelessWidget {
  const M61dSelectPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final enabled = onTap != null;
    final foreground = !enabled
        ? AppColors.of(context).textDisabled
        : selected
        ? AppColors.of(context).onPrimary
        : AppColors.of(context).textPrimary;
    final iconColor = !enabled
        ? AppColors.of(context).textDisabled
        : selected
        ? AppColors.of(context).onPrimary
        : AppColors.of(context).secondary;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : AppDurations.micro,
        curve: AppMotion.standardCurve,
        decoration: BoxDecoration(
          color: !enabled
              ? AppColors.of(context).surfaceInteractive
              : selected
              ? AppColors.of(context).primary
              : AppColors.of(context).surfacePrimary,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(
            color: !enabled
                ? AppColors.of(context).divider
                : selected
                ? AppColors.of(context).primary
                : AppColors.of(context).divider,
            width: selected ? 1.5 : 1,
          ),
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
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: iconColor),
                      const SizedBox(width: AppSpacing.xs - 2),
                    ],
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
                        color: AppColors.of(context).onPrimary,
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

/// Compact pill badge with icon + label so meaning is never color-only.
class M61dEstimateBadge extends StatelessWidget {
  const M61dEstimateBadge({
    required this.label,
    this.icon = Icons.info_outline_rounded,
    this.backgroundColor,
    this.foregroundColor,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor ?? AppColors.of(context).paleMint,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs + 2,
          vertical: AppSpacing.xxs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: foregroundColor ?? AppColors.of(context).secondary,
            ),
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: foregroundColor ?? AppColors.of(context).secondary,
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
