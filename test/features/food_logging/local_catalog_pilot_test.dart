import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/development/android_food_development_app.dart';
import 'package:noura/development/food_fixture.dart';
import 'package:noura/development/local_catalog_pilot.dart';
import 'package:noura/development/local_catalog_pilot_data.dart';
import 'package:noura/features/food_logging/data/sqlite_diary_repository.dart';
import 'package:noura/features/food_logging/data/memory_diary_repository.dart';
import 'package:noura/features/food_logging/presentation/food_diary_page.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> show(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

void main() {
  test(
    'closed v1 pilot binds every value and original qualifier to c01-c40',
    () {
      final manifest =
          jsonDecode(
                File('data/food_catalog/manifest.v1.json').readAsStringSync(),
              )
              as Map;
      final pilot = LocalCatalogPilot();
      expect(LocalCatalogPilot.contractVersion, 'local-catalog-pilot.v1');
      expect(manifest['catalog_version'], LocalCatalogPilot.catalogVersion);
      expect(manifest['catalog_status'], 'curation');
      expect(pilot.foods.map((food) => food.key), [
        for (var i = 1; i <= 40; i++)
          'starter-v1-c${i.toString().padLeft(2, '0')}',
      ]);
      expect(manifest['items'], hasLength(40));
      for (final food in pilot.foods) {
        final item = (manifest['items'] as List).cast<Map>().singleWhere(
          (item) => item['catalog_key'] == food.key,
        );
        expect(food.name, item['display_name']);
        expect(food.preparation, item['preparation_state']);
        expect(food.itemVersion, item['item_version']);
        expect(food.catalogVersion, manifest['catalog_version']);
        expect(food.digest, item['nutrition_digest']);
        expect(jsonDecode(food.provenanceJson), item['source']);
        expect(jsonDecode(pilot.describe(food)), item['source']);
        expect(pilot.qualifier(food), item['review']['curator_note']);
        expect(item['review']['status'], 'reviewed');
        expect(item['review']['published_at'], isNull);
        expect(item['aliases'], isEmpty);
        expect(item['portions'], isEmpty);
        expect(item['default_portion_applicable'], isFalse);
        const names = {
          'kcal': 'calories_per_100g',
          'protein': 'protein_per_100g',
          'carb': 'carbohydrate_per_100g',
          'fat': 'fat_per_100g',
        };
        for (final key in names.keys) {
          expect(
            food.per100g.values[key]!.decimal,
            FoodAmount.parse(item['nutrition'][names[key]].toString()).decimal,
          );
        }
      }
      expect(() => pilot.foods.clear(), throwsUnsupportedError);
      expect(pilot.presentation.initialGrams, isEmpty);
    },
  );

  test(
    'search is name/preparation only, without identity conversion',
    () async {
      final pilot = LocalCatalogPilot();
      expect(await pilot.search(''), hasLength(40));
      final chicken = await pilot.search('uc ga');
      expect(
        chicken.map((food) => food.key),
        containsAll(['starter-v1-c01', 'starter-v1-c02']),
      );
      expect(chicken.first.preparation, isNot(chicken.last.preparation));
      // Provenance words are not names, preparation states or approved aliases.
      expect(await pilot.search('public_domain'), isEmpty);
      expect(await pilot.search('starter-v1-c41'), isEmpty);
      expect(await pilot.search('TEST ONLY unknown'), isEmpty);
    },
  );

  test(
    '40 pilot records survive SQLite reopen without replacing old basis',
    () async {
      sqfliteFfiInit();
      final temp = await Directory.systemTemp.createTemp(
        'noura-TEST-ONLY-pilot-',
      );
      final path = '${temp.path}/diary.db';
      Future<SqliteDiaryRepository> open() => SqliteDiaryRepository.open(
        factory: databaseFactoryFfi,
        path: path,
        ownerId: androidDevelopmentOwner,
      );
      var repository = await open();
      addTearDown(() async {
        await repository.close();
        expect(temp.parent.absolute.path, Directory.systemTemp.absolute.path);
        expect(
          temp.uri.pathSegments.where((e) => e.isNotEmpty).last,
          startsWith('noura-TEST-ONLY-pilot-'),
        );
        await temp.delete(recursive: true);
      });
      final now = DateTime.now().toUtc();
      final priorBasis = developmentFoods().first.toJson();
      priorBasis['name'] = 'TEST ONLY saved historical name';
      priorBasis['per_100g'] = {
        'kcal': '10',
        'protein': '1',
        'carb': '0',
        'fat': '0',
      };
      DiaryEntry entry(String id, FoodBasis food) => DiaryEntry(
        id: id,
        ownerId: androidDevelopmentOwner,
        food: food,
        grams: FoodAmount.grams('150'),
        date: diaryDate(now),
        meal: 'Meal 1',
        createdAt: now,
        updatedAt: now,
        version: 1,
      );
      final old = entry('TEST-ONLY-old', FoodBasis.fromJson(priorBasis));
      await repository.add(old);
      await repository.close();
      repository = await open();
      final pilot = LocalCatalogPilot();
      for (final food in pilot.foods) {
        await repository.add(entry('TEST-ONLY-${food.key}', food));
      }
      await repository.close();
      repository = await open();
      final entries = await repository.list(old.date);
      expect(entries, hasLength(41));
      final restored = entries.singleWhere((entry) => entry.id == old.id);
      expect(restored.toJson(), old.toJson());
      for (final food in pilot.foods) {
        final saved = entries.singleWhere(
          (entry) => entry.id == 'TEST-ONLY-${food.key}',
        );
        expect(saved.food.toJson(), food.toJson());
        expect(
          saved.nutrition.toJson(),
          food.per100g.forGrams(saved.grams).toJson(),
        );
      }
      final edited = restored.edit(
        grams: '200',
        meal: restored.meal,
        date: restored.date,
        now: now,
      );
      await repository.update(edited, expectedVersion: 1);
      await repository.close();
      repository = await open();
      final after = (await repository.list(
        old.date,
      )).singleWhere((e) => e.id == old.id);
      expect(after.food.toJson(), old.food.toJson());
      expect(after.nutrition.values['kcal']!.decimal, '20.0000');
    },
  );

  testWidgets(
    'Android catalog failure/retry preserves SQLite history and blocks partial catalogs',
    (tester) async {
      sqfliteFfiInit();
      final temp = await tester.runAsync(
        () => Directory.systemTemp.createTemp('noura-TEST-ONLY-pilot-host-'),
      );
      final path = '${temp!.path}/diary.db';
      Future<SqliteDiaryRepository> open() => SqliteDiaryRepository.open(
        factory: databaseFactoryFfi,
        path: path,
        ownerId: androidDevelopmentOwner,
      );
      final repository = (await tester.runAsync(open))!;
      addTearDown(
        () => tester.runAsync(() async {
          await repository.close();
          expect(temp.parent.absolute.path, Directory.systemTemp.absolute.path);
          expect(
            temp.uri.pathSegments.where((e) => e.isNotEmpty).last,
            startsWith('noura-TEST-ONLY-pilot-host-'),
          );
          await temp.delete(recursive: true);
        }),
      );
      final now = DateTime.now();
      final prior = developmentFoods().first.toJson();
      prior['name'] = 'TEST ONLY historical basis';
      prior['per_100g'] = {
        'kcal': '10',
        'protein': '1',
        'carb': '0',
        'fat': '0',
      };
      final old = DiaryEntry(
        id: 'TEST-ONLY-old-host',
        ownerId: androidDevelopmentOwner,
        food: FoodBasis.fromJson(prior),
        grams: FoodAmount.grams('100'),
        date: diaryDate(now),
        meal: 'Meal 1',
        createdAt: now.toUtc(),
        updatedAt: now.toUtc(),
        version: 1,
      );
      await tester.runAsync(() => repository.add(old));
      List<dynamic> rows() => jsonDecode(localCatalogPilotData) as List;
      final missing = rows()..removeLast();
      final duplicate = rows();
      duplicate.last = duplicate.first;
      final wrongVersion = rows();
      wrongVersion.last['catalog_version'] = 'unapproved-v2';
      final wrongItemVersion = rows();
      wrongItemVersion.last['item_version'] = '2';
      final extra = rows();
      extra.last['key'] = 'starter-v1-c41';
      final lateMalformed = rows();
      lateMalformed.last['per_100g']['kcal'] = 'invalid';
      final sources = [
        '{',
        jsonEncode(missing),
        jsonEncode(duplicate),
        jsonEncode(wrongVersion),
        jsonEncode(wrongItemVersion),
        jsonEncode(extra),
        jsonEncode(lateMalformed),
      ];
      var attempt = -1;
      var opened = 0;
      await tester.pumpWidget(
        AndroidFoodDevelopmentApp(
          openDiary: () async {
            opened++;
            return repository;
          },
          loadCatalogProjection: () {
            if (attempt == -1) throw StateError('TEST ONLY unavailable source');
            return attempt < sources.length
                ? sources[attempt]
                : localCatalogPilotData;
          },
        ),
      );
      await tester.pump();
      // Drain the real database read outside the widget test's fake clock.
      await tester.runAsync(() => repository.list(old.date));
      await tester.pumpAndSettle();
      void expectBlocked() {
        expect(
          tester.widget<FoodDiaryPage>(find.byType(FoodDiaryPage)).catalogError,
          isNotNull,
          reason: 'failed projection attempt $attempt',
        );
        expect(find.byKey(const Key('catalog-load-error')), findsOneWidget);
        expect(find.text(old.food.name), findsOneWidget);
        expect(
          tester.widget<FoodDiaryPage>(find.byType(FoodDiaryPage)).catalog,
          isNull,
        );
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('add-food')))
              .onPressed,
          isNull,
        );
        expect(find.byKey(const Key('food-search')), findsNothing);
        expect(tester.takeException(), isNull);
      }

      expectBlocked();
      for (attempt = 0; attempt < sources.length; attempt++) {
        await show(tester, find.byKey(const Key('retry-catalog')));
        await tester.tap(find.byKey(const Key('retry-catalog')));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).first, const Offset(0, 800));
        await tester.pumpAndSettle();
        expectBlocked();
        expect(opened, 1);
      }
      // Edit a historical snapshot while no current catalog is available.
      await show(tester, find.text('Edit'));
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await show(tester, find.byKey(const Key('food-grams')));
      await tester.enterText(find.byKey(const Key('food-grams')), '200');
      await tester.pumpAndSettle();
      await saveWithRealStorage(tester);
      final beforeRetry = (await tester.runAsync(
        () => repository.list(old.date),
      ))!.single;
      expect(beforeRetry.food.toJson(), old.food.toJson());
      expect(beforeRetry.nutrition.values['kcal']!.decimal, '20.0000');
      // The next retry now supplies a complete valid projection. Storage stays open.
      await tester.drag(find.byType(ListView).first, const Offset(0, 1000));
      await tester.pumpAndSettle();
      await show(tester, find.byKey(const Key('retry-catalog')));
      await tester.tap(find.byKey(const Key('retry-catalog')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('catalog-load-error')), findsNothing);
      expect(opened, 1);
      expect(
        tester.widget<FoodDiaryPage>(find.byType(FoodDiaryPage)).catalog,
        isA<LocalCatalogPilot>(),
      );
      await show(tester, find.byKey(const Key('add-food')));
      await tester.tap(find.byKey(const Key('add-food')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('food-search')), 'uc ga');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('food-starter-v1-c01')), findsOneWidget);
      expect(find.byKey(const ValueKey('food-starter-v1-c02')), findsOneWidget);
      await show(tester, find.byKey(const ValueKey('food-starter-v1-c01')));
      await tester.tap(find.byKey(const ValueKey('food-starter-v1-c01')));
      await tester.pumpAndSettle();
      final grams = find.byKey(const Key('food-grams'));
      await show(tester, grams);
      expect(tester.widget<TextField>(grams).controller!.text, isEmpty);
      for (final invalid in ['', '0', '-1', '100.00001', '5000.0001']) {
        await show(tester, grams);
        await tester.enterText(grams, invalid);
        await tester.pumpAndSettle();
        await show(tester, find.byKey(const Key('save-food')));
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('save-food')))
              .onPressed,
          isNull,
        );
      }
      for (final value in [('100', '112'), ('150', '168')]) {
        await show(tester, grams);
        await tester.enterText(grams, value.$1);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Preview \u00b7 ${value.$2} kcal'),
          findsOneWidget,
        );
      }
      await saveWithRealStorage(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => repository.close());
      final reopened = (await tester.runAsync(open))!;
      try {
        final entries = (await tester.runAsync(() => reopened.list(old.date)))!;
        expect(entries, hasLength(2));
        final historical = entries.singleWhere((e) => e.id == old.id);
        expect(historical.toJson(), beforeRetry.toJson());
        final added = entries.singleWhere((e) => e.id != old.id);
        expect(added.food.toJson(), LocalCatalogPilot().foods.first.toJson());
        expect(added.nutrition.values['kcal']!.decimal, '168.0000');
      } finally {
        await tester.runAsync(() => reopened.close());
      }
    },
  );

  testWidgets(
    'pilot selection requires explicit grams and displays original qualifier',
    (tester) async {
      final pilot = LocalCatalogPilot();
      final repository = MemoryDiaryRepository(androidDevelopmentOwner);
      await tester.pumpWidget(
        MaterialApp(
          home: FoodDiaryPage(
            repository: repository,
            catalog: pilot,
            catalogPresentation: pilot.presentation,
            storageNotice: 'TEST ONLY local pilot',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-food')));
      await tester.pumpAndSettle();
      final food = pilot.foods.last;
      await tester.enterText(find.byKey(const Key('food-search')), food.name);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final result = find.byKey(ValueKey('food-${food.key}'));
      await show(tester, result);
      await tester.tap(result);
      await tester.pumpAndSettle();
      expect(find.text(pilot.qualifier(food)), findsOneWidget);
      expect(
        find.textContaining('reference basis, not an approved serving'),
        findsOneWidget,
      );
      await show(tester, find.byKey(const Key('catalog-source-details')));
      await tester.tap(find.text('Source qualifier and provenance'));
      await tester.pumpAndSettle();
      expect(find.text(pilot.describe(food)), findsOneWidget);
      await show(tester, find.text('Source qualifier and provenance'));
      await tester.tap(find.text('Source qualifier and provenance'));
      await tester.pumpAndSettle();
      final grams = find.byKey(const Key('food-grams'));
      expect(tester.widget<TextField>(grams).controller!.text, isEmpty);
      await show(tester, find.byKey(const Key('save-food')));
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-food')))
            .onPressed,
        isNull,
      );
      await show(tester, grams);
      await tester.enterText(grams, '150');
      await tester.pumpAndSettle();
      await show(tester, find.byKey(const Key('save-food')));
      await tester.tap(find.byKey(const Key('save-food')));
      await tester.pumpAndSettle();
      final saved = (await repository.list(diaryDate(DateTime.now()))).single;
      expect(saved.food.toJson(), food.toJson());
      expect(saved.grams.decimal, '150.0000');
      expect(
        saved.nutrition.toJson(),
        food.per100g.forGrams(saved.grams).toJson(),
      );

      // Existing entries must never call new-selection metadata or catalog search.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: FoodDiaryPage(
            repository: repository,
            catalog: UnavailableCatalog(),
            catalogPresentation: FoodCatalogPresentation(
              qualifier: (_) =>
                  throw StateError('must not refresh old qualifier'),
              describe: (_) =>
                  throw StateError('must not refresh old provenance'),
              initialGrams: '',
            ),
            storageNotice: 'TEST ONLY reopened history',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await show(tester, find.text('Edit'));
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(grams).controller!.text, '150.0000');
      expect(find.byKey(const Key('catalog-qualifier')), findsNothing);
      expect(find.byKey(const Key('catalog-source-details')), findsNothing);
      await show(tester, grams);
      await tester.enterText(grams, '200');
      await tester.pumpAndSettle();
      await show(tester, find.byKey(const Key('save-food')));
      await tester.tap(find.byKey(const Key('save-food')));
      await tester.pumpAndSettle();
      final edited = (await repository.list(saved.date)).single;
      expect(edited.food.toJson(), saved.food.toJson());
      expect(edited.grams.decimal, '200.0000');
    },
  );
}

class UnavailableCatalog implements CatalogReader {
  @override
  Future<List<FoodBasis>> search(String query) =>
      throw StateError('historical edits must not search current catalog');
}

Future<void> saveWithRealStorage(WidgetTester tester) async {
  await show(tester, find.byKey(const Key('save-food')));
  final controller = tester
      .widget<FoodEntryPage>(find.byType(FoodEntryPage))
      .controller;
  await tester.runAsync(() async {
    final done = Completer<void>();
    void listener() {
      if (!controller.saving && !done.isCompleted) done.complete();
    }

    controller.addListener(listener);
    try {
      await tester.tap(find.byKey(const Key('save-food')));
      if (controller.saving) {
        await done.future.timeout(const Duration(seconds: 10));
      }
    } finally {
      controller.removeListener(listener);
    }
  });
  await tester.pumpAndSettle();
}
