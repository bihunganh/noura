import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

class NouraMetricItem {
  const NouraMetricItem({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;
}

class NouraMetricSummary extends StatelessWidget {
  const NouraMetricSummary({
    required this.first,
    required this.second,
    required this.third,
    super.key,
  });

  final NouraMetricItem first;
  final NouraMetricItem second;
  final NouraMetricItem third;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfacePrimary,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.divider),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(child: _Metric(item: first)),
            const VerticalDivider(),
            Expanded(child: _Metric(item: second)),
            const VerticalDivider(),
            Expanded(child: _Metric(item: third)),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.item});

  final NouraMetricItem item;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${item.label}: ${item.value}',
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: AppSizes.iconSmall,
              height: AppSizes.iconSmall,
              decoration: BoxDecoration(
                color: item.color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(item.label, style: Theme.of(context).textTheme.labelSmall),
            Text(item.value, style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
      ),
    );
  }
}
