import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/development/development_catalog_reader.dart';
import 'package:noura/development/food_fixture.dart';
import 'package:noura/features/food_logging/data/memory_diary_repository.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';

final now = DateTime.utc(2026, 10, 29, 10);

DiaryEntry entry({
  String id = 'test-entry',
  String owner = 'alice',
  String grams = '100',
  FoodBasis? food,
  String date = '2026-10-29',
}) => DiaryEntry(
  id: id,
  ownerId: owner,
  food: food ?? developmentFoods().first,
  grams: FoodAmount.grams(grams),
  date: date,
  meal: 'Meal 1',
  createdAt: now,
  updatedAt: now,
  version: 1,
);

void main() {
  test(
    'normal production entrypoint cannot reach development fixture imports',
    () {
      final visited = <String>{};
      void visit(File file) {
        final path = file.absolute.path;
        if (!visited.add(path)) return;
        expect(path.replaceAll('\\', '/'), isNot(contains('/development/')));
        expect(path, isNot(contains('main_food_dev.dart')));
        final text = file.readAsStringSync();
        for (final match in RegExp(
          "(?:import|export)\\s+'([^']+)'",
        ).allMatches(text)) {
          final uri = match.group(1)!;
          if (uri.startsWith('dart:') || uri.startsWith('package:')) continue;
          visit(File.fromUri(file.uri.resolve(uri)));
        }
      }

      visit(File('lib/main.dart'));
    },
  );

  test(
    'fixture preserves subset identity, preparation, nutrition and provenance',
    () {
      final manifest =
          jsonDecode(
                File('data/food_catalog/manifest.v1.json').readAsStringSync(),
              )
              as Map;
      final fixture = developmentFoods();
      expect(fixture.length, 6);
      for (final food in fixture) {
        final original = (manifest['items'] as List).cast<Map>().singleWhere(
          (item) => item['catalog_key'] == food.key,
        );
        expect(food.name, original['display_name']);
        expect(food.preparation, original['preparation_state']);
        expect(food.digest, original['nutrition_digest']);
        expect(food.catalogVersion, manifest['catalog_version']);
        expect(food.itemVersion, original['item_version']);
        expect(jsonDecode(food.provenanceJson), original['source']);
        const names = {
          'kcal': 'calories_per_100g',
          'protein': 'protein_per_100g',
          'carb': 'carbohydrate_per_100g',
          'fat': 'fat_per_100g',
        };
        for (final key in names.keys) {
          expect(
            food.per100g.values[key]!.decimal,
            FoodAmount.parse(
              original['nutrition'][names[key]].toString(),
            ).decimal,
          );
        }
        expect(original['review']['status'], 'reviewed');
        expect(original['review']['published_at'], isNull);
      }
      expect(fixture[0].preparation, contains('raw'));
      expect(fixture[1].preparation, contains('roast'));
    },
  );

  test('100 g and 150 g use exact evidence, not macro-derived energy', () {
    final food = developmentFoods().first;
    expect(food.per100g.forGrams(FoodAmount.grams('100')).toJson(), {
      'kcal': '112.0000',
      'protein': '22.5000',
      'carb': '0.0000',
      'fat': '1.9300',
    });
    expect(food.per100g.forGrams(FoodAmount.grams('150')).toJson(), {
      'kcal': '168.0000',
      'protein': '33.7500',
      'carb': '0.0000',
      'fat': '2.8950',
    });
  });

  test(
    'quantity rejects zero, negative, exponent, invalid and excess precision',
    () {
      for (final bad in [
        '0',
        '0.0000',
        '-1',
        'NaN',
        'Infinity',
        'abc',
        '',
        '1e2',
        '1,5',
        ' 100 ',
        '5000.0001',
        '0.00001',
        '1.00000',
      ]) {
        expect(() => FoodAmount.grams(bad), throwsFormatException, reason: bad);
      }
      expect(FoodAmount.grams('0.0001').decimal, '0.0001');
      expect(FoodAmount.grams('5000').decimal, '5000.0000');
    },
  );

  test('one final half-away rounding; sums stored snapshots exactly', () {
    final basis = FoodNutrition({
      for (final key in FoodNutrition.keys) key: '1.2345',
    });
    final snapshot = basis.forGrams(FoodAmount.grams('0.1'));
    expect(snapshot.values['kcal']!.decimal, '0.0012');
    final half = FoodNutrition({
      for (final key in FoodNutrition.keys) key: '1.0050',
    }).forGrams(FoodAmount.grams('1'));
    expect(half.values['kcal']!.decimal, '0.0101');
    expect((snapshot + half).values['kcal']!.decimal, '0.0113');
  });

  test('date policy creation/moves, retention and meal contract', () {
    validateDiaryDate('2025-10-29', now);
    expect(() => validateDiaryDate('2025-10-28', now), throwsFormatException);
    expect(() => validateDiaryDate('2026-10-30', now), throwsFormatException);
    expect(() => validateDiaryDate('2026-02-30', now), throwsFormatException);
    validateDiaryDate('2020-01-01', now, existingDate: '2020-01-01');
    expect(
      () => entry().edit(
        grams: '100',
        meal: 'Breakfast',
        date: '2026-10-29',
        now: now,
      ),
      throwsFormatException,
    );
  });

  test(
    'snapshot survives catalog replacement and edit keeps saved basis',
    () async {
      final old = entry();
      final map = old.food.toJson();
      map['name'] = 'NEW CATALOG NAME';
      map['item_version'] = '2';
      map['per_100g'] = {for (final key in FoodNutrition.keys) key: '99.0'};
      final reader = DevelopmentCatalogReader([FoodBasis.fromJson(map)]);
      expect((await reader.search('NEW')).single.itemVersion, '2');
      final roundTrip = DiaryEntry.fromJson(
        jsonDecode(jsonEncode(old.toJson())) as Map<String, dynamic>,
      );
      final edited = roundTrip.edit(
        grams: '150',
        meal: 'Snack',
        date: old.date,
        now: now,
      );
      expect(edited.food.itemVersion, '1');
      expect(edited.food.name, old.food.name);
      expect(edited.food.digest, old.food.digest);
      expect(edited.nutrition.values['kcal']!.decimal, '168.0000');
      expect(edited.createdAt, old.createdAt);
    },
  );

  test('corrupted stored snapshot never silently recalculates history', () {
    final value =
        jsonDecode(jsonEncode(entry().toJson())) as Map<String, dynamic>;
    value['nutrition']['kcal'] = '999.0000';
    expect(() => DiaryEntry.fromJson(value), throwsFormatException);
  });

  test('owner-scoped CRUD, replay, version conflict and delete', () async {
    final alice = MemoryDiaryRepository('alice', clock: () => now);
    final bob = MemoryDiaryRepository('bob', clock: () => now);
    final old = entry();
    await alice.add(old);
    await alice.add(old);
    expect(await alice.list(old.date), hasLength(1));
    expect(await bob.list(old.date), isEmpty);
    await expectLater(bob.add(old), throwsStateError);
    final changed = old.edit(
      grams: '150',
      meal: 'Meal 8',
      date: old.date,
      now: now,
    );
    await alice.update(changed, expectedVersion: 1);
    await expectLater(
      alice.update(changed, expectedVersion: 1),
      throwsStateError,
    );
    await expectLater(
      alice.delete(old.id, expectedVersion: 1),
      throwsStateError,
    );
    expect(
      (await alice.list(old.date)).single.nutrition.values['kcal']!.decimal,
      '168.0000',
    );
    await alice.delete(old.id, expectedVersion: 2);
    await alice.delete(old.id, expectedVersion: 2);
    expect(await alice.list(old.date), isEmpty);
  });

  test(
    'search distinguishes raw/cooked and supports Vietnamese accent variants',
    () async {
      final catalog = DevelopmentCatalogReader(developmentFoods());
      expect((await catalog.search('uc ga')).map((e) => e.key), [
        'starter-v1-c01',
        'starter-v1-c02',
      ]);
      expect((await catalog.search('Ức gà')).length, 2);
      final rawKeys = (await catalog.search('raw')).map((food) => food.key);
      expect(rawKeys, contains('starter-v1-c01'));
      expect(rawKeys, isNot(contains('starter-v1-c02')));
      expect(await catalog.search('not-a-fixture-food'), isEmpty);
    },
  );
}
