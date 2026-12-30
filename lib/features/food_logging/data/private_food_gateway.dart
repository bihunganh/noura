import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../nutrition_diary/domain/nutrition_food.dart'
    show nutritionId, nutritionText, nutritionUuid;
import '../domain/barcode_shortcut.dart';
import '../domain/food_diary.dart';
import '../domain/private_food.dart';

final privateFoodPortProvider = Provider<PrivateFoodPort?>((ref) => null);

final class PrivateFoodGateway implements PrivateFoodArchivePort {
  PrivateFoodGateway(this.client);
  final SupabaseClient client;
  Session _session(String owner) {
    final value = client.auth.currentSession;
    if (value == null || value.user.id != owner) {
      throw StateError('Phiên đã đổi.');
    }
    return value;
  }

  @override
  Future<List<OwnedFood>> listOwned(String owner) async {
    final session = _session(owner);
    final result = <OwnedFood>[];
    String? cursor;
    while (true) {
      final query = client
          .from('user_foods')
          .select('id,user_id,display_name,brand,calories_per_100g::text')
          .eq('user_id', owner)
          .isFilter('archived_at', null);
      final rows = await (cursor == null ? query : query.gt('id', cursor))
          .order('id', ascending: true)
          .limit(100)
          .setHeader('Authorization', 'Bearer ${session.accessToken}');
      if (!identical(_session(owner), session) || rows.length > 100) {
        throw StateError('Phiên đã đổi.');
      }
      for (final row in rows) {
        final id = nutritionId(row['id']);
        if (row['user_id'] != owner ||
            (cursor != null && id.compareTo(cursor) <= 0)) {
          throw StateError('Danh sách món đã thay đổi.');
        }
        cursor = id;
        result.add((
          id: id,
          name: nutritionText(row['display_name'], 160),
          brand: row['brand'] as String? ?? '',
          kcal: FoodAmount.parse(row['calories_per_100g'] as String),
        ));
      }
      if (rows.length < 100) break;
    }
    result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return List.unmodifiable(result);
  }

  @override
  Future<PrivateFood> read(String owner, NutritionFoodSelection food) async {
    final session = _session(owner);
    final row = await client
        .from('user_foods')
        .select(
          'id,user_id,display_name,brand,version,declaration_basis,declared_serving_label,declared_serving_grams::text,declared_calories::text,declared_protein::text,declared_carbohydrate::text,declared_fat::text,user_food_aliases(alias_text),user_food_portions(label,gram_weight::text,is_default,is_active)',
        )
        .eq('user_id', owner)
        .eq('id', nutritionId(food.id))
        .isFilter('archived_at', null)
        .setHeader('Authorization', 'Bearer ${session.accessToken}')
        .single();
    if (!identical(session, _session(owner)) ||
        row['user_id'] != owner ||
        row['id'] != food.id) {
      throw StateError('Phiên đã đổi.');
    }
    final aliases = (row['user_food_aliases'] as List)
        .map((item) => item['alias_text'] as String)
        .toList();
    final code =
        aliases.where((s) => canonicalGtin(s) != null).firstOrNull ?? '';
    if (code.isNotEmpty) aliases.remove(code);
    final portion = (row['user_food_portions'] as List)
        .where((p) => p['is_default'] == true && p['is_active'] == true)
        .singleOrNull;
    final serving = row['declaration_basis'] == 'serving';
    return PrivateFood(
      name: row['display_name'] as String,
      brand: row['brand'] as String? ?? '',
      label: serving
          ? row['declared_serving_label'] as String
          : portion?['label'] as String? ?? '',
      grams: serving
          ? row['declared_serving_grams'] as String
          : portion?['gram_weight'] as String? ?? '100',
      id: food.id,
      version: row['version'] as int,
      code: code,
      otherNames: aliases,
      byServing: serving,
      values: FoodNutrition({
        'kcal': row['declared_calories'] as String,
        'protein': row['declared_protein'] as String,
        'carb': row['declared_carbohydrate'] as String,
        'fat': row['declared_fat'] as String,
      }),
    );
  }

  @override
  Future<void> archive(String owner, PrivateFood snapshot) async {
    final session = _session(owner);
    final id = nutritionId(snapshot.id);
    final version = snapshot.version;
    if (version == null || version < 1) {
      throw StateError('Món không có phiên bản để xóa.');
    }
    final receipt = await client
        .rpc(
          'archive_user_food',
          params: {
            'p_user_food_id': id,
            'p_expected_version': version,
            'p_idempotency_key': nutritionUuid(),
          },
        )
        .setHeader('Authorization', 'Bearer ${session.accessToken}')
        .retry(enabled: false)
        .single();
    if (!identical(session, _session(owner)) ||
        receipt['resource_id'] != id ||
        receipt['result_version'] != version + 1 ||
        receipt['replayed'] is! bool) {
      throw StateError('Chưa xác minh được kết quả xóa.');
    }
  }

  @override
  Future<String> save(String owner, PrivateFood value) async {
    final session = _session(owner);
    final result = await client
        .rpc('save_user_food', params: value.parameters(owner))
        .setHeader('Authorization', 'Bearer ${session.accessToken}')
        .single();
    if (!identical(session, _session(owner)) ||
        result['replayed'] is! bool ||
        result['result_version'] is! int ||
        (result['result_version'] as int) < 1 ||
        (value.id != null && value.id != result['resource_id'])) {
      throw StateError('Chưa xác minh được kết quả lưu.');
    }
    final id = nutritionId(result['resource_id']);
    if (result['replayed'] == true) {
      // An earlier success can outlive an edit or archive. Only acknowledge
      // the receipt if this session still sees the same active version.
      final row = await client
          .from('user_foods')
          .select('id,user_id,version')
          .eq('user_id', owner)
          .eq('id', id)
          .isFilter('archived_at', null)
          .setHeader('Authorization', 'Bearer ${session.accessToken}')
          .maybeSingle();
      if (!identical(session, _session(owner)) ||
          row == null ||
          row['user_id'] != owner ||
          row['id'] != id ||
          row['version'] != result['result_version']) {
        throw StateError('Chưa xác minh được kết quả lưu.');
      }
    }
    return id;
  }
}
