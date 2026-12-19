import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/meal_names.dart';
import '../domain/nutrition_diary_read.dart';
import '../domain/nutrition_food.dart';
import 'nutrition_add_controller.dart';

extension MealDisplay on NutritionDiarySnapshot {
  int? get slot => meal == NutritionDiaryMeal.snack ? null : meal.index + 1;
  String get digest => mealDigest(ownerId, id, date, slot ?? 0);
  bool hasMealName(Set<String> labels) =>
      visibleMealSlot(slot) == 0 || labels.contains(digest);
  String title(Set<String> labels) =>
      storedMealName(slot, named: labels.contains(digest));
}

final mealLabelsProvider = FutureProvider.autoDispose
    .family<Set<String>, Iterable<NutritionDiarySnapshot>>(
      (ref, rows) =>
          readMealLabels(ref.watch(nutritionPendingStoreProvider), rows),
    );
Future<Set<String>> readMealLabels(
  NutritionPendingStore store,
  Iterable<NutritionDiarySnapshot> rows,
) async {
  if (store is! MealLabelIndex) return {};
  try {
    return await (store as MealLabelIndex).matches({
      for (final r in rows)
        if (r.slot != null) r.digest,
    });
  } catch (_) {
    return {};
  }
}

Map<String, List<NutritionDiarySnapshot>> mealSections(
  NutritionDiaryDay day,
  Set<String> labels,
) {
  final sections = <String, List<NutritionDiarySnapshot>>{};
  for (final meal in NutritionDiaryMeal.values) {
    for (final row in day.groups[meal]!) {
      (sections[row.title(labels)] ??= []).add(row);
    }
  }
  return sections;
}
