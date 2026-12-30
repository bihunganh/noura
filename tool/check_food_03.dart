import 'dart:convert';
import 'dart:io';

import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

// Emit only catalog keys and computed quantities, never account data.
void main() {
  final ids = <String>{};
  for (final part in ['01', '02', '03']) {
    final data =
        jsonDecode(
              File('data/food_catalog/m6/batch_$part.json').readAsStringSync(),
            )
            as Map;
    for (final row in [
      ...?data['retained'] as List?,
      ...data['additions'] as List,
    ]) {
      final key = row['catalog_key'] as String;
      if (!ids.add(key)) throw StateError(key);
      final food = NutritionFood(
        id: nutritionUuid(),
        kind: 'catalog',
        name: row['display_name'] as String,
        estimated: row['nutrition_estimated'] as bool,
        source: NutritionFoodSource(
          type: row['source_type'] as String,
          reference: row['source_reference'] as String,
          version: row['source_version'] as String,
          preparation: row['preparation_state'] as String,
          attribution: row['attribution_text'] as String,
        ),
        per100g: FoodNutrition({
          for (final pair in {
            'kcal': 'calories',
            'protein': 'protein',
            'carb': 'carbohydrate',
            'fat': 'fat',
          }.entries)
            pair.key: row['${pair.value}_per_100g'].toString(),
        }),
      );
      for (final quantity in ['0.0001', '50', '100', '123.4567', '5000']) {
        final cmd = NutritionLogCommand(
          key: nutritionUuid(),
          foodId: food.id,
          kind: food.kind,
          date: '2026-12-16',
          grams: FoodAmount.grams(quantity),
          mealNumber: 1,
          foodName: food.name,
          namedMeal: true,
        );
        final restored = NutritionLogCommand.fromJson(
          jsonDecode(jsonEncode(cmd.toJson())) as Map<String, dynamic>,
        );
        if (restored.foodId != food.id ||
            restored.grams.units != cmd.grams.units ||
            restored.mealNumber != 1 ||
            !restored.namedMeal ||
            restored.key != cmd.key) {
          throw StateError(key);
        }
        stdout.writeln(
          jsonEncode([
            key,
            quantity,
            food.per100g.forGrams(restored.grams).toJson(),
          ]),
        );
      }
    }
  }
  if (ids.length != 250) throw StateError('Count');
}
