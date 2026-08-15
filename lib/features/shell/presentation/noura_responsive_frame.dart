import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

class NouraResponsiveFrame extends StatelessWidget {
  const NouraResponsiveFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth > AppSizes.mobileMaxWidth;
          return Align(
            alignment: Alignment.topCenter,
            child: Container(
              key: const ValueKey('noura-responsive-frame'),
              width: constraints.maxWidth
                  .clamp(0, AppSizes.mobileMaxWidth)
                  .toDouble(),
              height: constraints.maxHeight,
              decoration: BoxDecoration(
                color: AppColors.background,
                boxShadow: isDesktop ? AppShadows.appFrame : null,
                border: isDesktop
                    ? const Border.symmetric(
                        vertical: BorderSide(color: AppColors.divider),
                      )
                    : null,
              ),
              clipBehavior: Clip.hardEdge,
              child: child,
            ),
          );
        },
      ),
    );
  }
}
