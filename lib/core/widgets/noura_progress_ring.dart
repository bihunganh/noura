import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class NouraProgressRing extends StatelessWidget {
  const NouraProgressRing({
    required this.value,
    required this.label,
    this.valueLabel,
    this.color = AppColors.primary,
    this.size = 120,
    super.key,
  });

  final double value;
  final String label;
  final String? valueLabel;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final normalizedValue = value.clamp(0.0, 1.0);
    final semanticValue = valueLabel ?? '${(normalizedValue * 100).round()}%';

    return Semantics(
      label: label,
      value: semanticValue,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.square(
              dimension: size,
              child: CircularProgressIndicator(
                value: normalizedValue,
                color: color,
                backgroundColor: AppColors.progressTrack,
                strokeWidth: 9,
                strokeCap: StrokeCap.round,
              ),
            ),
            ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    semanticValue,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(label, style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
