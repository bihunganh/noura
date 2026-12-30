import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/data/sqlite_nutrition_pending_store.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/auth_fakes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/application/recipe_draft.dart';
import 'nutrition_add_controller_test.dart' show testFood, AddGateway, flushAdd;
import 'portion_reference_test.dart' show fixtureFood;

void main() {
  test(
    'Mass rounds once at 4 digits and disallows zero, accepts user foods',
    () {
      final egg = fixtureFood(4);
      RecipeItem item(String grams) => RecipeItem(egg, FoodAmount.grams(grams));
      expect(item('1').perServing(3)!.decimal, '0.3333');
      expect(item('0.0001').perServing(2)!.decimal, '0.0001');
      expect(recipeNutrition([item('0.0001')], 3), isNull);
      final user = RecipeItem(testFood(), FoodAmount.grams('20'));
      expect(user.matches(testFood()), isTrue);
      expect(user.matches(testFood(nutritionUuid())), isFalse);
      expect(user.matches(egg), isFalse);
      expect(() => item('25').perServing(0), throwsArgumentError);
    },
  );
  test('Totals equal sum of the individual reviewed M1 entries', () {
    final egg = fixtureFood(4), rice = fixtureFood(16);
    final items = [
      RecipeItem(egg, FoodAmount.grams('100')),
      RecipeItem(rice, FoodAmount.grams('300')),
    ];
    final manual =
        egg.per100g.forGrams(FoodAmount.grams('50')) +
        rice.per100g.forGrams(FoodAmount.grams('150'));
    expect(recipeNutrition(items, 2)!.toJson(), manual.toJson());
    expect(recipeNutrition(items, 1)!.values['kcal']!.decimal, '545.0000');
  });

  final recipe = SavedRecipe(nutritionUuid(), 'Bữa phụ', 2, [
    RecipeItem(fixtureFood(4), FoodAmount.grams('60'), estimated: true),
    RecipeItem(testFood(), FoodAmount.grams('20')),
  ]);

  test(
    'SQLite persists mixed recipes through restart and isolates updates',
    () async {
      sqfliteFfiInit();
      final folder = await Directory.systemTemp.createTemp('noura-recipe-');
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
        await store.writeRecipe('a', recipe.id, recipe.encode());
        await db.close();
        db = await open();
        store = SqliteNutritionPendingStore(open: () async => db);
        expect(await store.readRecipes('b'), isEmpty);
        final saved = SavedRecipe.decode(
          recipe.id,
          (await store.readRecipes('a')).values.single,
        );
        expect(saved.name, recipe.name);
        expect(saved.items.first.estimated, isTrue);
        expect(saved.items.first.matches(recipe.items.first.food), isTrue);
        expect(saved.items.last.matches(testFood()), isTrue);
        expect(saved.items.last.perServing(saved.servings)!.decimal, '10.0000');
        final updated = SavedRecipe(recipe.id, 'Bữa mới', 3, recipe.items);
        await store.writeRecipe('b', recipe.id, recipe.encode());
        await store.writeRecipe('a', recipe.id, updated.encode());
        expect((await store.readRecipes('a')).values.single, updated.encode());
        expect((await store.readRecipes('b')).values.single, recipe.encode());
        expect(await store.load('a'), isNull);
      } finally {
        await db.close();
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'Partial recipe resumes after restart with exact key, private favorites and recents',
    () async {
      sqfliteFfiInit();
      final folder = await Directory.systemTemp.createTemp(
        'noura-recipe-restart-',
      );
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
        RecipeCursor step(int i) => (
          id: recipe.id,
          payload: recipe.encode(),
          day: '2026-12-15',
          meal: 2,
          index: i,
        );
        NutritionLogCommand command(int i) {
          final item = recipe.items[i];
          return NutritionLogCommand(
            key: nutritionUuid(),
            foodId: item.food.id,
            kind: item.food.kind,
            date: step(i).day,
            grams: item.perServing(recipe.servings)!,
            mealNumber: 2,
            foodName: item.food.name,
          );
        }

        final a = command(0), b = command(1);
        await store.favorite('a', recipe.items.first.food, true);
        await store.stage('a', a, step(0));
        await db.close();
        db = await open();
        store = SqliteNutritionPendingStore(open: () async => db);
        expect(await store.cursor('b'), isNull);
        expect(await store.shelf('b'), isEmpty);
        expect(await store.load('b'), isNull);
        await expectLater(store.cursor('a'), throwsStateError);
        final pending = (await store.load('a'))!;
        expect(pending.key, a.key);
        await store.save('a', pending);
        await store.finish('a', pending);
        await db.close();
        db = await open();
        store = SqliteNutritionPendingStore(open: () async => db);
        expect(await store.cursor('a'), step(1));
        expect((await store.shelf('a')).single.favorite, isTrue);
        expect((await store.shelf('a')).single.recent, 1);
        await expectLater(
          store.stage('a', command(0), step(0)),
          throwsStateError,
        );
        await expectLater(store.finish('a', a), throwsStateError);
        await store.stage('a', b, step(1));
        await store.remove('a', b.key);
        expect(await store.cursor('a'), step(1));
        final retry = command(1);
        await store.stage('a', retry, step(1));
        await store.finish('a', retry);
        expect(await store.cursor('a'), step(2));
        await store.discard('a', step(2));
        expect(await store.cursor('a'), isNull);
        expect((await store.shelf('a')).first.name, b.foodName);
        await store.favorite('a', recipe.items.first.food, false);
        expect((await store.shelf('a')).any((r) => r.favorite), isFalse);
        expect((await store.shelf('a')).length, 2);
      } finally {
        await db.close();
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'Only a current session can see and save a template, A to B to A',
    () async {
      const a = AuthUserSession(userId: 'a'), b = AuthUserSession(userId: 'b');
      final auth = FakeAuthenticationGateway(
        session: a,
        onboardingComplete: true,
      );
      final gateway = AddGateway();
      final c = ProviderContainer(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          nutritionFoodGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(() async {
        c.dispose();
        await auth.dispose();
      });
      final controller = c.read(nutritionAddControllerProvider.notifier);
      int generation() => c.read(nutritionAddControllerProvider).generation;
      await flushAdd();
      final before = generation();
      await controller.saveRecipe(before, recipe);
      auth.emit(b);
      await flushAdd();
      await expectLater(
        controller.saveRecipe(before, recipe),
        throwsStateError,
      );
      expect(await controller.loadRecipes(generation()), isEmpty);
      auth.emit(a);
      await flushAdd();
      expect(
        (await controller.loadRecipes(generation())).single.encode(),
        recipe.encode(),
      );
      expect(gateway.writes, isEmpty);
    },
  );
}
