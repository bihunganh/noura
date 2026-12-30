import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/vi_format.dart';
import '../../../core/widgets/bounded_rows.dart';
import 'food_photo.dart';
import 'saved_meal_actions.dart';
import '../../food_logging/domain/food_diary.dart';
import '../domain/detailed_nutrients.dart';
import '../domain/nutrition_diary_read.dart';

/// Exact-match short display labels for known M6 starter USDA entries only.
/// Always preserves preparation state and never guesses unknown food names.
const Map<String, String> m61bKnownShortFoodNames = {
  'Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối':
      'Cơm gạo trắng nấu chín',
  'Ức gà bỏ da, không xương, sống': 'Ức gà bỏ da, sống',
  'Ức gà bỏ da, không xương, nướng chín': 'Ức gà bỏ da, nướng chín',
  'Trứng gà nguyên quả, luộc chín': 'Trứng gà luộc chín',
  'Chuối chín hoặc hơi chín, tươi': 'Chuối tươi',
  'Dầu ô liu dùng cho salad hoặc nấu ăn': 'Dầu ô liu',
};

/// Returns the short display label only on exact match with a known catalog
/// entry; otherwise returns the original name verbatim.
({String displayName, String? originalName}) m61bResolveFoodDisplayName(
  String rawName,
) {
  final short = m61bKnownShortFoodNames[rawName];
  if (short == null || short == rawName) {
    return (displayName: rawName, originalName: null);
  }
  return (displayName: short, originalName: rawName);
}

/// Sums meal entries with exact fixed-point [FoodNutrition] arithmetic
/// (never summing display-rounded strings).
FoodNutrition m61bSumMealNutrition(Iterable<NutritionDiarySnapshot> entries) {
  var total = FoodNutrition({for (final key in FoodNutrition.keys) key: '0'});
  for (final entry in entries) {
    total += entry.nutrition;
  }
  return total;
}

class M61bMealSection extends StatelessWidget {
  const M61bMealSection({
    required this.title,
    required this.icon,
    required this.entries,
    super.key,
  });

  final String title;
  final IconData icon;
  final List<NutritionDiarySnapshot> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final subtotal = m61bSumMealNutrition(entries);
    final subtotalKcal =
        '${viNumber(subtotal.values['kcal']!.display(1))} kcal';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.of(context).paleMint,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      icon,
                      size: 19,
                      color: AppColors.of(context).fitnessSuccess,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      title,
                      style: theme.titleLarge?.copyWith(fontSize: 18),
                    ),
                  ),
                ],
              ),
              Container(
                key: Key('meal-subtotal-$title'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.of(context).surfaceInteractive,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  border: Border.all(color: AppColors.of(context).divider),
                ),
                child: Text(
                  subtotalKcal,
                  style: theme.labelMedium?.copyWith(
                    color: AppColors.of(context).primary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
        Material(
          color: AppColors.of(context).surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: AppColors.of(context).divider),
          ),
          clipBehavior: Clip.antiAlias,
          child: boundedRows(
            context,
            List<int>.generate(entries.length, (i) => i),
            (i) => Column(
              children: [
                if (i > 0)
                  const Divider(
                    height: 1,
                    indent: 72,
                    endIndent: AppSpacing.md,
                  ),
                _MealEntryTile(key: ValueKey(entries[i].id), entry: entries[i]),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }
}

class _MealEntryTile extends StatefulWidget {
  const _MealEntryTile({super.key, required this.entry});

  final NutritionDiarySnapshot entry;

  @override
  State<_MealEntryTile> createState() => _MealEntryTileState();
}

class _MealEntryTileState extends State<_MealEntryTile> {
  bool _expanded = false;
  DetailedNutrient? _fiber;

  @override
  void didUpdateWidget(_MealEntryTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entry, widget.entry)) _fiber = null;
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_expanded) _fiber ??= DetailedNutrients.fiberForEntry(widget.entry);
    final fiber = _fiber;
    final resolved = m61bResolveFoodDisplayName(widget.entry.foodName);
    final gramsText = '${viNumber(widget.entry.grams.display(1))} g';
    final kcalText =
        '${viNumber(widget.entry.nutrition.values['kcal']!.display(1))} kcal';
    final proteinText = viNumber(
      widget.entry.nutrition.values['protein']!.display(1),
    );
    final carbText = viNumber(
      widget.entry.nutrition.values['carb']!.display(1),
    );
    final fatText = viNumber(widget.entry.nutrition.values['fat']!.display(1));
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    return Semantics(
      button: true,
      toggled: _expanded,
      hint: _expanded ? 'Thu gọn chi tiết món' : 'Xem chi tiết dinh dưỡng',
      child: InkWell(
        key: Key('diary-entry-${widget.entry.id}'),
        onTap: _toggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (!big) ...[
                    FoodPhoto(
                      widget.entry.foodName,
                      widget.entry.sourceReference,
                      size: 44,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          resolved.displayName,
                          style: theme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$gramsText · $kcalText',
                          style: theme.bodyMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: reduceMotion ? Duration.zero : AppDurations.micro,
                    curve: AppMotion.standardCurve,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: AppColors.of(context).textSecondary,
                    ),
                  ),
                ],
              ),
              AnimatedCrossFade(
                duration: reduceMotion ? Duration.zero : AppDurations.micro,
                sizeCurve: AppMotion.standardCurve,
                crossFadeState: _expanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                firstChild: const SizedBox.shrink(),
                secondChild: Padding(
                  padding: EdgeInsets.only(
                    top: AppSpacing.sm,
                    left: big ? 0 : 56,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (resolved.originalName != null) ...[
                        Text(
                          'Tên gốc: ${resolved.originalName}',
                          key: Key('diary-entry-original-${widget.entry.id}'),
                          style: theme.bodySmall?.copyWith(
                            color: AppColors.of(context).textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xxs,
                        children: [
                          _MacroPill(
                            label: 'Đạm $proteinText g',
                            color: AppColors.of(context).metricProtein,
                          ),
                          _MacroPill(
                            label: 'Tinh bột và đường $carbText g',
                            color: AppColors.of(context).metricCarbohydrate,
                          ),
                          _MacroPill(
                            label: 'Béo $fatText g',
                            color: AppColors.of(context).metricFat,
                          ),
                          if (fiber != null)
                            _MacroPill(
                              label: fiber.value == null
                                  ? 'Chất xơ chưa có số liệu'
                                  : 'Chất xơ ${fiber.display} g',
                              color: AppColors.of(context).textSecondary,
                            ),
                        ],
                      ),
                      if ((widget.entry.version ?? 0) > 0)
                        SavedMealActions(
                          key: ObjectKey(widget.entry),
                          entry: widget.entry,
                        ),
                    ],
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

class _MacroPill extends StatelessWidget {
  const _MacroPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
