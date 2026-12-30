import '../../food_logging/domain/food_diary.dart';
import 'detailed_nutrients_data.dart';
import 'nutrition_diary_read.dart';
import 'nutrition_food.dart';

/// One measurement. Only records with a reported value contribute.
final class DetailedNutrient {
  DetailedNutrient._(
    this.id,
    this.group,
    this.label,
    this.unit,
    BigInt? amount,
    BigInt scale,
    this.knownCount,
    int total,
  ) : partial = knownCount > 0 && knownCount < total,
      value = amount == null ? null : amount / scale,
      display = _display(amount, scale);

  final int id;
  final String group;
  final String label;
  final String unit;
  final double? value;
  final String display;
  final int knownCount;
  final bool partial;

  static String _display(BigInt? amount, BigInt scale) {
    if (amount == null) return '—';
    if (amount == BigInt.zero) return '0';
    final thousand = BigInt.from(1000);
    if (amount * thousand < scale) return '<0,001';
    final rounded = (amount * thousand + (scale >> 1)) ~/ scale;
    final whole = rounded ~/ thousand;
    final fraction = (rounded % thousand)
        .toString()
        .padLeft(3, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return fraction.isEmpty ? whole.toString() : '$whole,$fraction';
  }
}

/// USDA supplements are keyed only by the saved reference and release.
/// Energy and macros always come from the user's actual serving or saved day.
final class DetailedNutrients {
  const DetailedNutrients._(this.rows, this.foodCount, this.matchedCount);

  final List<DetailedNutrient> rows;
  final int foodCount;
  final int matchedCount;

  factory DetailedNutrients.forFood(NutritionFood food, FoodAmount grams) {
    final source = food.source;
    return _calculate(food.per100g.forGrams(grams), [
      (
        source?.type == 'usda_fdc' ? source?.reference : null,
        source?.version,
        grams,
      ),
    ]);
  }

  factory DetailedNutrients.forRecipe(List<(NutritionFood, FoodAmount)> items) {
    final totals = items
        .map((row) => row.$1.per100g.forGrams(row.$2))
        .reduce((a, b) => a + b);
    return _calculate(
      totals,
      items.map((row) {
        final source = row.$1.source;
        return (
          source?.type == 'usda_fdc' ? source?.reference : null,
          source?.version,
          row.$2,
        );
      }),
    );
  }

  factory DetailedNutrients.forDay(NutritionDiaryDay day) => _calculate(
    day.totals,
    day.groups.values
        .expand((group) => group)
        .map((row) => (row.sourceReference, row.sourceVersion, row.grams)),
  );

  /// Same references, precision and coverage as the expanded breakdown,
  /// without computing the full micronutrient table on the home screen.
  static DetailedNutrient fiberForDay(NutritionDiaryDay day) => _calculate(
    day.totals,
    day.groups.values
        .expand((group) => group)
        .map((row) => (row.sourceReference, row.sourceVersion, row.grams)),
    fiberOnly: true,
  ).rows.single;

  static DetailedNutrient fiberForEntry(NutritionDiarySnapshot entry) =>
      _calculate(entry.nutrition, [
        (entry.sourceReference, entry.sourceVersion, entry.grams),
      ], fiberOnly: true).rows.single;

  static const _core = [
    ('kcal', 1008, 'Năng lượng', 'kcal'),
    ('carb', 1005, 'Bột đường', 'g'),
    ('protein', 1003, 'Chất đạm', 'g'),
    ('fat', 1004, 'Chất béo', 'g'),
  ];

  static DetailedNutrients _calculate(
    FoodNutrition totals,
    Iterable<(String?, String?, FoodAmount)> entries, {
    bool fiberOnly = false,
  }) {
    var count = 0;
    var matched = 0;
    final portions = <(String, String), (int, BigInt)>{};
    for (final (ref, version, grams) in entries) {
      count++;
      if (ref == null || version == null) continue;
      final key = (ref, version);
      if (!nutrientValues.containsKey(key)) continue;
      matched++;
      final (n, weight) = portions[key] ?? (0, BigInt.zero);
      portions[key] = (n + 1, weight + grams.units);
    }
    final rows = [
      if (!fiberOnly)
        for (final (key, id, label, unit) in _core)
          DetailedNutrient._(
            id,
            'Thành phần chính',
            label,
            unit,
            totals.values[key]!.units,
            BigInt.from(10000),
            count,
            count,
          ),
    ];
    // Thousandths per 100 g × ten-thousandths of a gram. Round the sum once.
    final scale = BigInt.from(1000 * 100 * 10000);
    final weights = [
      for (final entry in portions.entries)
        (nutrientValues[entry.key]!, entry.value.$1, entry.value.$2),
    ];
    for (final (index, field) in nutrientFields.indexed) {
      final (id, group, label, unit) = field;
      if (fiberOnly && id != 1079) continue;
      var known = 0;
      var sum = BigInt.zero;
      for (final (data, n, grams) in weights) {
        final per100 = data[index];
        if (per100 == null) continue;
        known += n;
        sum += BigInt.from(per100) * grams;
      }
      // Keep common missing fields explicit, omit unreported specialist data.
      if (known == 0 &&
          !const {
            1079,
            2000,
            1258,
            1253,
            1093,
            1092,
            1087,
            1089,
            1162,
            1114,
          }.contains(id)) {
        continue;
      }
      rows.add(
        DetailedNutrient._(
          id,
          group,
          label,
          unit,
          known > 0 ? sum : null,
          scale,
          known,
          count,
        ),
      );
    }
    return DetailedNutrients._(List.unmodifiable(rows), count, matched);
  }
}
