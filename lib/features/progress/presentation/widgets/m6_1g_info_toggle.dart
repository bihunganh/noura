import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';

/// Compact info button (`48dp` target) that reveals technical or theoretical
/// details on demand without triggering RenderAnimatedSize layout mutations.
class M61gInfoSection extends StatefulWidget {
  const M61gInfoSection({
    required this.toggleKey,
    required this.tooltip,
    required this.summary,
    required this.details,
    this.summaryKey,
    this.summaryStyle,
    this.summaryChild,
    super.key,
  });

  final Key toggleKey;
  final String tooltip;
  final String summary;
  final String details;
  final Key? summaryKey;
  final TextStyle? summaryStyle;
  final Widget? summaryChild;

  @override
  State<M61gInfoSection> createState() => _M61gInfoSectionState();
}

class _M61gInfoSectionState extends State<M61gInfoSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final detailCard = Padding(
      key: const ValueKey('m6-1g-info-open'),
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.of(context).surfaceElevated,
          borderRadius: BorderRadius.circular(AppRadii.control - 2),
          border: Border.all(color: AppColors.of(context).divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Text(
            widget.details,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.of(context).textSecondary,
              height: 1.4,
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child:
                  widget.summaryChild ??
                  Text(
                    widget.summary,
                    key: widget.summaryKey,
                    style:
                        widget.summaryStyle ??
                        theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.of(context).textSecondary,
                          height: 1.4,
                        ),
                  ),
            ),
            IconButton(
              key: widget.toggleKey,
              tooltip: widget.tooltip,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                minWidth: AppSizes.touchTarget,
                minHeight: AppSizes.touchTarget,
              ),
              color: _expanded
                  ? AppColors.of(context).secondary
                  : AppColors.of(context).textSecondary,
              icon: Icon(
                _expanded ? Icons.info_rounded : Icons.info_outline_rounded,
                size: 20,
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => _expanded = !_expanded);
              },
            ),
          ],
        ),
        if (reduceMotion) ...[
          if (_expanded) detailCard,
        ] else
          AnimatedSwitcher(
            duration: AppDurations.micro,
            switchInCurve: AppMotion.standardCurve,
            switchOutCurve: AppMotion.standardCurve,
            child: _expanded
                ? detailCard
                : const SizedBox.shrink(key: ValueKey('m6-1g-info-closed')),
          ),
      ],
    );
  }
}
