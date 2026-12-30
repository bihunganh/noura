import '../../food_logging/domain/food_diary.dart';

/// Display order for the read model, including groups with no entries.
enum NutritionDiaryMeal {
  meal1('Bữa 1'),
  meal2('Bữa 2'),
  meal3('Bữa 3'),
  meal4('Bữa 4'),
  meal5('Bữa 5'),
  meal6('Bữa 6'),
  meal7('Bữa 7'),
  meal8('Bữa 8'),
  snack('Ăn phụ');

  const NutritionDiaryMeal(this.label);

  final String label;
}

/// Validates a calendar date independently of the diary write window.
void validateNutritionDiaryReadDate(String date) {
  final parsed = date.length == 10 ? DateTime.tryParse('${date}T00:00Z') : null;
  if (parsed == null || parsed.year < 1 || diaryDate(parsed) != date) {
    throw const FormatException('Invalid diary_date.');
  }
}

/// The read projection of a saved food log row and its stored nutrient totals.
final class NutritionDiarySnapshot {
  const NutritionDiarySnapshot._({
    required this.id,
    required this.ownerId,
    required this.version,
    required this.date,
    required this.meal,
    required this.grams,
    required this.foodName,
    required this.sourceReference,
    required this.sourceVersion,
    required this.nutrition,
  });

  factory NutritionDiarySnapshot.fromRow(Map<String, Object?> row) {
    final date = _readText(row, 'diary_date', 10);
    validateNutritionDiaryReadDate(date);

    final kind = row['meal_kind'];
    final number = row['meal_number'];
    final NutritionDiaryMeal meal;
    if (kind == 'meal' && number is int && number >= 1 && number <= 8) {
      meal = NutritionDiaryMeal.values[number - 1];
    } else if (kind == 'snack' &&
        row.containsKey('meal_number') &&
        number == null) {
      meal = NutritionDiaryMeal.snack;
    } else {
      throw const FormatException('Invalid meal_kind/meal_number pair.');
    }

    final ref = row['source_reference_snapshot'];
    final version = row['source_version_snapshot'];
    final isFdc =
        row['source_kind_snapshot'] == 'catalog' &&
        ref is String &&
        RegExp(r'^fdc:[0-9]+$').hasMatch(ref) &&
        version is String &&
        version.isNotEmpty;
    return NutritionDiarySnapshot._(
      sourceReference: isFdc ? ref : null,
      sourceVersion: isFdc ? version : null,
      id: _readText(row, 'id', 36),
      ownerId: _readText(row, 'user_id', 36),
      version: row['version'] is int ? row['version'] as int : null,
      date: date,
      meal: meal,
      grams: FoodAmount.grams(_readDecimal(row, 'quantity_grams', 4)),
      foodName: _readText(row, 'food_name_snapshot', 160),
      nutrition: FoodNutrition({
        'kcal': _readDecimal(row, 'calories_snapshot', 8),
        'carb': _readDecimal(row, 'carbohydrate_snapshot', 8),
        'protein': _readDecimal(row, 'protein_snapshot', 8),
        'fat': _readDecimal(row, 'fat_snapshot', 8),
      }),
    );
  }

  final String id;
  final String ownerId;
  final int? version;
  final String date;
  final NutritionDiaryMeal meal;
  final FoodAmount grams;
  final String foodName;

  /// Pinned FDC identity only. Older projections and private foods omit it.
  final String? sourceReference;
  final String? sourceVersion;
  final FoodNutrition nutrition;
}

String _readText(Map<String, Object?> row, String field, int maxLength) {
  final value = row[field];
  if (value is! String ||
      value.length > maxLength * 2 ||
      value.runes.length > maxLength ||
      value.trim().isEmpty) {
    throw FormatException('Invalid $field.');
  }
  return value;
}

final _decimalPattern = RegExp(r'(0|[1-9][0-9]*)(\.[0-9]{1,4})?');

String _readDecimal(Map<String, Object?> row, String field, int wholeDigits) {
  final value = row[field];
  final String text;
  if (value is String) {
    text = value;
  } else if (value is num && value.isFinite) {
    text = value.toString();
  } else {
    throw FormatException('Invalid $field.');
  }

  if (text.length <= wholeDigits + 5) {
    final match = _decimalPattern.matchAsPrefix(text);
    if (match != null &&
        match.end == text.length &&
        match.group(1)!.length <= wholeDigits) {
      return text;
    }
  }
  throw FormatException('Invalid $field.');
}

final class NutritionDiaryDay {
  const NutritionDiaryDay._(this.date, this.groups, this.totals);

  factory NutritionDiaryDay.fromSnapshots(
    String date,
    Iterable<NutritionDiarySnapshot> snapshots,
  ) {
    validateNutritionDiaryReadDate(date);
    final groups = {
      for (final meal in NutritionDiaryMeal.values)
        meal: <NutritionDiarySnapshot>[],
    };
    final zeros = {for (final key in FoodNutrition.keys) key: '0'};
    var totals = FoodNutrition(zeros);
    for (final snapshot in snapshots) {
      if (snapshot.date != date) {
        throw const FormatException('Diary entry has a different date.');
      }
      groups[snapshot.meal]!.add(snapshot);
      totals += snapshot.nutrition;
    }
    return NutritionDiaryDay._(
      date,
      Map.unmodifiable({
        for (final group in groups.entries)
          group.key: List<NutritionDiarySnapshot>.unmodifiable(group.value),
      }),
      totals,
    );
  }

  final String date;
  final Map<NutritionDiaryMeal, List<NutritionDiarySnapshot>> groups;
  final FoodNutrition totals;
}
