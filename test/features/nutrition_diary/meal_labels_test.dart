import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/application/meal_labels.dart';
import 'package:noura/features/nutrition_diary/data/sqlite_nutrition_pending_store.dart';
import 'package:noura/features/nutrition_diary/domain/meal_names.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const date = '2026-12-15';
NutritionDiarySnapshot row(String id, {String owner = 'owner', int? n = 1}) =>
    NutritionDiarySnapshot.fromRow({
      'id': id,
      'user_id': owner,
      'diary_date': date,
      'meal_kind': n == null ? 'snack' : 'meal',
      'meal_number': n,
      'quantity_grams': '53.1234',
      'food_name_snapshot': 'Món thử',
      'calories_snapshot': '103.1201',
      'protein_snapshot': '2.3333',
      'carbohydrate_snapshot': '5.1122',
      'fat_snapshot': '1.0001',
    });

void main() {
  sqfliteFfiInit();
  test(
    'UX18/19/20 legacy and named meals coexist through restart and replay without cross-account labels',
    () async {
      final folder = await Directory.systemTemp.createTemp('noura-labels-');
      Future<Database> open() => databaseFactoryFfi.openDatabase(
        '${folder.path}/test.db',
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => SqliteNutritionPendingStore.createSchema(db),
        ),
      );
      var db = await open();
      try {
        var store = SqliteNutritionPendingStore(open: () async => db);
        final cmd = NutritionLogCommand(
          key: nutritionUuid(),
          foodId: nutritionUuid(),
          kind: 'catalog',
          date: date,
          grams: FoodAmount.grams('53.1234'),
          mealNumber: 1,
          namedMeal: true,
        );
        final old = NutritionLogCommand.fromJson(
          {...cmd.toJson()}..remove('named_meal_v1'),
        );
        final id = nutritionUuid(), other = nutritionUuid();
        final rows = [row(id), row(other), row('snack', n: null)];
        await store.save('owner', cmd);
        await rememberMeal(
          store,
          'owner',
          old,
          NutritionLogReceipt(other, 1, true),
        );
        expect(await readMealLabels(store, rows), isEmpty);
        await db.close();
        db = await open();
        store = SqliteNutritionPendingStore(open: () async => db);
        final pending = (await store.load('owner'))!;
        expect(pending.namedMeal, isTrue);
        for (final replay in [false, true]) {
          await rememberMeal(
            store,
            'owner',
            pending,
            NutritionLogReceipt(id, 1, replay),
          );
        }
        await store.remove('owner', pending.key);
        await db.close();
        db = await open();
        store = SqliteNutritionPendingStore(open: () async => db);
        final labels = await readMealLabels(store, rows);
        expect(labels, {rows.first.digest});
        expect(
          await readMealLabels(store, [
            row(id, owner: 'second'),
            row(id, n: 2),
          ]),
          isEmpty,
        );
        expect(await store.load('owner'), isNull);
        final day = NutritionDiaryDay.fromSnapshots(date, rows);
        final groups = mealSections(day, labels);
        expect(groups.keys, ['Bữa sáng', 'Bữa đã ghi · nhóm 1', 'Bữa phụ']);
        expect(groups.values.expand((g) => g), rows);
        expect(day.totals.toJson(), {
          'kcal': '309.3603',
          'protein': '6.9999',
          'carb': '15.3366',
          'fat': '3.0003',
        });
        final digests = await db.query('meal_labels_v1');
        expect(digests, [
          {'digest': rows.first.digest},
        ]);
      } finally {
        await db.close();
        await folder.delete(recursive: true);
      }
    },
  );
  test(
    'UX21 snacks share one section while nine raw buckets are preserved',
    () {
      final rows = [
        for (int i = 1; i <= 8; i++) row('slot-$i', n: i),
        row('snack', n: null),
        row('second-snack', n: null),
      ];
      final day = NutritionDiaryDay.fromSnapshots(date, rows);
      final labels = rows.map((r) => r.digest).toSet();
      expect(mealSections(day, labels).keys, [
        'Bữa sáng',
        'Bữa trưa',
        'Bữa tối',
        'Bữa phụ',
      ]);
      expect(day.groups, hasLength(9));
      expect(day.groups[NutritionDiaryMeal.meal8]!.single.slot, 8);
      expect(day.groups[NutritionDiaryMeal.snack], hasLength(2));
      expect(day.totals.toJson()['kcal'], '1031.2010');
      for (final known in [
        labels,
        <String>{},
        {rows[5].digest},
      ]) {
        final groups = mealSections(day, known);
        expect(groups, hasLength(4));
        expect(groups['Bữa phụ'], unorderedEquals(rows.skip(3)));
        expect(groups.values.expand((g) => g), unorderedEquals(rows));
      }
      expect(visibleMealSlots.map(mealName), [
        'Bữa sáng',
        'Bữa trưa',
        'Bữa tối',
        'Bữa phụ',
      ]);
      expect(mealName(0), mealName(null));
      expect(() => row('bad', n: 0), throwsFormatException);
      for (final e in {8: 1, 12: 2, 16: 0, 20: 3, 23: 0}.entries) {
        expect(suggestedMeal(DateTime(2026, 12, 15, e.key)), e.value);
      }
    },
  );
}
