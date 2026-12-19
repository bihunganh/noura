import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/application/portion_reference.dart';
import 'package:noura/features/nutrition_diary/application/diary_food_sentence.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';

NutritionFood fixtureFood(int index) {
  final row = jsonDecode(
    File('data/food_catalog/manifest.v1.json').readAsStringSync(),
  )['items'][index - 1];
  final src = row['source'], n = row['nutrition'];
  return NutritionFood(
    id: nutritionUuid(),
    kind: 'catalog',
    name: row['display_name'],
    estimated: false,
    source: NutritionFoodSource(
      type: src['type'],
      reference: src['reference'],
      version: src['version'],
      preparation: row['preparation_state'],
      attribution: src['attribution'],
    ),
    per100g: FoodNutrition({
      'kcal': '${n['calories_per_100g']}',
      'protein': '${n['protein_per_100g']}',
      'carb': '${n['carbohydrate_per_100g']}',
      'fat': '${n['fat_per_100g']}',
    }),
  );
}

void main() {
  DiaryFoodItem parse(String raw) => DiaryFoodSentence.parse(
    raw,
    today: DateTime(2026, 12, 15),
    defaultMeal: 1,
    defaultDay: '2026-12-15',
  ).items.single;
  test(
    'References match only the specific catalog preparation and revision',
    () {
      for (final id in [
        1,
        2,
        4,
        14,
        15,
        16,
        19,
        23,
        26,
        27,
        28,
        29,
        37,
        39,
        40,
      ]) {
        final food = fixtureFood(id);
        final refs = PortionReference.values.where((r) => r.matches(food));
        expect(refs.map((r) => r.name), switch (id) {
          4 => ['egg', 'eggSmall', 'eggMedium'],
          14 => ['milkCup', 'milkPack'],
          15 => ['yogurt'],
          19 => ['bread'],
          23 => ['sweetPotato', 'sweetPotatoSmall', 'sweetPotatoLarge'],
          27 => ['apple', 'appleSmall', 'appleLarge'],
          28 => ['orange', 'orangeSmall', 'orangeLarge'],
          29 => ['mango'],
          37 => ['tomato', 'tomatoSmall', 'tomatoLarge'],
          40 => ['peanut'],
          16 => ['rice', 'riceLight'],
          26 => ['banana', 'bananaSmall', 'bananaLarge'],
          39 => ['oilSmall', 'oilLarge'],
          _ => [],
        }, reason: food.name);
        for (final ref in refs) {
          expect(
            ref.previewPer100g.toJson(),
            food.per100g.toJson(),
            reason: ref.name,
          );
        }
        final private = NutritionFood(
          id: food.id,
          kind: 'user',
          name: food.name,
          estimated: false,
          per100g: food.per100g,
        );
        expect(PortionReference.values.any((r) => r.matches(private)), isFalse);
      }
    },
  );
  test(
    'Count only suggests a separate, editable quantity, preserving the original',
    () {
      for (final e in {
        'Sáng nay mình ăn 2 quả trứng': '100',
        'một quả trứng gà luộc': '50',
        '1 chén cơm trắng': '150',
        '2 bát cơm': '300',
        'nửa quả chuối': '59',
        'một trái chuối': '118',
        'một muỗng canh dầu ô liu': '13.5',
        '1 thìa cà phê dầu ô liu': '4.5',
        '1,5 quả chuối': '177',
        '2 quả chuối nhỏ': '202',
        '1 quả chuối lớn': '136',
        '1 quả trứng nhỏ': '38',
        '1 quả trứng vừa': '44',
        'nửa bát cơm': '75',
        '200 ml sữa bò nguyên kem': '207.5',
        '180 ml sữa bò nguyên kem': '186.75',
        '1 cốc sữa nguyên kem': '249',
        '2 lát bánh mì nguyên cám': '64',
        '1 thìa canh bơ đậu phộng': '16',
        '1 hũ sữa chua Hy Lạp không béo': '156',
        '1 quả táo': '182',
        'hai quả táo nhỏ': '298',
        '1 trái táo lớn': '223',
        '1 quả cam nhỏ': '96',
        '1 quả cam lớn': '184',
        '1 quả cà chua nhỏ': '91',
        '1 quả cà chua lớn': '182',
        '1 củ khoai lang nướng nhỏ': '60',
        '1 củ khoai lang nướng lớn': '180',
        '1 quả cam': '131',
        '1 quả cà chua': '123',
      }.entries) {
        final item = parse(e.key);
        expect(item.grams, isNull);
        expect(PortionEstimate.suggest(item)?.grams, e.value, reason: e.key);
      }
      expect(
        PortionEstimate.from(PortionReference.oilSmall, 50)?.grams,
        '2.25',
      );
      expect(
        PortionEstimate.from(PortionReference.riceLight, 100)?.grams,
        '100',
      );
    },
  );
  test('H02 fresh speech and text resolve explicitly to breakfast', () {
    for (final sentence in [
      'Sáng nay mình ăn 2 quả trứng luộc và một chén cơm',
      'Sang nay minh an hai qua trung luoc cung voi mot chen com',
      'Sáng nay mình ăn 2 quả trứng luộc, và 1 chén cơm',
    ]) {
      final draft = DiaryFoodSentence.parse(
        sentence,
        today: DateTime(2026, 12, 15),
        defaultMeal: 3,
        defaultDay: '2026-12-14',
      );
      expect((draft.meal, draft.day), (1, '2026-12-15'));
      expect(draft.items.map((i) => PortionEstimate.suggest(i)?.grams), [
        '100',
        '150',
      ]);
      expect(draft.items.every((i) => i.grams == null), isTrue);
    }
  });
  test('Do not assume food identity or override explicit grams', () {
    for (final text in [
      'một quả trứng vịt',
      'một quả trứng chiên',
      'một quả trứng cút',
      '200 g cơm',
      '1 quả trứng 45g',
      '1 bát cơm rang',
      '1 chén cơm gà',
      '1 hộp sữa',
      '200 ml sữa đậu nành',
      '1 lát bánh mì',
      '1 hũ sữa chua',
      '2 ml dầu ô liu',
      '1 muỗng dầu ô liu',
      '1 tô phở nhỏ',
      '1000 quả chuối',
    ]) {
      expect(PortionEstimate.suggest(parse(text)), isNull, reason: text);
    }
    expect(PhoSample.forDish('phở xào'), isNull);
    expect(PhoSample.forDish('1 tô phở nhỏ'), (
      kind: PhoSample.beef,
      quarters: 3,
    ));
    expect(PhoSample.forDish('phở gà'), (kind: PhoSample.chicken, quarters: 4));
    expect(PhoSample.forDish('phở bò tái lớn'), (
      kind: PhoSample.rare,
      quarters: 5,
    ));
  });
}
