import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

class NouraSurface extends StatelessWidget {
  const NouraSurface({
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onTap,
    this.semanticLabel,
    this.elevated = false,
    this.color,
    this.borderColor,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool elevated;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadii.card),
          boxShadow: elevated ? AppShadows.surface : null,
        ),
        child: Material(
          color: color ?? AppColors.of(context).surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.card),
            side: BorderSide(
              color: borderColor ?? AppColors.of(context).divider,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            focusColor: AppColors.of(context).primary.withValues(alpha: 0.12),
            hoverColor: AppColors.of(context).surfaceInteractive,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}
