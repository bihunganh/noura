import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class NouraMetricItem {
  const NouraMetricItem({
    required this.label,
    required this.value,
    required this.color,
    this.icon,
    this.iconWidget,
  });

  final String label;
  final String value;
  final Color color;
  final IconData? icon;
  final Widget? iconWidget;
}

class NouraMetricSummary extends StatelessWidget {
  const NouraMetricSummary({
    required this.first,
    required this.second,
    required this.third,
    this.fourth,
    super.key,
  });

  final NouraMetricItem first;
  final NouraMetricItem second;
  final NouraMetricItem third;
  final NouraMetricItem? fourth;

  @override
  Widget build(BuildContext context) {
    final stack =
        MediaQuery.sizeOf(context).width < 540 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.05;
    final metrics = [first, second, third, ?fourth];
    return stack
        ? Column(
            children: [
              for (final item in metrics) ...[
                _MetricBox(item: item, horizontal: true),
                if (item != metrics.last) const SizedBox(height: AppSpacing.xs),
              ],
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in metrics) ...[
                Expanded(child: _MetricBox(item: item)),
                if (item != metrics.last) const SizedBox(width: AppSpacing.xs),
              ],
            ],
          );
  }
}

class _MetricBox extends StatelessWidget {
  const _MetricBox({required this.item, this.horizontal = false});

  final NouraMetricItem item;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      excludeSemantics: true,
      label: '${item.label}: ${item.value}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: item.color.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(AppRadii.card),
          border: Border.all(color: item.color.withValues(alpha: 0.28)),
        ),
        child: Padding(
          padding: horizontal
              ? const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                )
              : const EdgeInsets.all(AppSpacing.md),
          child: horizontal
              ? Row(
                  children: [
                    _MetricIcon(
                      color: item.color,
                      icon: item.icon,
                      iconWidget: item.iconWidget,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.xs,
                        children: [
                          Text(
                            item.label,
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          Text(
                            item.value,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MetricIcon(
                      color: item.color,
                      icon: item.icon,
                      iconWidget: item.iconWidget,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          item.label,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        item.value,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _MetricIcon extends StatelessWidget {
  const _MetricIcon({required this.color, required this.icon, this.iconWidget});

  final Color color;
  final IconData? icon;
  final Widget? iconWidget;

  @override
  Widget build(BuildContext context) {
    if (icon == null && iconWidget == null) {
      return Container(
        width: AppSpacing.lg,
        height: AppSpacing.xxs,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
      );
    }
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
      child: iconWidget ?? Icon(icon, color: color, size: AppSizes.iconMedium),
    );
  }
}
