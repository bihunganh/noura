import 'dart:convert';

import '../../food_logging/domain/food_diary.dart';
import '../domain/nutrition_food.dart';

/// Ingredient snapshot. No synthetic catalog IDs or aggregate commands.
final class RecipeItem {
  RecipeItem(this.food, this.mass, {this.estimated = false}) {
    FoodAmount.grams(mass.decimal);
  }

  final NutritionFood food;
  final FoodAmount mass;
  final bool estimated;

  /// Recheck the actual result of a new search before a manual diary entry.
  bool matches(NutritionFood candidate) {
    final a = food.source, b = candidate.source;
    return candidate.identity == food.identity &&
        candidate.name == food.name &&
        candidate.estimated == food.estimated &&
        ((a == null && b == null) ||
            (a != null &&
                b != null &&
                a.reference == b.reference &&
                a.type == b.type &&
                a.preparation == b.preparation &&
                a.version == b.version &&
                a.attribution == b.attribution)) &&
        FoodNutrition.keys.every(
          (k) =>
              food.per100g.values[k]!.units ==
              candidate.per100g.values[k]!.units,
        );
  }

  // Round half up once to the supported mass, then apply the same calculation
  // as an individual diary row. Never send zero for tiny amounts.
  FoodAmount? perServing(int count, {int numerator = 1}) {
    if (count < 1 || numerator < 1) throw ArgumentError.value(count);
    final n = BigInt.from(count);
    final units = (mass.units * BigInt.from(numerator) + n ~/ BigInt.two) ~/ n;
    if (units == BigInt.zero || units > BigInt.from(50000000)) return null;
    final digits = units.toString().padLeft(5, '0');
    final point = digits.length - 4;
    return FoodAmount.grams(
      '${digits.substring(0, point)}.${digits.substring(point)}',
    );
  }
}

FoodNutrition? recipeNutrition(List<RecipeItem> items, int count) {
  FoodNutrition? total;
  for (final item in items) {
    final mass = item.perServing(count);
    if (mass == null) return null;
    final row = item.food.per100g.forGrams(mass);
    total = total == null ? row : total + row;
  }
  return total;
}

/// Private, editable template. Never stores a pending write or receipt.
final class SavedRecipe {
  SavedRecipe(this.id, this.name, this.servings, List<RecipeItem> rows)
    : items = List.unmodifiable(rows) {
    nutritionId(id);
    nutritionText(name, 100);
    if (servings < 1 ||
        servings > 99 ||
        items.isEmpty ||
        items.map((i) => i.food.identity).toSet().length != items.length ||
        recipeNutrition(items, servings) == null) {
      throw const FormatException('Invalid recipe');
    }
  }

  final String id, name;
  final int servings;
  final List<RecipeItem> items;

  // Freeze the requested portion separately from the editable template.
  // A resumed diary command uses the same rounded ingredient weights.
  SavedRecipe? portion(int halves) {
    if (halves < 1 || halves > servings * 2) return null;
    final rows = <RecipeItem>[];
    for (final item in items) {
      final amount = item.perServing(servings * 2, numerator: halves);
      if (amount == null) return null;
      rows.add(RecipeItem(item.food, amount, estimated: item.estimated));
    }
    return SavedRecipe(id, name, 1, rows);
  }

  String encode() => jsonEncode({
    'v': 1,
    'name': name,
    'servings': servings,
    'items': [
      for (final i in items)
        {
          'id': i.food.id,
          'kind': i.food.kind,
          'name': i.food.name,
          'estimated': i.food.estimated,
          'nutrition': i.food.per100g.toJson(),
          'mass': i.mass.decimal,
          'approx': i.estimated,
          if (i.food.source case final s?)
            'source': {
              'type': s.type,
              'ref': s.reference,
              'version': s.version,
              'prep': s.preparation,
              'attribution': s.attribution,
            },
        },
    ],
  });

  factory SavedRecipe.decode(String id, String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['v'] != 1) throw const FormatException('Unknown recipe');
    RecipeItem parse(Map<String, dynamic> row) {
      final src = row['source'] as Map<String, dynamic>?;
      return RecipeItem(
        NutritionFood(
          id: row['id'],
          kind: row['kind'],
          name: row['name'],
          estimated: row['estimated'],
          per100g: FoodNutrition(Map<String, String>.from(row['nutrition'])),
          source: src == null
              ? null
              : NutritionFoodSource(
                  type: src['type'],
                  reference: src['ref'],
                  version: src['version'],
                  preparation: src['prep'],
                  attribution: src['attribution'],
                ),
        ),
        FoodAmount.grams(row['mass']),
        estimated: row['approx'],
      );
    }

    return SavedRecipe(id, data['name'], data['servings'], [
      for (final row in data['items']) parse(row),
    ]);
  }
}
