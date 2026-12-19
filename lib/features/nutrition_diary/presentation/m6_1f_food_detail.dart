import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/vi_format.dart';
import '../../food_logging/domain/food_diary.dart';
import '../domain/meal_names.dart';
import '../domain/nutrition_food.dart';
import 'meal_picker.dart';

/// Compact single-line timing pill bar (Meal dropdown + Date picker).
class M61fTimingBar extends StatelessWidget {
  const M61fTimingBar({
    required this.meal,
    required this.date,
    required this.onMealChanged,
    required this.onPickDate,
    this.showMeal = true,
    this.showDate = true,
    super.key,
  });

  final bool showMeal;
  final bool showDate;
  final int meal;
  final String date;
  final ValueChanged<int> onMealChanged;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = visibleMealSlot(meal);

    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (showMeal)
          PopupMenuButton<int>(
            key: const Key('nutrition-log-meal'),
            tooltip: 'Chọn bữa ăn',
            initialValue: selected,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            onSelected: (value) {
              HapticFeedback.selectionClick();
              onMealChanged(value);
            },
            itemBuilder: (_) => [
              for (final slot in visibleMealSlots)
                PopupMenuItem(
                  value: slot,
                  child: Row(
                    children: [
                      Icon(
                        mealIcon(slot),
                        size: 18,
                        color: selected == slot
                            ? AppColors.of(context).primary
                            : AppColors.of(context).textSecondary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          mealName(slot),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: selected == slot
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                      ),
                      if (selected == slot)
                        Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: AppColors.of(context).primary,
                        ),
                    ],
                  ),
                ),
            ],
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.of(context).surfaceSelected,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: AppSizes.touchTarget,
                  minHeight: AppSizes.touchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 2,
                    vertical: AppSpacing.xs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showDate) ...[
                        Icon(
                          mealIcon(meal),
                          size: 18,
                          color: AppColors.of(context).textPrimary,
                        ),
                        const SizedBox(width: AppSpacing.xs - 2),
                      ],
                      Flexible(
                        child: Text(
                          mealName(meal),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: AppColors.of(context).textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 18,
                        color: AppColors.of(context).textPrimary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (showDate)
          OutlinedButton.icon(
            key: const Key('nutrition-log-date'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(
                AppSizes.touchTarget,
                AppSizes.touchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + 2,
                vertical: AppSpacing.xs,
              ),
              backgroundColor: AppColors.of(context).surfacePrimary,
              side: BorderSide.none,
              shape: const StadiumBorder(),
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              onPickDate();
            },
            icon: Icon(
              Icons.calendar_month_outlined,
              size: 18,
              color: AppColors.of(context).primary,
            ),
            label: Text(
              viDay(date),
              style: theme.textTheme.labelLarge?.copyWith(
                color: AppColors.of(context).textPrimary,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

/// Share of energy from the three macros. Keep the source kcal independent.
List<double> macroFractions(double carbs, double protein, double fat) {
  final parts = [
    carbs * 4,
    protein * 4,
    fat * 9,
  ].map((v) => v.isFinite && v > 0 ? v : 0.0).toList();
  final total = parts.reduce((a, b) => a + b);
  return total == 0 ? parts : [for (final v in parts) v / total];
}

/// Distribute rounding remainders so the three displayed shares sum to 100.
List<int> macroPercentages(List<double> shares) {
  final result = shares.map((v) => (v * 100).floor()).toList();
  final left = 100 - result.reduce((a, b) => a + b);
  if (left == 100) return result;
  double remainder(int i) => shares[i] * 100 - result[i];
  final order = [0, 1, 2]..sort((a, b) => remainder(b).compareTo(remainder(a)));
  for (final i in order.take(left)) {
    result[i]++;
  }
  return result;
}

/// Three-color macro ring with live kcal center and safe zero handling.
class M61fMacroRing extends StatelessWidget {
  const M61fMacroRing({
    required this.kcalText,
    required this.carb,
    required this.protein,
    required this.fat,
    this.size = 104,
    super.key,
  });

  final String kcalText;
  final double carb;
  final double protein;
  final double fat;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _MacroRingPainter(
              carb: carb,
              protein: protein,
              fat: fat,
              palette: AppColors.of(context),
            ),
          ),
          Padding(
            // Keep the two-line label clear of the curved top and bottom.
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: size * .23),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: size - 28,
                child: Text(
                  kcalText,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.of(context).textPrimary,
                    fontSize: size >= 96 ? 20 : 15,
                    height: 1.14,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MacroRingPainter extends CustomPainter {
  const _MacroRingPainter({
    required this.carb,
    required this.protein,
    required this.fat,
    required this.palette,
  });

  final double carb;
  final double protein;
  final double fat;
  final NouraPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide >= 96 ? 11.0 : 8.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2 + 1);
    final trackPaint = Paint()
      ..color = palette.progressTrack
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, trackPaint);

    final parts = macroFractions(carb, protein, fat);
    final segments = [
      (parts[0], palette.metricCarbohydrate),
      (parts[1], palette.metricProtein),
      (parts[2], palette.metricFat),
    ];
    var startAngle = -math.pi / 2;
    for (final (fraction, color) in segments) {
      if (fraction <= 0) continue;
      final sweep = fraction * math.pi * 2;
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(arcRect, startAngle, sweep, false, paint);
      startAngle += fraction * math.pi * 2;
    }
  }

  @override
  bool shouldRepaint(covariant _MacroRingPainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.carb != carb ||
      oldDelegate.protein != protein ||
      oldDelegate.fat != fat;
}

/// Live nutrient summary. Source and preparation details stay collapsed.
class M61fNutritionCard extends StatefulWidget {
  const M61fNutritionCard({
    required this.nutrition,
    required this.summary,
    this.details,
    this.per100g,
    this.source,
    super.key,
  });

  final FoodNutrition nutrition;
  final String summary;
  final Widget? details;
  final FoodNutrition? per100g;
  final NutritionFoodSource? source;

  @override
  State<M61fNutritionCard> createState() => _M61fNutritionCardState();
}

class _M61fNutritionCardState extends State<M61fNutritionCard> {
  bool _showSource = false;

  double _toDouble(String key) =>
      double.tryParse(widget.nutrition.values[key]!.decimal) ?? 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    String fmt(String key) =>
        viNumber(widget.nutrition.values[key]!.display(1));
    final kcalText = '${fmt('kcal')} kcal';
    final carbVal = _toDouble('carb');
    final proteinVal = _toDouble('protein');
    final fatVal = _toDouble('fat');
    final hasInfo = widget.source != null || widget.per100g != null;
    final percentages = macroPercentages(
      macroFractions(carbVal, proteinVal, fatVal),
    );

    Widget macroRow(String label, String grams, Color color, int pct) => Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const SizedBox.square(dimension: 9),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.of(context).textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              '$grams g',
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.of(context).textPrimary,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(width: 5),
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(36),
          child: Text(
            '$pct%',
            textAlign: TextAlign.end,
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppColors.of(context).textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );

    final actionButtons = <Widget>[
      if (hasInfo)
        IconButton(
          key: const Key('nutrition-source-details'),
          tooltip: 'Thông tin dinh dưỡng',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(
            minWidth: AppSizes.touchTarget,
            minHeight: AppSizes.touchTarget,
          ),
          color: _showSource
              ? AppColors.of(context).primary
              : AppColors.of(context).textSecondary,
          icon: Icon(
            _showSource ? Icons.info_rounded : Icons.info_outline_rounded,
            size: 20,
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            setState(() => _showSource = !_showSource);
          },
        ),
    ];

    return Semantics(
      container: true,
      label: 'Xem trước dinh dưỡng',
      child: Material(
        color: AppColors.of(context).surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            hasInfo ? AppSpacing.xs : AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.summary,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.of(context).textSecondary,
                      ),
                    ),
                  ),
                  ...actionButtons,
                ],
              ),
              if (!hasInfo) const SizedBox(height: AppSpacing.sm),
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xs + 2),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final textScale =
                        MediaQuery.textScalerOf(context).scale(16) / 16;
                    final stacked =
                        constraints.maxWidth < 292 || textScale >= 1.2;
                    final ring = M61fMacroRing(
                      kcalText: kcalText,
                      carb: carbVal,
                      protein: proteinVal,
                      fat: fatVal,
                      size: stacked
                          ? 104 * textScale.clamp(1.0, 1.25)
                          : (constraints.maxWidth - 210).clamp(86.0, 110.0),
                    );
                    final macros = Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        macroRow(
                          'Tinh bột',
                          fmt('carb'),
                          AppColors.of(context).metricCarbohydrate,
                          percentages[0],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        macroRow(
                          'Đạm',
                          fmt('protein'),
                          AppColors.of(context).metricProtein,
                          percentages[1],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        macroRow(
                          'Chất béo',
                          fmt('fat'),
                          AppColors.of(context).metricFat,
                          percentages[2],
                        ),
                      ],
                    );
                    if (stacked) {
                      return Column(
                        children: [
                          Center(child: ring),
                          const SizedBox(height: AppSpacing.xs + 2),
                          macros,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        ring,
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: macros),
                      ],
                    );
                  },
                ),
              ),
              ?widget.details,
              if (hasInfo)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs + 2),
                  child: reduceMotion
                      ? (_showSource
                            ? _TuckedSourcePanel(
                                per100g: widget.per100g,
                                source: widget.source,
                              )
                            : const SizedBox.shrink())
                      : AnimatedSwitcher(
                          duration: AppDurations.micro,
                          switchInCurve: AppMotion.standardCurve,
                          switchOutCurve: AppMotion.standardCurve,
                          child: _showSource
                              ? _TuckedSourcePanel(
                                  key: const ValueKey('source-open'),
                                  per100g: widget.per100g,
                                  source: widget.source,
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey('source-closed'),
                                ),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TuckedSourcePanel extends StatelessWidget {
  const _TuckedSourcePanel({this.per100g, this.source, super.key});

  final FoodNutrition? per100g;
  final NutritionFoodSource? source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = switch (source?.type) {
      'usda_fdc' => 'USDA FoodData Central',
      'manufacturer_label' => 'Nhãn của nhà sản xuất',
      null => null,
      _ => 'Công thức NOURA',
    };
    final reference = source?.reference.replaceFirst(RegExp('^fdc:'), '');
    String? baseLine;
    if (per100g case final base?) {
      String f(String k) => viNumber(base.values[k]!.display(1));
      baseLine =
          'Trên 100 g · ${f('kcal')} kcal (Tinh bột ${f('carb')} g · Đạm ${f('protein')} g · Béo ${f('fat')} g)';
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.of(context).surfaceElevated,
          borderRadius: BorderRadius.circular(AppRadii.control - 2),
          border: Border.all(color: AppColors.of(context).divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (baseLine != null) ...[
                Text(
                  baseLine,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
              ],
              if (source case final src?) ...[
                Text(
                  '$label · Mã $reference',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppColors.of(context).textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Phiên bản · ${src.version}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
                Text(
                  'Mô tả gốc · ${src.preparation}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
                if (src.attribution case final attr?) ...[
                  const SizedBox(height: 4),
                  Text(
                    attr,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.of(context).textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
              ],
              Text(
                'Hình minh họa không thể hiện khẩu phần.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.of(context).textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
