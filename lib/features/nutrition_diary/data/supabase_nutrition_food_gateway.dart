import 'package:supabase_flutter/supabase_flutter.dart';

import '../../food_logging/domain/food_diary.dart';
import '../domain/nutrition_food.dart';

final class SupabaseNutritionFoodGateway implements NutritionFoodGateway {
  SupabaseNutritionFoodGateway(this._client);
  final SupabaseClient _client;

  Session _session(String owner) {
    final session = _client.auth.currentSession;
    if (session == null || session.user.id != owner) {
      throw StateError('Nutrition session changed.');
    }
    return session;
  }

  @override
  Future<List<NutritionFood>> search({
    required String ownerId,
    required String query,
    required int offset,
  }) async {
    if (query.runes.length > 120 || offset < 0 || offset > 500) {
      throw const FormatException('Invalid search input.');
    }
    final session = _session(ownerId);
    final rows = await _client
        .rpc(
          'search_foods',
          params: {'p_query': query, 'p_limit': 21, 'p_offset': offset},
        )
        .select(
          'source_kind,food_id,display_name,nutrition_estimated,'
          'calories_per_100g::text,carbohydrate_per_100g::text,'
          'protein_per_100g::text,fat_per_100g::text,default_portion_id,'
          'default_portion_label,default_portion_grams::text,default_portion_estimated',
        )
        .setHeader('Authorization', 'Bearer ${session.accessToken}');
    if (!identical(_session(ownerId), session) || rows.length > 21) {
      throw StateError('Nutrition search changed.');
    }
    final catalogIds = {
      for (final row in rows)
        if (row['source_kind'] == 'catalog') nutritionId(row['food_id']),
    };
    final catalog = <String, NutritionFoodSource>{};
    if (catalogIds.isNotEmpty) {
      final details = await _client
          .from('catalog_foods')
          .select(
            'id,source_type,source_reference,source_version,preparation_state,attribution_text',
          )
          .inFilter('id', catalogIds.toList())
          .setHeader('Authorization', 'Bearer ${session.accessToken}');
      if (!identical(_session(ownerId), session) ||
          details.length != catalogIds.length) {
        throw StateError('Catalog availability changed.');
      }
      for (final detail in details) {
        final id = nutritionId(detail['id']);
        if (!catalogIds.contains(id) || catalog.containsKey(id)) {
          throw const FormatException('Unexpected catalog provenance.');
        }
        catalog[id] = NutritionFoodSource(
          type: detail['source_type'] as String,
          reference: detail['source_reference'] as String,
          version: detail['source_version'] as String,
          preparation: detail['preparation_state'] as String,
          attribution: detail['attribution_text'] as String?,
        );
      }
    }
    final foods = <NutritionFood>[];
    final identities = <String>{};
    for (final row in rows) {
      String decimal(String key) {
        final value = row[key];
        if (value is! String) {
          throw const FormatException('Missing decimal text.');
        }
        return value;
      }

      final food = NutritionFood(
        id: nutritionId(row['food_id']),
        kind: row['source_kind'] as String,
        name: nutritionText(row['display_name'], 160),
        estimated: row['nutrition_estimated'] as bool,
        source: row['source_kind'] == 'catalog'
            ? catalog[row['food_id']]
            : null,
        per100g: FoodNutrition({
          'kcal': decimal('calories_per_100g'),
          'carb': decimal('carbohydrate_per_100g'),
          'protein': decimal('protein_per_100g'),
          'fat': decimal('fat_per_100g'),
        }),
        portionId: row['default_portion_id'] as String?,
        portionLabel: row['default_portion_label'] as String?,
        portionGrams: row['default_portion_grams'] == null
            ? null
            : FoodAmount.grams(decimal('default_portion_grams')),
        portionEstimated: row['default_portion_estimated'] as bool,
      );
      if (!identities.add(food.identity)) {
        throw const FormatException('Duplicate search result.');
      }
      foods.add(food);
    }
    return List.unmodifiable(foods);
  }

  @override
  Future<NutritionLogReceipt> log({
    required String ownerId,
    required NutritionLogCommand command,
  }) async {
    final session = _session(ownerId);
    // Never replay an AI pending command using the manual RPC.
    if (command.assistant) {
      throw StateError('Requires assistant reconciliation.');
    }
    final dynamic rows;
    try {
      rows = await _client
          .rpc(
            'log_food_entry',
            params: {
              'p_catalog_food_id': command.kind == 'catalog'
                  ? command.foodId
                  : null,
              'p_catalog_food_portion_id': command.kind == 'catalog'
                  ? command.portionId
                  : null,
              'p_user_food_id': command.kind == 'user' ? command.foodId : null,
              'p_user_food_portion_id': command.kind == 'user'
                  ? command.portionId
                  : null,
              'p_quantity_grams': command.grams.decimal,
              'p_diary_date': command.date,
              'p_meal_kind': command.mealNumber == null ? 'snack' : 'meal',
              'p_meal_number': command.mealNumber,
              'p_consumed_time': null,
              'p_idempotency_key': command.key,
            },
          )
          .retry(enabled: false)
          // Pin the caller to this request. SDK token lookup may await; a new
          // account must never execute the previous account's draft.
          .setHeader('Authorization', 'Bearer ${session.accessToken}');
    } on PostgrestException catch (error) {
      if (const {
        '22023',
        '28000',
        '42501',
        'P0002',
        'PT409',
        '23505',
      }.contains(error.code)) {
        throw const NutritionLogRejected();
      }
      rethrow;
    }
    if (!identical(_session(ownerId), session) ||
        rows is! List ||
        rows.length != 1) {
      throw StateError('Unverified nutrition receipt.');
    }
    final row = rows.single;
    final id = nutritionId(row['resource_id']);
    final version = row['result_version'];
    final replayed = row['replayed'];
    if (version is! int || version < 1 || replayed is! bool) {
      throw const FormatException('Invalid nutrition receipt.');
    }
    return NutritionLogReceipt(id, version, replayed);
  }
}
