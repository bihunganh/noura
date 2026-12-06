import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/data/sqlite_nutrition_pending_store.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  test(
    'transient database-open failure can be retried without deleting data',
    () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, v) => SqliteNutritionPendingStore.createSchema(db),
        ),
      );
      var attempts = 0;
      final store = SqliteNutritionPendingStore(
        open: () async {
          if (++attempts == 1) throw StateError('Synthetic open failure');
          return db;
        },
      );
      try {
        await expectLater(store.load('owner-a'), throwsStateError);
        expect(await store.load('owner-a'), isNull);
        expect(attempts, 2);
      } finally {
        await db.close();
      }
    },
  );
  test(
    'SQLite queue persists/reopens, isolates owners, rejects replacement and removes only exact key',
    () async {
      final dir = await Directory.systemTemp.createTemp('noura-pending-test-');
      final path = '${dir.path}/pending.db';
      Future<Database> open() => databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, v) => SqliteNutritionPendingStore.createSchema(db),
        ),
      );
      var db = await open();
      var store = SqliteNutritionPendingStore(open: () async => db);
      final command = NutritionLogCommand(
        key: nutritionUuid(),
        foodId: nutritionUuid(),
        kind: 'user',
        date: '2026-11-29',
        grams: FoodAmount.grams('123.4567'),
        mealNumber: null,
      );
      try {
        await store.save('owner-a', command);
        await store.save('owner-a', command);
        await db.close();
        db = await open();
        store = SqliteNutritionPendingStore(open: () async => db);
        expect((await store.load('owner-a'))!.toJson(), command.toJson());
        expect(await store.load('owner-b'), isNull);
        await expectLater(
          store.save(
            'owner-a',
            NutritionLogCommand(
              key: nutritionUuid(),
              foodId: command.foodId,
              kind: 'user',
              date: command.date,
              grams: command.grams,
              mealNumber: 1,
            ),
          ),
          throwsStateError,
        );
        await store.remove('owner-a', nutritionUuid());
        expect(await store.load('owner-a'), isNotNull);
        await store.remove('owner-a', command.key);
        expect(await store.load('owner-a'), isNull);
      } finally {
        await db.close();
        final expectedPrefix =
            '${Directory.systemTemp.absolute.path}'
            '${Platform.pathSeparator}noura-pending-test-';
        if (!dir.absolute.path.startsWith(expectedPrefix)) {
          throw StateError('Unexpected test temporary directory.');
        }
        await dir.delete(recursive: true);
      }
    },
  );
}
