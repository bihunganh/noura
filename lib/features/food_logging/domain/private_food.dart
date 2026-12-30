import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../nutrition_diary/domain/nutrition_food.dart'
    show nutritionId, nutritionText;
import 'barcode_shortcut.dart';
import 'food_diary.dart';

/// One declaration from the label, not totals for the day's diary.
/// Keep the serving weight separate from a volume printed on the package.
class PrivateFood {
  PrivateFood({
    required this.name,
    required this.brand,
    required this.label,
    required this.grams,
    required this.values,
    this.code = '',
    this.id,
    this.version,
    this.otherNames = const [],
    this.byServing = true,
  }) {
    nutritionText(name, 120);
    if (brand.isNotEmpty) nutritionText(brand, 120);
    if (id != null) nutritionId(id);
    if ((id == null) != (version == null) ||
        (version ?? 1) < 1 ||
        (code.isNotEmpty && canonicalGtin(code) == null)) {
      throw const FormatException('Kiểm tra lại mã vạch và thông tin món.');
    }
    if (byServing || label.isNotEmpty) nutritionText(label, 80);
    final weight = FoodAmount.grams(grams);
    final unit = byServing ? weight.units : BigInt.from(1000000);
    for (final key in FoodNutrition.keys) {
      final value = values.values[key]!.units;
      if (value > unit * BigInt.from(key == 'kcal' ? 20 : 1)) {
        throw const FormatException(
          'Lượng dinh dưỡng vượt quá khẩu phần. Kiểm tra lại đơn vị trên nhãn.',
        );
      }
    }
    if (otherNames.length + (code.isEmpty ? 0 : 1) > 20) {
      throw const FormatException('Món đã có quá nhiều tên khác.');
    }
  }
  final String name, brand, label, grams, code;
  final FoodNutrition values;
  final String? id;
  final int? version;
  final bool byServing;
  final List<String> otherNames;

  Map<String, dynamic> parameters(String owner) {
    final names = [...otherNames, if (code.isNotEmpty) code]..sort();
    final args = <String, dynamic>{
      'p_user_food_id': id,
      'p_expected_version': version,
      'p_display_name': name,
      'p_brand': brand.isEmpty ? null : brand,
      'p_declaration_basis': byServing ? 'serving' : 'per_100g',
      'p_declared_calories': values.values['kcal']!.decimal,
      'p_declared_protein': values.values['protein']!.decimal,
      'p_declared_carbohydrate': values.values['carb']!.decimal,
      'p_declared_fat': values.values['fat']!.decimal,
      'p_declared_serving_label': byServing ? label : null,
      'p_declared_serving_grams': byServing
          ? FoodAmount.grams(grams).decimal
          : null,
      'p_default_portion_label': !byServing && label.isNotEmpty ? label : null,
      'p_default_portion_grams': !byServing && label.isNotEmpty
          ? FoodAmount.grams(grams).decimal
          : null,
      'p_aliases': names,
    };
    // Same owner, operation, content and base version keep the same key
    // across transport failures or restarts. Never issue an automatic retry.
    final h = sha256
        .convert(utf8.encode(jsonEncode(['m6-user-food-v1', owner, args])))
        .toString();
    args['p_idempotency_key'] =
        '${h.substring(0, 8)}-${h.substring(8, 12)}-8${h.substring(13, 16)}-a${h.substring(17, 20)}-${h.substring(20, 32)}';
    return args;
  }
}

typedef OwnedFood = ({String id, String name, String brand, FoodAmount kcal});

abstract interface class PrivateFoodPort {
  Future<List<OwnedFood>> listOwned(String owner);
  Future<PrivateFood> read(String owner, NutritionFoodSelection food);
  Future<String> save(String owner, PrivateFood value);
}

/// Only the signed-in owner's active definition is archived.
/// Previously logged meal snapshots are independent.
abstract interface class PrivateFoodArchivePort implements PrivateFoodPort {
  Future<void> archive(String owner, PrivateFood snapshot);
}

typedef NutritionFoodSelection = ({String id, String label, String grams});
