import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

class NouraResponsiveFrame extends StatelessWidget {
  const NouraResponsiveFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth > AppSizes.mobileMaxWidth;
        // Only the desktop gutters expose canvas behind the opaque frame.
        return DecoratedBox(
          decoration: BoxDecoration(
            color: isDesktop ? AppColors.of(context).canvas : null,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: Container(
              key: const ValueKey('noura-responsive-frame'),
              width: constraints.maxWidth
                  .clamp(0, AppSizes.mobileMaxWidth)
                  .toDouble(),
              height: constraints.maxHeight,
              decoration: BoxDecoration(
                color: AppColors.of(context).background,
                boxShadow: isDesktop ? AppShadows.appFrame : null,
                border: isDesktop
                    ? Border.symmetric(
                        vertical: BorderSide(
                          color: AppColors.of(context).divider,
                        ),
                      )
                    : null,
              ),
              clipBehavior: Clip.hardEdge,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
