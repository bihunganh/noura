import 'dart:math';
import 'dart:convert';
import 'package:crypto/crypto.dart';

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
    this.assistant = false,
    this.namedMeal = false,
  }) {
    nutritionId(key);
    if (assistant && (kind != 'catalog' || portionId != null)) {
      throw const FormatException('Invalid assistant command.');
    }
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
        namedMeal: json['named_meal_v1'] == true,
        assistant: json.containsKey('assistant')
            ? json['assistant'] as bool
            : false,
        foodId: json['food_id'] as String,
        kind: json['kind'] as String,
        date: json['date'] as String,
        grams: FoodAmount.grams(json['grams'] as String),
        mealNumber: json['meal_number'] as int?,
        portionId: json['portion_id'] as String?,
        foodName: json['food_name'] as String?,
      );

  final String key;
  final bool assistant;
  // Local metadata. Never sent to the writer or included in a proof.
  final bool namedMeal;
  final String foodId;
  final String kind;
  final String date;
  final FoodAmount grams;
  final int? mealNumber;
  final String? portionId;
  final String? foodName;
  Map<String, Object?> toJson() => {
    'key': key,
    if (assistant) 'assistant': true,
    if (namedMeal) 'named_meal_v1': true,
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

/// This optional, device-local index stores only digests of confirmed row identities.
/// A missing index is never evidence that the original slot was breakfast.
abstract interface class MealLabelIndex {
  Future<void> markNamed(String hash);
  Future<Set<String>> matches(Set<String> hashes);
}

String mealDigest(String owner, String id, String date, int number) => sha256
    .convert(utf8.encode(jsonEncode(['meal-v1', owner, id, date, number])))
    .toString();

Future<void> rememberMeal(
  NutritionPendingStore store,
  String owner,
  NutritionLogCommand command,
  NutritionLogReceipt receipt,
) async {
  if (!command.namedMeal ||
      command.mealNumber == null ||
      receipt.version != 1 ||
      store is! MealLabelIndex) {
    return;
  }
  try {
    await (store as MealLabelIndex)
        .markNamed(
          mealDigest(owner, receipt.id, command.date, command.mealNumber!),
        )
        .timeout(const Duration(seconds: 2));
  } catch (_) {
    // A local label failure must never resubmit a confirmed write.
  }
}

abstract interface class RecipeStorage {
  Future<Map<String, String>> readRecipes(String owner);
  Future<void> writeRecipe(String owner, String id, String payload);
}

/// Local-only metadata. No snapshot on this shelf authorizes a diary write.
typedef ShelfItem = ({String identity, String name, bool favorite, int recent});
typedef RecipeCursor = ({
  String id,
  String payload,
  String day,
  int meal,
  int index,
});

abstract interface class FoodLibrary {
  Future<List<ShelfItem>> shelf(String owner);
  Future<void> favorite(String owner, NutritionFood food, bool enabled);
  Future<RecipeCursor?> cursor(String owner);
  Future<void> discard(String owner, RecipeCursor expected);
  Future<void> stage(
    String owner,
    NutritionLogCommand command,
    RecipeCursor step,
  );
  Future<void> finish(String owner, NutritionLogCommand command);
}

final class MemoryNutritionPendingStore
    implements
        NutritionPendingStore,
        MealLabelIndex,
        RecipeStorage,
        FoodLibrary {
  final _shelf = <String, Map<String, ShelfItem>>{};
  final _cursors = <String, RecipeCursor>{};
  final _flight = <String, (String, RecipeCursor)>{};
  int _sequence = 0;
  @override
  Future<List<ShelfItem>> shelf(String owner) async =>
      _shelf[owner]?.values.toList() ?? [];
  @override
  Future<void> favorite(String owner, NutritionFood food, bool enabled) async {
    final rows = _shelf[owner] ??= {};
    rows[food.identity] = (
      identity: food.identity,
      name: food.name,
      favorite: enabled,
      recent: rows[food.identity]?.recent ?? 0,
    );
  }

  @override
  Future<RecipeCursor?> cursor(String owner) async => _cursors[owner];
  @override
  Future<void> discard(String owner, RecipeCursor expected) async {
    if (_commands[owner] != null || _cursors[owner] != expected) {
      throw StateError('Changed');
    }
    _cursors.remove(owner);
  }

  @override
  Future<void> stage(
    String owner,
    NutritionLogCommand command,
    RecipeCursor step,
  ) async {
    if (_commands[owner] != null ||
        _cursors[owner] != (step.index == 0 ? null : step)) {
      throw StateError('Changed');
    }
    _commands[owner] = command;
    _flight[owner] = (command.key, step);
  }

  @override
  Future<void> finish(String owner, NutritionLogCommand command) async {
    if (_commands[owner]?.key != command.key) throw StateError('Changed');
    final pair = _flight[owner];
    if (pair != null && pair.$1 == command.key) {
      final s = pair.$2;
      _cursors[owner] = (
        id: s.id,
        payload: s.payload,
        day: s.day,
        meal: s.meal,
        index: s.index + 1,
      );
    }
    if (command.foodName case final name?) {
      final rows = _shelf[owner] ??= {};
      final key = '${command.kind}:${command.foodId}';
      rows[key] = (
        identity: key,
        name: name,
        favorite: rows[key]?.favorite ?? false,
        recent: ++_sequence,
      );
    }
    await remove(owner, command.key);
  }

  final _books = <String, Map<String, String>>{};
  @override
  Future<Map<String, String>> readRecipes(String owner) async =>
      Map.of(_books[owner] ?? const {});
  @override
  Future<void> writeRecipe(String owner, String id, String payload) async {
    (_books[owner] ??= {})[id] = payload;
  }

  final _labels = <String>{};
  @override
  Future<void> markNamed(String hash) async {
    _labels.add(hash);
  }

  @override
  Future<Set<String>> matches(Set<String> hashes) async =>
      hashes.intersection(_labels);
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
    _flight.remove(ownerId);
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
