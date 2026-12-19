import 'dart:convert';

/// Decimal fixed at four places. Arithmetic never uses binary floating point.
final class FoodAmount {
  const FoodAmount._(this.units);

  factory FoodAmount.parse(String text) {
    if (text.length > 18 ||
        !RegExp(r'^(0|[1-9][0-9]*)(\.[0-9]{1,4})?$').hasMatch(text)) {
      throw const FormatException('Use a positive decimal, at most 4 places.');
    }
    final parts = text.split('.');
    return FoodAmount._(
      BigInt.parse(parts.first) * BigInt.from(10000) +
          BigInt.parse(parts.length == 1 ? '0' : parts[1].padRight(4, '0')),
    );
  }

  factory FoodAmount.grams(String text) {
    final amount = FoodAmount.parse(text);
    if (amount.units <= BigInt.zero ||
        amount.units > BigInt.from(5000 * 10000)) {
      throw const FormatException('Enter more than 0 and at most 5000 g.');
    }
    return amount;
  }

  final BigInt units;

  FoodAmount operator +(FoodAmount other) => FoodAmount._(units + other.units);

  /// PostgreSQL positive NUMERIC round(..., 4), once after the exact product.
  FoodAmount forGrams(FoodAmount grams) => FoodAmount._(
    (units * grams.units + BigInt.from(500000)) ~/ BigInt.from(1000000),
  );

  String get decimal {
    final digits = units.toString().padLeft(5, '0');
    return '${digits.substring(0, digits.length - 4)}.'
        '${digits.substring(digits.length - 4)}';
  }

  /// Display rounding only; the stored value remains the four-place decimal.
  String display(int places) {
    RangeError.checkValueInInterval(places, 0, 20, 'places');
    // Match positive NUMERIC half-up rounding without a binary conversion.
    final factor = BigInt.from(10).pow((4 - places).abs());
    final rounded = places >= 4
        ? units * factor
        : (units + (factor >> 1)) ~/ factor;
    if (places == 0) return rounded.toString();
    final digits = rounded.toString().padLeft(places + 1, '0');
    final split = digits.length - places;
    return '${digits.substring(0, split)}.${digits.substring(split)}';
  }
}

final class FoodNutrition {
  FoodNutrition(Map<String, String> values)
    : values = Map.unmodifiable({
        for (final key in keys) key: FoodAmount.parse(values[key]!),
      });

  FoodNutrition._(Map<String, FoodAmount> amounts)
    : values = Map.unmodifiable(amounts);

  static const keys = ['kcal', 'protein', 'carb', 'fat'];
  final Map<String, FoodAmount> values;

  FoodNutrition forGrams(FoodAmount grams) => FoodNutrition._({
    for (final key in keys) key: values[key]!.forGrams(grams),
  });

  FoodNutrition operator +(FoodNutrition other) => FoodNutrition._({
    for (final key in keys) key: values[key]! + other.values[key]!,
  });

  Map<String, String> toJson() => {
    for (final key in keys) key: values[key]!.decimal,
  };
}

/// Immutable catalog data copied into each log; not a current-catalog lookup.
final class FoodBasis {
  FoodBasis({
    required this.key,
    required this.name,
    required this.preparation,
    required this.itemVersion,
    required this.catalogVersion,
    required this.digest,
    required this.provenanceJson,
    required this.per100g,
  }) {
    if ([
      key,
      name,
      preparation,
      itemVersion,
      catalogVersion,
      digest,
    ].any((value) => value.isEmpty)) {
      throw const FormatException('Incomplete food identity.');
    }
    if (jsonDecode(provenanceJson) is! Map) {
      throw const FormatException('Missing provenance.');
    }
    for (final nutrient in FoodNutrition.keys) {
      final max = nutrient == 'kcal' ? 2000 : 100;
      if (per100g.values[nutrient]!.units > BigInt.from(max * 10000)) {
        throw const FormatException('Nutrient outside the source contract.');
      }
    }
  }

  factory FoodBasis.fromJson(Map<String, dynamic> value) => FoodBasis(
    key: value['key'] as String,
    name: value['name'] as String,
    preparation: value['preparation'] as String,
    itemVersion: value['item_version'] as String,
    catalogVersion: value['catalog_version'] as String,
    digest: value['digest'] as String,
    provenanceJson: value['provenance_json'] as String,
    per100g: FoodNutrition(Map<String, String>.from(value['per_100g'] as Map)),
  );

  final String key;
  final String name;
  final String preparation;
  final String itemVersion;
  final String catalogVersion;
  final String digest;
  final String provenanceJson;
  final FoodNutrition per100g;

  Map<String, Object> toJson() => {
    'key': key,
    'name': name,
    'preparation': preparation,
    'item_version': itemVersion,
    'catalog_version': catalogVersion,
    'digest': digest,
    'provenance_json': provenanceJson,
    'per_100g': per100g.toJson(),
  };
}

abstract interface class CatalogReader {
  Future<List<FoodBasis>> search(String query);
}

String diaryDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

void validateDiaryDate(String date, DateTime today, {String? existingDate}) {
  final parsed = DateTime.tryParse(date);
  if (parsed == null || diaryDate(parsed) != date) {
    throw const FormatException('Invalid diary date.');
  }
  if (date == existingDate) return;
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(parsed.year, parsed.month, parsed.day)).inDays;
  if (days < 0 || days > 365) {
    throw const FormatException('Choose today or the previous 365 dates.');
  }
}

const foodMeals = [
  'Meal 1',
  'Meal 2',
  'Meal 3',
  'Snack',
  'Meal 4',
  'Meal 5',
  'Meal 6',
  'Meal 7',
  'Meal 8',
];

final class DiaryEntry {
  DiaryEntry({
    required this.id,
    required this.ownerId,
    required this.food,
    required this.grams,
    required this.date,
    required this.meal,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
  }) : nutrition = food.per100g.forGrams(grams) {
    FoodAmount.grams(grams.decimal);
    if (!foodMeals.contains(meal) ||
        ownerId.isEmpty ||
        id.isEmpty ||
        version < 1) {
      throw const FormatException('Invalid diary entry.');
    }
    final parsed = DateTime.tryParse(date);
    if (parsed == null ||
        diaryDate(parsed) != date ||
        updatedAt.isBefore(createdAt)) {
      throw const FormatException('Invalid diary audit fields.');
    }
  }

  factory DiaryEntry.fromJson(Map<String, dynamic> value) {
    final entry = DiaryEntry(
      id: value['id'] as String,
      ownerId: value['owner_id'] as String,
      food: FoodBasis.fromJson(value['food'] as Map<String, dynamic>),
      grams: FoodAmount.grams(value['grams'] as String),
      date: value['date'] as String,
      meal: value['meal'] as String,
      createdAt: DateTime.parse(value['created_at'] as String),
      updatedAt: DateTime.parse(value['updated_at'] as String),
      version: value['version'] as int,
    );
    if (jsonEncode(entry.nutrition.toJson()) !=
        jsonEncode(value['nutrition'])) {
      throw const FormatException('Stored snapshot integrity failed.');
    }
    return entry;
  }

  final String id;
  final String ownerId;
  final FoodBasis food;
  final FoodAmount grams;
  final String date;
  final String meal;
  final FoodNutrition nutrition;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int version;

  DiaryEntry edit({
    required String grams,
    required String meal,
    required String date,
    required DateTime now,
  }) => DiaryEntry(
    id: id,
    ownerId: ownerId,
    food: food,
    grams: FoodAmount.grams(grams),
    date: date,
    meal: meal,
    createdAt: createdAt,
    updatedAt: now,
    version: version + 1,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'owner_id': ownerId,
    'food': food.toJson(),
    'grams': grams.decimal,
    'date': date,
    'meal': meal,
    'nutrition': nutrition.toJson(),
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'version': version,
  };
}

abstract interface class DiaryRepository {
  String get ownerId;
  Future<List<DiaryEntry>> list(String date);
  Future<void> add(DiaryEntry entry);
  Future<void> update(DiaryEntry entry, {required int expectedVersion});
  Future<void> delete(String id, {required int expectedVersion});
}
