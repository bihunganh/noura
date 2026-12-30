import 'package:supabase_flutter/supabase_flutter.dart';

import '../../food_logging/domain/food_diary.dart';
import '../domain/nutrition_diary_read.dart';
import '../domain/nutrition_food.dart';

abstract interface class SavedMealSource {
  SavedMealWriter get mealWriter;
}

typedef MealEdit = ({FoodAmount grams, int? meal});

abstract interface class SavedMealWriter {
  Future<void> change(
    NutritionDiarySnapshot entry,
    MealEdit? edit,
    bool Function() current,
  );
}

class MealSourceChanged implements Exception {
  const MealSourceChanged();
}

class SupabaseMealWriter implements SavedMealWriter {
  SupabaseMealWriter(this.client);
  final SupabaseClient client;

  @override
  Future<void> change(
    NutritionDiarySnapshot entry,
    MealEdit? edit,
    bool Function() current,
  ) async {
    try {
      await _send(entry, edit, current);
    } on PostgrestException catch (error) {
      if (const {'PGRST116', 'P0002', 'PT409'}.contains(error.code)) {
        throw const MealSourceChanged();
      }
      rethrow;
    }
  }

  Future<void> _send(
    NutritionDiarySnapshot entry,
    MealEdit? edit,
    bool Function() current,
  ) async {
    final login = client.auth.currentSession;
    final version = entry.version;
    if (login == null ||
        login.user.id != entry.ownerId ||
        version == null ||
        version < 1 ||
        !current()) {
      throw StateError('Expired entry');
    }
    void guard() {
      if (!identical(login, client.auth.currentSession) || !current()) {
        throw StateError('Expired session');
      }
    }

    final params = <String, dynamic>{
      'p_food_log_entry_id': nutritionId(entry.id),
      'p_expected_version': version,
      'p_idempotency_key': nutritionUuid(),
    };
    if (edit != null) {
      // Update RPC rebuilds nutritional snapshots from today's food record.
      // Never silently resnapshot a changed recipe, food or portion.
      final row = await client
          .from('food_log_entries')
          .select(
            'id,version,diary_date,consumed_time,meal_kind,meal_number,quantity_grams::text,'
            'catalog_food_id,user_food_id,catalog_food_portion_id,user_food_portion_id,'
            'food_name_snapshot,brand_snapshot,source_kind_snapshot,source_reference_snapshot,'
            'source_version_snapshot,nutrition_estimated_snapshot,portion_label_snapshot,'
            'portion_grams_snapshot,portion_estimated_snapshot,calories_per_100g_snapshot,'
            'protein_per_100g_snapshot,carbohydrate_per_100g_snapshot,fat_per_100g_snapshot',
          )
          .eq('user_id', entry.ownerId)
          .eq('id', entry.id)
          .eq('version', version)
          .single();
      guard();
      final user = row['source_kind_snapshot'] == 'user';
      final prefix = user ? 'user' : 'catalog';
      final foodId = nutritionId(row['${prefix}_food_id']);
      final portionId = row['${prefix}_food_portion_id'];
      final oldMeal = entry.meal == NutritionDiaryMeal.snack
          ? null
          : entry.meal.index + 1;
      if (row['id'] != entry.id ||
          row['version'] != version ||
          row['diary_date'] != entry.date ||
          row['meal_number'] != oldMeal ||
          row['meal_kind'] != (oldMeal == null ? 'snack' : 'meal') ||
          row['source_kind_snapshot'] != prefix ||
          row['food_name_snapshot'] != entry.foodName ||
          FoodAmount.grams(row['quantity_grams'] as String).units !=
              entry.grams.units) {
        throw const MealSourceChanged();
      }
      const nutrients = [
        'calories_per_100g',
        'protein_per_100g',
        'carbohydrate_per_100g',
        'fat_per_100g',
      ];
      final request = client
          .from('${prefix}_foods')
          .select(
            'display_name,brand,${nutrients.join(',')},${user ? 'version,archived_at' : 'source_reference,source_version,nutrition_estimated'}',
          )
          .eq('id', foodId);
      final food = await (user ? request.eq('user_id', entry.ownerId) : request)
          .single();
      guard();
      if (food['archived_at'] != null ||
          food['display_name'] != entry.foodName ||
          food['brand'] != row['brand_snapshot'] ||
          row['source_reference_snapshot'] !=
              (user ? foodId : food['source_reference']) ||
          row['source_version_snapshot'] !=
              (user ? food['version'].toString() : food['source_version']) ||
          row['nutrition_estimated_snapshot'] !=
              (user ? false : food['nutrition_estimated']) ||
          nutrients.any(
            (k) => food[k] is! num || food[k] != row['${k}_snapshot'],
          )) {
        throw const MealSourceChanged();
      }
      if (portionId != null) {
        final request = client
            .from('${prefix}_food_portions')
            .select('label,gram_weight,is_estimated')
            .eq('id', nutritionId(portionId))
            .eq('${prefix}_food_id', foodId);
        final part =
            await (user ? request.eq('user_id', entry.ownerId) : request)
                .single();
        guard();
        if (part['label'] != row['portion_label_snapshot'] ||
            part['gram_weight'] != row['portion_grams_snapshot'] ||
            part['is_estimated'] != row['portion_estimated_snapshot']) {
          throw const MealSourceChanged();
        }
      }
      params.addAll({
        'p_catalog_food_id': user ? null : foodId,
        'p_user_food_id': user ? foodId : null,
        'p_catalog_food_portion_id': user ? null : portionId,
        'p_user_food_portion_id': user ? portionId : null,
        'p_quantity_grams': FoodAmount.grams(edit.grams.decimal).decimal,
        'p_diary_date': entry.date,
        'p_consumed_time': row['consumed_time'],
        'p_meal_kind': edit.meal == null ? 'snack' : 'meal',
        'p_meal_number': edit.meal,
      });
    }
    guard();
    final result = await client
        .rpc(
          edit == null
              ? 'delete_food_log_entry'
              : 'noura_update_food_log_entry_v2',
          params: params,
        )
        .retry(enabled: false)
        .setHeader('Authorization', 'Bearer ${login.accessToken}');
    // The row can be rebuilt by another write while the request is in flight.
    // A receipt still belongs to the original SDK session, not to that view.
    if (!identical(login, client.auth.currentSession)) {
      throw StateError('Expired session');
    }
    if (result is! List ||
        result.length != 1 ||
        result.single['resource_id'] != entry.id ||
        !(result.single as Map).containsKey('result_version') ||
        result.single['result_version'] !=
            (edit == null ? null : version + 1) ||
        result.single['replayed'] is! bool) {
      throw StateError('Unconfirmed change');
    }
  }
}
