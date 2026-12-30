import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/domain/detailed_nutrients.dart';
import 'package:noura/features/nutrition_diary/domain/detailed_nutrients_data.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

import 'nutrition_diary_controller_test.dart' show day, diaryRow;

const sr = 'SR Legacy, April 2018';
const foundation = 'Foundation Foods, April 2026';
const egg = 'fdc:173424';
const chicken = 'fdc:2646170';

NutritionFood _food({String? ref = egg, String version = sr}) => NutritionFood(
  id: '10000000-0000-0000-0000-000000000000',
  kind: ref == null ? 'user' : 'catalog',
  name: 'Trứng gà nguyên quả, luộc chín',
  estimated: false,
  per100g: FoodNutrition({
    'kcal': '155',
    'protein': '12.6',
    'fat': '10.6',
    'carb': '1.12',
  }),
  source: ref == null
      ? null
      : NutritionFoodSource(
          type: 'usda_fdc',
          reference: ref,
          version: version,
          preparation: 'cooked',
          attribution: 'USDA',
        ),
);

NutritionDiarySnapshot _snapshot(
  String id,
  String grams, {
  String kind = 'catalog',
  String ref = egg,
  String version = sr,
  int? meal = 1,
}) => NutritionDiarySnapshot.fromRow({
  ...diaryRow(id: id),
  'meal_kind': meal == null ? 'snack' : 'meal',
  'meal_number': meal,
  'quantity_grams': grams,
  'source_kind_snapshot': kind,
  'source_reference_snapshot': ref,
  'source_version_snapshot': version,
});

extension on DetailedNutrients {
  DetailedNutrient find(int id) => rows.singleWhere((r) => r.id == id);
}

void main() {
  test(
    'all three batches match offline by exact USDA release and reference',
    () {
      final keys = <(String, String)>{};
      for (final batch in [1, 2, 3]) {
        final doc =
            jsonDecode(
                  File(
                    'data/food_catalog/m6/batch_0$batch.json',
                  ).readAsStringSync(),
                )
                as Map;
        for (final row in [
          ...?doc['retained'] as List?,
          ...doc['additions'] as List,
        ]) {
          final ref = row['source_reference'] as String;
          final version = row['source_version'] as String;
          keys.add((ref, version));
          final data = nutrientValues[(ref, version)]!;
          final food = NutritionFood(
            id: '10000000-0000-0000-0000-000000000000',
            name: row['display_name'] as String,
            kind: 'catalog',
            estimated: row['nutrition_estimated'] as bool,
            per100g: FoodNutrition({
              'kcal': row['calories_per_100g'].toString(),
              'carb': row['carbohydrate_per_100g'].toString(),
              'protein': row['protein_per_100g'].toString(),
              'fat': row['fat_per_100g'].toString(),
            }),
            source: NutritionFoodSource(
              type: row['source_type'] as String,
              reference: ref,
              version: version,
              preparation: row['preparation_state'] as String,
              attribution: row['attribution_text'] as String,
            ),
          );
          final result = DetailedNutrients.forFood(
            food,
            FoodAmount.grams('100'),
          );
          final measured = {
            for (final item in result.rows) item.id: item.value,
          };
          for (final (index, field) in nutrientFields.indexed) {
            final actual = measured[field.$1];
            final expected = data[index];
            if (actual != (expected == null ? null : expected / 1000)) {
              fail('Per 100 g mismatch for $ref, nutrient $field');
            }
          }
          expect(result.matchedCount, 1);
          expect(data.length, nutrientFields.length);
          expect(
            result.rows.where((r) => r.value != null).length,
            4 + data.whereType<int>().length,
          );
          expect(
            result.rows.map((r) => r.id).toSet().length,
            result.rows.length,
          );
          expect(result.rows.every((r) => !r.partial), isTrue);
        }
      }
      expect(keys.length, 250);
      expect(nutrientValues.keys.toSet(), keys);
      expect(nutrientFields.length, 199);
      expect(
        nutrientValues.values.expand((v) => v).whereType<int>().length,
        21916,
      );
    },
  );

  test(
    'portion scales minerals from 100 g and preserves NOURA macro rounding',
    () {
      final result = DetailedNutrients.forFood(
        _food(),
        FoodAmount.grams('62.5'),
      );
      expect(result.find(1003).value, 7.875);
      expect(result.find(1008).display, '96,875');
      expect(result.find(1087).display, '31,25');
      expect(result.find(1087).unit, 'mg');
      expect(result.find(1093).value, 77.5);
      expect(result.find(1079).display, '0');
      expect(result.find(1079).knownCount, 1);
      expect(result.find(1079).unit, 'g');
      expect(result.find(1103).unit, 'µg');
      expect(() => result.rows.clear(), throwsUnsupportedError);
    },
  );

  test(
    'same name, absent or different source version never fills unknown fields',
    () {
      for (final food in [
        _food(ref: null),
        _food(version: 'other'),
        _food(ref: 'fdc:1'),
      ]) {
        final result = DetailedNutrients.forFood(food, FoodAmount.grams('100'));
        expect(result.matchedCount, 0);
        expect(result.find(1008).value, 155);
        expect(result.find(1093).value, isNull);
        expect(result.find(1093).display, '—');
        expect(result.find(1093).partial, isFalse);
      }
      final private = _snapshot('1', '100', kind: 'user');
      final legacy = NutritionDiarySnapshot.fromRow(diaryRow(id: '2'));
      final malformed = _snapshot('3', '100', ref: 'fdc:173424x');
      for (final row in [private, legacy, malformed]) {
        expect(row.sourceReference, isNull);
        expect(row.sourceVersion, isNull);
      }
      final result = DetailedNutrients.forDay(
        NutritionDiaryDay.fromSnapshots(day, [private, legacy, malformed]),
      );
      expect(result.matchedCount, 0);
      expect(result.find(1087).knownCount, 0);
    },
  );

  test(
    'day uses saved macro totals, sums repeated items and tracks partial coverage',
    () {
      final diary = NutritionDiaryDay.fromSnapshots(day, [
        _snapshot('1', '50', meal: null),
        _snapshot('2', '25', meal: 8),
        _snapshot('3', '100', ref: chicken, version: foundation),
        _snapshot('4', '125', kind: 'user'),
        _snapshot('5', '125', version: 'unknown'),
      ]);
      final result = DetailedNutrients.forDay(diary);
      final fiber = DetailedNutrients.fiberForDay(diary);
      expect(fiber.display, result.find(1079).display);
      expect(fiber.knownCount, 2);
      expect(fiber.partial, isTrue);
      expect(result.foodCount, 5);
      expect(result.matchedCount, 3);
      expect(result.find(1008).value, 617);
      expect(result.find(1003).value, 22.5);
      expect(result.find(1003).partial, isFalse);
      expect(result.find(1093).display, '158,8');
      expect(result.find(1093).knownCount, 3);
      expect(result.find(1093).partial, isTrue);
      expect(result.find(1087).value, 41.44);
      expect(result.find(1079).knownCount, 2);
      expect(result.find(1079).partial, isTrue);
      expect(result.find(1079).display, '0');
    },
  );

  test('sub-milligram entries retain precision until after addition', () {
    final tiny = DetailedNutrients.forFood(_food(), FoodAmount.grams('0.0001'));
    expect(tiny.find(1087).display, '<0,001');
    final result = DetailedNutrients.forDay(
      NutritionDiaryDay.fromSnapshots(day, [
        for (var i = 0; i < 20; i++) _snapshot(i.toString(), '0.0001'),
      ]),
    );
    expect(result.find(1087).display, '0,001');
    expect(result.find(1087).knownCount, 20);
    expect(result.find(1087).partial, isFalse);
  });

  test('missing and measured zero remain distinct across USDA releases', () {
    final result = DetailedNutrients.forDay(
      NutritionDiaryDay.fromSnapshots(day, [
        _snapshot('1', '100', ref: chicken, version: foundation),
        _snapshot('2', '100', ref: 'fdc:328637', version: foundation),
      ]),
    );
    expect(result.matchedCount, 2);
    expect(result.find(1093).partial, isFalse);
    expect(result.find(1093).display, '719,8');
    expect(result.find(2000).knownCount, 1);
    expect(result.find(2000).partial, isTrue);
    expect(result.find(2000).display, '0,33');
    expect(result.find(1079).value, isNull);
  });
}
