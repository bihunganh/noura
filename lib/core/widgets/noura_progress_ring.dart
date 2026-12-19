import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

class NouraProgressRing extends StatefulWidget {
  const NouraProgressRing({
    required this.value,
    required this.label,
    this.valueLabel,
    this.color,
    this.trackColor,
    this.valueColor,
    this.labelColor,
    this.overTargetColor,
    this.semanticLabel,
    this.semanticValue,
    this.size = 120,
    this.linear = false,
    super.key,
  });

  final double value;
  final String label;
  final String? valueLabel;
  final Color? color;
  final Color? trackColor;
  final Color? valueColor;
  final Color? labelColor;
  final Color? overTargetColor;
  final String? semanticLabel;
  final String? semanticValue;
  final double size;
  final bool linear;

  @override
  State<NouraProgressRing> createState() => _NouraProgressRingState();
}

class _NouraProgressRingState extends State<NouraProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;

  late double _from;
  late double _to;

  double get _rawTarget =>
      widget.value.isFinite && widget.value > 0 ? widget.value : 0.0;

  double get _currentRaw =>
      math.max(0.0, _from + ((_to - _from) * _curved.value));

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppDurations.illustration,
      value: 1,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.standardCurve,
    );
    _from = _rawTarget;
    _to = _rawTarget;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _controller.isAnimating) {
      _from = _to;
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant NouraProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextTarget = _rawTarget;
    if ((nextTarget - _to).abs() < 0.0001) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _from = nextTarget;
      _to = nextTarget;
      _controller.value = 1;
      return;
    }
    _from = _currentRaw;
    _to = nextTarget;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final targetRaw = _rawTarget;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isOverTarget = targetRaw > 1.0001;
    final activeColor = isOverTarget
        ? (widget.overTargetColor ??
              (widget.color ?? AppColors.of(context).primary))
        : (widget.color ?? AppColors.of(context).primary);
    final resolvedSemanticLabel = widget.semanticLabel ?? widget.label;
    final resolvedSemanticValue =
        widget.semanticValue ??
        widget.valueLabel ??
        '${(targetRaw * 100).round()}%';
    final textTheme = Theme.of(context).textTheme;
    final compactRing = widget.size <= 96;
    final baseValueStyle = compactRing
        ? textTheme.titleLarge
        : textTheme.headlineSmall;
    final tabularValueStyle = baseValueStyle?.copyWith(
      color: widget.valueColor ?? baseValueStyle.color,
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final resolvedLabelStyle = textTheme.labelSmall?.copyWith(
      color: widget.labelColor ?? textTheme.labelSmall?.color,
      fontSize: compactRing ? 10.5 : 12,
      fontWeight: FontWeight.w600,
    );
    final hasVisibleLabel = widget.label.trim().isNotEmpty;

    if (widget.linear) {
      return Semantics(
        label: resolvedSemanticLabel,
        value: resolvedSemanticValue,
        excludeSemantics: true,
        child: Row(
          children: [
            Expanded(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _curved,
                  builder: (context, _) => LinearProgressIndicator(
                    value: (reduceMotion ? targetRaw : _currentRaw).clamp(0, 1),
                    minHeight: 12,
                    borderRadius: BorderRadius.circular(12),
                    color: activeColor,
                    backgroundColor:
                        widget.trackColor ??
                        AppColors.of(context).progressTrack,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              flex: 0,
              child: Text(
                resolvedSemanticValue,
                style: resolvedLabelStyle?.copyWith(
                  color: widget.valueColor,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (MediaQuery.textScalerOf(context).scale(1) > 1.15) {
      return Semantics(
        excludeSemantics: true,
        label: resolvedSemanticLabel,
        value: resolvedSemanticValue,
        child: AnimatedBuilder(
          animation: _curved,
          builder: (context, _) {
            final animatedRaw = reduceMotion ? targetRaw : _currentRaw;
            final displayValue =
                widget.valueLabel ?? '${(animatedRaw * 100).round()}%';
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  displayValue,
                  textAlign: TextAlign.center,
                  style: textTheme.headlineSmall?.copyWith(
                    color: widget.valueColor ?? textTheme.headlineSmall?.color,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (hasVisibleLabel)
                  Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(
                      color: widget.labelColor ?? textTheme.bodyMedium?.color,
                    ),
                  ),
                const SizedBox(height: AppSpacing.xs),
                RepaintBoundary(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    child: SizedBox(
                      height: 8,
                      child: CustomPaint(
                        painter: _LinearProgressBarPainter(
                          progress: animatedRaw.clamp(0.0, 1.0),
                          color: activeColor,
                          trackColor:
                              widget.trackColor ??
                              AppColors.of(context).progressTrack,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    }

    final strokeWidth = (widget.size * 0.085).clamp(6.5, 11.0);
    return Semantics(
      excludeSemantics: true,
      label: resolvedSemanticLabel,
      value: resolvedSemanticValue,
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: AnimatedBuilder(
            animation: _curved,
            builder: (context, labelChild) {
              final animatedRaw = reduceMotion ? targetRaw : _currentRaw;
              final displayValue =
                  widget.valueLabel ?? '${(animatedRaw * 100).round()}%';
              return Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _ProgressRingPainter(
                        progress: animatedRaw.clamp(0.0, 1.0),
                        overProgress: animatedRaw > 1.0
                            ? (animatedRaw - 1.0).clamp(0.0, 1.0)
                            : 0.0,
                        color: activeColor,
                        trackColor:
                            widget.trackColor ??
                            AppColors.of(context).progressTrack,
                        strokeWidth: strokeWidth,
                      ),
                    ),
                  ),
                  ExcludeSemantics(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: strokeWidth + (compactRing ? 6 : 8),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              displayValue,
                              maxLines: 1,
                              style: tabularValueStyle,
                            ),
                          ),
                          ?labelChild,
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
            child: hasVisibleLabel
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      style: resolvedLabelStyle,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter({
    required this.progress,
    required this.overProgress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
  });

  final double progress;
  final double overProgress;
  final Color color;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(0.0, (size.shortestSide - strokeWidth) / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0.001) return;

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final sweepAngle = clamped >= 0.999 ? math.pi * 2 : math.pi * 2 * clamped;
    canvas.drawArc(rect, -math.pi / 2, sweepAngle, false, arcPaint);

    if (overProgress > 0.001) {
      final innerRadius = math.max(0.0, radius - strokeWidth * 0.72);
      if (innerRadius > 4) {
        final overPaint = Paint()
          ..color = color.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.0, strokeWidth * 0.34)
          ..strokeCap = StrokeCap.round;
        final overSweep = overProgress >= 0.999
            ? math.pi * 2
            : math.pi * 2 * overProgress;
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: innerRadius),
          -math.pi / 2,
          overSweep,
          false,
          overPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) =>
      (oldDelegate.progress - progress).abs() > 0.0005 ||
      (oldDelegate.overProgress - overProgress).abs() > 0.0005 ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

class _LinearProgressBarPainter extends CustomPainter {
  const _LinearProgressBarPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(fullRect, radius),
      Paint()..color = trackColor,
    );
    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0.001) return;
    final activeWidth = math.max(size.height, size.width * clamped);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, math.min(size.width, activeWidth), size.height),
        radius,
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _LinearProgressBarPainter oldDelegate) =>
      (oldDelegate.progress - progress).abs() > 0.0005 ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}
