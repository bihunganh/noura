import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/development/development_catalog_reader.dart';
import 'package:noura/development/food_fixture.dart';
import 'package:noura/features/food_logging/data/memory_diary_repository.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/food_logging/presentation/food_diary_page.dart';

import 'food_diary_widget_test.dart' show launch, now, tapVisible;

Future<void> inputPickerDate(WidgetTester tester, String input) async {
  await tapVisible(tester, find.byTooltip('Switch to input'));
  await tester.enterText(find.byType(TextFormField), input);
  await tapVisible(tester, find.text('OK'));
}

Future<void> viewDate(WidgetTester tester, String input) async {
  await tapVisible(tester, find.text('Date'));
  await inputPickerDate(tester, input);
}

Future<void> addChicken(WidgetTester tester) async {
  await tapVisible(tester, find.byKey(const Key('add-food')));
  await tapVisible(tester, find.byKey(const ValueKey('food-starter-v1-c01')));
}

FilledButton saveButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const Key('save-food')));

void main() {
  testWidgets(
    '2020 diary -> add food -> choose valid date explicitly before saving',
    (tester) async {
      final repo = MemoryDiaryRepository('alice', clock: () => now);
      await launch(tester, repo);
      await viewDate(tester, '01/01/2020');
      expect(find.text('2020-01-01'), findsOneWidget);
      await addChicken(tester);
      expect(
        find.textContaining('2020-01-01 cannot be used for a new log'),
        findsOneWidget,
      );
      expect(saveButton(tester).onPressed, isNull);
      await tapVisible(tester, find.text('Diary date: 2020-01-01'));
      expect(tester.takeException(), isNull);
      final picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.initialDate, DateTime(2025, 10, 29));
      expect(picker.firstDate, DateTime(2025, 10, 29));
      expect(picker.lastDate, DateTime(2026, 10, 29));
      await tapVisible(tester, find.text('Cancel'));
      // Highlighting a bounded candidate never changes the form or saves a log.
      expect(find.text('Diary date: 2020-01-01'), findsOneWidget);
      expect(saveButton(tester).onPressed, isNull);
      expect(await repo.list('2020-01-01'), isEmpty);
      expect(await repo.list('2026-10-29'), isEmpty);
      await tapVisible(tester, find.text('Diary date: 2020-01-01'));
      await inputPickerDate(tester, '10/28/2026');
      expect(find.byKey(const Key('diary-date-error')), findsNothing);
      expect(find.text('Diary date: 2026-10-28'), findsOneWidget);
      expect(saveButton(tester).onPressed, isNotNull);
      await tapVisible(tester, find.byKey(const Key('save-food')));
      expect((await repo.list('2026-10-28')).single.date, '2026-10-28');
      expect(await repo.list('2020-01-01'), isEmpty);
      expect(await repo.list('2026-10-29'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final date in ['2025-10-29', '2025-10-28', '2026-10-29']) {
    testWidgets('new log window boundary $date', (tester) async {
      final repo = MemoryDiaryRepository('alice', clock: () => now);
      await launch(tester, repo);
      final parts = date.split('-');
      await viewDate(tester, '${parts[1]}/${parts[2]}/${parts[0]}');
      await addChicken(tester);
      final outside = date == '2025-10-28';
      expect(
        find.byKey(const Key('diary-date-error')),
        outside ? findsOneWidget : findsNothing,
      );
      expect(saveButton(tester).onPressed, outside ? isNull : isNotNull);
      await tapVisible(tester, find.text('Diary date: $date'));
      final picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.initialDate, DateTime.parse(outside ? '2025-10-29' : date));
      expect(picker.selectableDayPredicate!(DateTime(2025, 10, 28)), isFalse);
      expect(picker.selectableDayPredicate!(DateTime(2025, 10, 29)), isTrue);
      if (outside) {
        await inputPickerDate(tester, '10/28/2025');
        expect(find.byType(DatePickerDialog), findsOneWidget);
        expect(await repo.list(date), isEmpty);
        await tester.enterText(find.byType(TextFormField), '10/29/2025');
        await tapVisible(tester, find.text('OK'));
      } else {
        await tapVisible(tester, find.text('Cancel'));
      }
      final confirmed = outside ? '2025-10-29' : date;
      expect(find.text('Diary date: $confirmed'), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('save-food')));
      expect((await repo.list(confirmed)).single.date, confirmed);
      if (outside) expect(await repo.list(date), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'clock rollback bounds both pickers without silently changing the date',
    (tester) async {
      var clock = DateTime(2026, 10, 29);
      final repo = MemoryDiaryRepository('alice', clock: () => clock);
      await tester.pumpWidget(
        MaterialApp(
          home: FoodDiaryPage(
            repository: repo,
            catalog: DevelopmentCatalogReader(developmentFoods()),
            storageNotice: 'TEST ONLY',
            clock: () => clock,
          ),
        ),
      );
      await tester.pumpAndSettle();
      clock = DateTime(2026, 10, 28);
      await tapVisible(tester, find.text('Date'));
      var picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.initialDate, clock);
      expect(picker.lastDate, clock);
      await tapVisible(tester, find.text('Cancel'));
      expect(find.text('2026-10-29'), findsOneWidget);
      await addChicken(tester);
      expect(saveButton(tester).onPressed, isNull);
      await tapVisible(tester, find.text('Diary date: 2026-10-29'));
      picker = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
      expect(picker.initialDate, clock);
      expect(picker.lastDate, clock);
      await tapVisible(tester, find.text('Cancel'));
      expect(find.text('Diary date: 2026-10-29'), findsOneWidget);
      expect(await repo.list('2026-10-29'), isEmpty);
      expect(await repo.list('2026-10-28'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'view edit and confirmed delete retained 2020 log preserve date and basis',
    (tester) async {
      final created = DateTime.utc(2020, 1, 1);
      // Persisted when this date was in-window; advance the repository clock for retention.
      var repoNow = created;
      final repo = MemoryDiaryRepository('alice', clock: () => repoNow);
      final old = DiaryEntry(
        id: 'historical',
        ownerId: 'alice',
        food: developmentFoods().first,
        grams: FoodAmount.grams('100'),
        date: '2020-01-01',
        meal: 'Snack',
        createdAt: created,
        updatedAt: created,
        version: 1,
      );
      await repo.add(old);
      repoNow = now;
      // A different current catalog must not replace the stored historical basis.
      final replacement = old.food.toJson();
      replacement['name'] = 'TEST ONLY replacement';
      replacement['per_100g'] = {
        for (final key in FoodNutrition.keys) key: '99',
      };
      await launch(
        tester,
        repo,
        catalog: DevelopmentCatalogReader([FoodBasis.fromJson(replacement)]),
      );
      await viewDate(tester, '01/01/2020');
      expect(find.text(old.food.name), findsOneWidget);
      await tapVisible(tester, find.text('Edit'));
      expect(find.byKey(const Key('diary-date-error')), findsNothing);
      await tapVisible(tester, find.text('Diary date: 2020-01-01'));
      final picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.initialDate, DateTime(2020, 1, 1));
      expect(picker.selectableDayPredicate!(DateTime(2020, 1, 1)), isTrue);
      expect(picker.selectableDayPredicate!(DateTime(2020, 1, 2)), isFalse);
      expect(picker.selectableDayPredicate!(DateTime(2025, 10, 28)), isFalse);
      expect(picker.selectableDayPredicate!(DateTime(2025, 10, 29)), isTrue);
      await tapVisible(tester, find.text('Cancel'));
      await tester.enterText(find.byKey(const Key('food-grams')), '150');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key('save-food')));
      final edited = (await repo.list(old.date)).single;
      expect(edited.date, old.date);
      expect(edited.food.toJson(), old.food.toJson());
      expect(edited.createdAt, old.createdAt);
      expect(edited.meal, 'Snack');
      expect(edited.version, 2);
      expect(edited.nutrition.toJson(), {
        'kcal': '168.0000',
        'protein': '33.7500',
        'carb': '0.0000',
        'fat': '2.8950',
      });
      expect(await repo.list('2026-10-29'), isEmpty);
      await tapVisible(tester, find.text('Delete'));
      await tapVisible(tester, find.text('Cancel'));
      expect(await repo.list(old.date), hasLength(1));
      await tapVisible(tester, find.text('Delete'));
      await tapVisible(tester, find.byKey(const Key('confirm-delete')));
      expect(await repo.list(old.date), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
