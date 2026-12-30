import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_wrap_text.dart';

/// Optional help stays next to the choice it explains.
class OnboardingGuide extends StatelessWidget {
  const OnboardingGuide({
    required this.title,
    required this.children,
    super.key,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      minTileHeight: AppSizes.touchTarget,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      shape: const Border(),
      collapsedShape: const Border(),
      title: NouraWrapText(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
      childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
      children: children,
    );
  }
}
