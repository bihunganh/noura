import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../application/progress_controller.dart';
import 'progress_metric_chart.dart';

enum ProgressSection {
  daily('Số đo', Icons.monitor_weight_outlined),
  comparison('So sánh', Icons.compare_arrows_rounded),
  photos('Ảnh', Icons.photo_outlined),
  phases('Giai đoạn', Icons.flag_outlined);

  const ProgressSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

class ProgressOverview extends StatelessWidget {
  const ProgressOverview({
    super.key,
    required this.state,
    required this.section,
    required this.onSelect,
    this.onReview,
  });

  final ProgressViewState state;
  final ProgressSection section;
  final ValueChanged<ProgressSection> onSelect;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final ready =
        state.phase == ProgressViewPhase.ready ||
        state.phase == ProgressViewPhase.empty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ProgressSectionTabs(section: section, onSelect: onSelect),
        if (ready &&
            section == ProgressSection.daily &&
            state.snapshot != null) ...[
          const SizedBox(height: AppSpacing.sm),
          ProgressMetricChart(
            key: ObjectKey(state.snapshot),
            metrics: state.snapshot!.metrics,
          ),
        ],
        if (onReview != null && section != ProgressSection.photos)
          TextButton.icon(
            onPressed: onReview,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, AppSizes.touchTarget),
            ),
            icon: const Icon(Icons.insights_rounded),
            label: const Text('Xem tổng kết giai đoạn'),
          ),
      ],
    );
  }
}

class _ProgressSectionTabs extends StatefulWidget {
  const _ProgressSectionTabs({required this.section, required this.onSelect});

  final ProgressSection section;
  final ValueChanged<ProgressSection> onSelect;

  @override
  State<_ProgressSectionTabs> createState() => _ProgressSectionTabsState();
}

class _ProgressSectionTabsState extends State<_ProgressSectionTabs>
    with SingleTickerProviderStateMixin {
  static const _outerRadius = 18.0;
  static const _pillRadius = 14.0;

  late final AnimationController _controller;
  late final CurvedAnimation _curved;

  late double _fromIndex;
  late double _toIndex;

  double get _currentIndex =>
      _fromIndex + ((_toIndex - _fromIndex) * _curved.value);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppDurations.selection,
      value: 1,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.emphasizedCurve,
    );
    final initial = widget.section.index.toDouble();
    _fromIndex = initial;
    _toIndex = initial;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _controller.isAnimating) {
      _fromIndex = _toIndex;
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant _ProgressSectionTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIndex = widget.section.index.toDouble();
    if ((nextIndex - _toIndex).abs() < 0.0001) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _fromIndex = nextIndex;
      _toIndex = nextIndex;
      _controller.value = 1;
      return;
    }
    _fromIndex = _currentIndex;
    _toIndex = nextIndex;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _select(ProgressSection item) {
    if (item != widget.section) {
      HapticFeedback.selectionClick();
    }
    widget.onSelect(item);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final textScaleLarge = MediaQuery.textScalerOf(context).scale(14) > 19;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_outerRadius),
        color: AppColors.of(context).surfacePrimary,
        border: Border.all(color: AppColors.of(context).divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxs),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stack = textScaleLarge || constraints.maxWidth < 272;
            if (stack) {
              return _buildStackedTabs();
            }
            return _buildHorizontalSlidingTabs(
              maxWidth: constraints.maxWidth,
              reduceMotion: reduceMotion,
            );
          },
        ),
      ),
    );
  }

  Widget _buildHorizontalSlidingTabs({
    required double maxWidth,
    required bool reduceMotion,
  }) {
    const sections = ProgressSection.values;
    final slotWidth = maxWidth / sections.length;

    Widget buildSlotContent(ProgressSection item, {required double pillIndex}) {
      final delta = pillIndex - item.index;
      final localStart = delta.clamp(0.0, 1.0);
      final localEnd = (delta + 1.0).clamp(0.0, 1.0);
      final fullyCovered = localStart <= 0.001 && localEnd >= 0.999;
      final completelyUncovered = localEnd <= 0.001 || localStart >= 0.999;

      final solidColor = fullyCovered
          ? AppColors.of(context).onPrimary
          : AppColors.of(context).primary;
      final content = Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.xs,
          horizontal: AppSpacing.xxs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(item.icon, size: AppSizes.iconMedium, color: solidColor),
            const SizedBox(height: AppSpacing.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                item.label,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: solidColor,
                ),
              ),
            ),
          ],
        ),
      );

      if (fullyCovered || completelyUncovered) {
        return content;
      }

      // Mid-slide pixel-exact color split at the sliding pill boundary:
      // keeps the contrasting foreground paired with the selected background.
      final colors = localStart <= 0.001
          ? [
              AppColors.of(context).onPrimary,
              AppColors.of(context).onPrimary,
              AppColors.of(context).primary,
              AppColors.of(context).primary,
            ]
          : [
              AppColors.of(context).primary,
              AppColors.of(context).primary,
              AppColors.of(context).onPrimary,
              AppColors.of(context).onPrimary,
            ];
      final cut = localStart <= 0.001 ? localEnd : localStart;
      final stops = <double>[0, cut, cut, 1];

      return ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) => LinearGradient(
          colors: colors,
          stops: stops,
        ).createShader(Rect.fromLTWH(0, 0, slotWidth, bounds.height)),
        child: content,
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _curved,
        builder: (context, _) {
          final index = reduceMotion
              ? widget.section.index.toDouble()
              : _currentIndex;
          final pillLeft = index * slotWidth;
          return Stack(
            children: [
              Positioned(
                key: const Key('progress-tab-active-pill'),
                left: pillLeft,
                top: 0,
                bottom: 0,
                width: slotWidth,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.of(context).primary,
                      borderRadius: BorderRadius.circular(_pillRadius),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.of(
                            context,
                          ).primary.withValues(alpha: 0.15),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in sections)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: widget.section == item,
                        label: item.label,
                        excludeSemantics: true,
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: Key('progress-tab-${item.name}'),
                            borderRadius: BorderRadius.circular(_pillRadius),
                            splashFactory: NoSplash.splashFactory,
                            focusColor: AppColors.of(
                              context,
                            ).focus.withValues(alpha: 0.14),
                            hoverColor: AppColors.of(
                              context,
                            ).surfaceInteractive.withValues(alpha: 0.55),
                            highlightColor: AppColors.of(
                              context,
                            ).primary.withValues(alpha: 0.06),
                            onTap: () => _select(item),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: AppSizes.touchTarget,
                              ),
                              child: buildSlotContent(item, pillIndex: index),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStackedTabs() {
    const sections = ProgressSection.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.xxs),
          _buildStackedItem(sections[i]),
        ],
      ],
    );
  }

  Widget _buildStackedItem(ProgressSection item) {
    final selected = widget.section == item;
    final foreground = selected
        ? AppColors.of(context).onPrimary
        : AppColors.of(context).primary;
    final background = selected
        ? AppColors.of(context).primary
        : Colors.transparent;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(_pillRadius),
        child: InkWell(
          key: Key('progress-tab-${item.name}'),
          borderRadius: BorderRadius.circular(_pillRadius),
          focusColor: AppColors.of(context).focus.withValues(alpha: 0.14),
          hoverColor: selected
              ? AppColors.of(context).primary
              : AppColors.of(context).surfaceInteractive,
          onTap: () => _select(item),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Icon(item.icon, size: AppSizes.iconMedium, color: foreground),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: foreground,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(
                      Icons.check_rounded,
                      size: AppSizes.iconMedium,
                      color: foreground,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
