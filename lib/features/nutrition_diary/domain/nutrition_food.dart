import 'dart:math';
import 'dart:convert';

import '../../food_logging/domain/food_diary.dart';

String nutritionUuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String nutritionId(Object? value) {
  if (value is! String ||
      !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(value)) {
    throw const FormatException('Invalid resource identifier.');
  }
  return value;
}

String nutritionText(Object? value, int max) {
  if (value is! String || value.trim().isEmpty || value.runes.length > max) {
    throw const FormatException('Invalid text.');
  }
  return value;
}

final class NutritionFoodSource {
  NutritionFoodSource({
    required this.type,
    required this.reference,
    required this.version,
    required this.preparation,
    this.attribution,
  }) {
    if (!const {
      'usda_fdc',
      'noura_recipe',
      'manufacturer_label',
    }.contains(type)) {
      throw const FormatException('Invalid catalog provenance.');
    }
    nutritionText(reference, 240);
    nutritionText(version, 120);
    nutritionText(preparation, 120);
    if (attribution != null) nutritionText(attribution, 500);
    if (type == 'usda_fdc' && attribution == null) {
      throw const FormatException('Missing USDA attribution.');
    }
  }
  final String type;
  final String reference;
  final String version;
  final String preparation;
  final String? attribution;
}

final class NutritionFood {
  NutritionFood({
    required this.id,
    required this.kind,
    required this.name,
    required this.estimated,
    required this.per100g,
    this.portionId,
    this.portionLabel,
    this.portionGrams,
    this.portionEstimated = false,
    this.source,
  }) {
    nutritionId(id);
    nutritionText(name, 160);
    if (kind != 'catalog' && kind != 'user') {
      throw const FormatException('Invalid food source.');
    }
    if (kind == 'catalog' && source == null) {
      throw const FormatException('Missing catalog provenance.');
    }
    if (kind == 'user' && source != null) {
      throw const FormatException(
        'Private food cannot claim catalog provenance.',
      );
    }
    if (portionId != null) {
      nutritionId(portionId);
      nutritionText(portionLabel, 160);
      FoodAmount.grams(portionGrams!.decimal);
    } else if (portionLabel != null || portionGrams != null) {
      throw const FormatException('Incomplete portion.');
    }
    for (final key in FoodNutrition.keys) {
      final ceiling = key == 'kcal' ? 2000 : 100;
      if (per100g.values[key]!.units > BigInt.from(ceiling * 10000)) {
        throw const FormatException('Invalid food nutrition.');
      }
    }
  }

  final String id;
  final String kind;
  final String name;
  final bool estimated;
  final FoodNutrition per100g;
  final String? portionId;
  final String? portionLabel;
  final FoodAmount? portionGrams;
  final bool portionEstimated;
  final NutritionFoodSource? source;
  String get identity => '$kind:$id';
}

/// Frozen confirmed input. The same key/payload is used after an unknown result.
final class NutritionLogCommand {
  NutritionLogCommand({
    required this.key,
    required this.foodId,
    required this.kind,
    required this.date,
    required this.grams,
    required this.mealNumber,
    this.portionId,
    this.foodName,
  }) {
    nutritionId(key);
    nutritionId(foodId);
    if (foodName != null) nutritionText(foodName, 160);
    if (portionId != null) nutritionId(portionId);
    if (kind != 'catalog' && kind != 'user') {
      throw const FormatException('Invalid food source.');
    }
    FoodAmount.grams(grams.decimal);
    final parsed = DateTime.tryParse(date);
    if (parsed == null ||
        parsed.year < 1 ||
        diaryDate(parsed) != date ||
        (mealNumber != null && (mealNumber! < 1 || mealNumber! > 8))) {
      throw const FormatException('Invalid diary context.');
    }
  }

  factory NutritionLogCommand.fromJson(Map<String, dynamic> json) =>
      NutritionLogCommand(
        key: json['key'] as String,
        foodId: json['food_id'] as String,
        kind: json['kind'] as String,
        date: json['date'] as String,
        grams: FoodAmount.grams(json['grams'] as String),
        mealNumber: json['meal_number'] as int?,
        portionId: json['portion_id'] as String?,
        foodName: json['food_name'] as String?,
      );

  final String key;
  final String foodId;
  final String kind;
  final String date;
  final FoodAmount grams;
  final int? mealNumber;
  final String? portionId;
  final String? foodName;
  Map<String, Object?> toJson() => {
    'key': key,
    'food_id': foodId,
    'kind': kind,
    'date': date,
    'grams': grams.decimal,
    'meal_number': mealNumber,
    'portion_id': portionId,
    'food_name': foodName,
  };
}

final class NutritionLogReceipt {
  const NutritionLogReceipt(this.id, this.version, this.replayed);
  final String id;
  final int version;
  final bool replayed;
}

/// A known RPC rejection rolls back its transaction; network/parse failures do
/// not establish non-commit and must retain the frozen pending request.
final class NutritionLogRejected implements Exception {
  const NutritionLogRejected();
}

abstract interface class NutritionFoodGateway {
  Future<List<NutritionFood>> search({
    required String ownerId,
    required String query,
    required int offset,
  });
  Future<NutritionLogReceipt> log({
    required String ownerId,
    required NutritionLogCommand command,
  });
}

abstract interface class NutritionPendingStore {
  Future<NutritionLogCommand?> load(String ownerId);
  Future<void> save(String ownerId, NutritionLogCommand command);
  Future<void> remove(String ownerId, String key);
}

final class MemoryNutritionPendingStore implements NutritionPendingStore {
  final _commands = <String, NutritionLogCommand>{};
  @override
  Future<NutritionLogCommand?> load(String ownerId) async => _commands[ownerId];
  @override
  Future<void> save(String ownerId, NutritionLogCommand command) async {
    final existing = _commands[ownerId];
    if (existing != null &&
        jsonEncode(existing.toJson()) != jsonEncode(command.toJson())) {
      throw StateError('An unresolved food log already exists.');
    }
    _commands[ownerId] = command;
  }

  @override
  Future<void> remove(String ownerId, String key) async {
    if (_commands[ownerId]?.key == key) _commands.remove(ownerId);
  }
}

/// Production writes require a durable queue; never silently use memory on
/// a platform where pending requests would disappear on restart.
final class UnsupportedNutritionPendingStore implements NutritionPendingStore {
  @override
  Future<NutritionLogCommand?> load(String ownerId) async =>
      throw UnsupportedError('Durable nutrition writes require Android.');
  @override
  Future<void> save(String ownerId, NutritionLogCommand command) async =>
      throw UnsupportedError('Durable nutrition writes require Android.');
  @override
  Future<void> remove(String ownerId, String key) async =>
      throw UnsupportedError('Durable nutrition writes require Android.');
}
