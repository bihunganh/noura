import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/development/development_catalog_reader.dart';
import 'package:noura/development/food_fixture.dart';
import 'package:noura/features/food_logging/data/memory_diary_repository.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/food_logging/presentation/food_diary_page.dart';

final now = DateTime.utc(2026, 10, 29, 10);

Future<void> launch(
  WidgetTester tester,
  DiaryRepository repository, {
  CatalogReader? catalog,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: FoodDiaryPage(
        repository: repository,
        catalog: catalog ?? DevelopmentCatalogReader(developmentFoods()),
        storageNotice: 'Prototype A · session memory only',
        clock: () => now,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'failed save keeps input and supports retry without duplicate entry',
    (tester) async {
      final repository = FailingWritesRepository();
      await launch(tester, repository);
      await tapVisible(tester, find.byKey(const Key('add-food')));
      await tapVisible(
        tester,
        find.byKey(const ValueKey('food-starter-v1-c01')),
      );
      await tester.enterText(find.byKey(const Key('food-grams')), '150');
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key('save-food')));
      expect(find.byKey(const Key('save-error')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-grams')))
            .controller!
            .text,
        '150',
      );
      expect(await repository.list('2026-10-29'), isEmpty);
      repository.fail = false;
      await tapVisible(tester, find.byKey(const Key('save-food')));
      expect(await repository.list('2026-10-29'), hasLength(1));
      repository.fail = true;
      await tapVisible(tester, find.text('Delete'));
      await tapVisible(tester, find.byKey(const Key('confirm-delete')));
      expect(await repository.list('2026-10-29'), hasLength(1));
      expect(find.byKey(const Key('diary-error')), findsOneWidget);
    },
  );

  testWidgets('search select grams meal save diary edit delete confirmation', (
    tester,
  ) async {
    final repo = MemoryDiaryRepository('alice', clock: () => now);
    await launch(tester, repo);
    expect(find.byKey(const Key('diary-empty')), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('add-food')));
    await tester.enterText(find.byKey(const Key('food-search')), 'uc ga');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('food-starter-v1-c01')), findsOneWidget);
    expect(find.byKey(const ValueKey('food-starter-v1-c02')), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('food-starter-v1-c01')));
    await tester.enterText(find.byKey(const Key('food-grams')), '150');
    await tester.pumpAndSettle();
    expect(find.textContaining('Preview · 168 kcal'), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('food-meal')));
    await tapVisible(tester, find.text('Snack').last);
    await tapVisible(tester, find.byKey(const Key('save-food')));
    final saved = (await repo.list('2026-10-29')).single;
    expect(saved.meal, 'Snack');
    expect(saved.nutrition.values['kcal']!.decimal, '168.0000');
    await tapVisible(tester, find.text('Edit'));
    await tester.enterText(find.byKey(const Key('food-grams')), '200');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const Key('save-food')));
    expect(
      (await repo.list(saved.date)).single.nutrition.values['kcal']!.decimal,
      '224.0000',
    );
    await tapVisible(tester, find.text('Delete'));
    await tapVisible(tester, find.text('Cancel'));
    expect(await repo.list(saved.date), hasLength(1));
    await tapVisible(tester, find.text('Delete'));
    await tapVisible(tester, find.byKey(const Key('confirm-delete')));
    expect(await repo.list(saved.date), isEmpty);
    expect(find.byKey(const Key('diary-empty')), findsOneWidget);
  });

  testWidgets('invalid grams disable saving with input retained', (
    tester,
  ) async {
    await launch(tester, MemoryDiaryRepository('alice', clock: () => now));
    await tapVisible(tester, find.byKey(const Key('add-food')));
    await tapVisible(tester, find.byKey(const ValueKey('food-starter-v1-c01')));
    for (final value in ['0', '-1', 'bad', '1.00001']) {
      await tester.enterText(find.byKey(const Key('food-grams')), value);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save-food')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('food-grams')))
            .controller!
            .text,
        value,
      );
    }
  });

  testWidgets('search loading error empty retry preserve query', (
    tester,
  ) async {
    final catalog = ControlledCatalog();
    await launch(
      tester,
      MemoryDiaryRepository('alice', clock: () => now),
      catalog: catalog,
    );
    await tester.tap(find.byKey(const Key('add-food')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('search-loading')), findsOneWidget);
    catalog.pending.completeError(StateError('TEST ONLY failure'));
    await tester.pumpAndSettle();
    expect(find.text('Retry search'), findsOneWidget);
    catalog.pending = Completer<List<FoodBasis>>();
    await tester.enterText(find.byKey(const Key('food-search')), 'kept query');
    await tester.pump(const Duration(milliseconds: 300));
    catalog.pending.complete([]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-empty')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('food-search')))
          .controller!
          .text,
      'kept query',
    );
  });

  testWidgets('diary load failure displays retry, not false empty success', (
    tester,
  ) async {
    await launch(tester, FailingRepository());
    expect(find.byKey(const Key('diary-error')), findsOneWidget);
    expect(find.byKey(const Key('diary-empty')), findsNothing);
    expect(find.text('Reload diary'), findsOneWidget);
  });
}

class ControlledCatalog implements CatalogReader {
  Completer<List<FoodBasis>> pending = Completer<List<FoodBasis>>();
  @override
  Future<List<FoodBasis>> search(String query) => pending.future;
}

class FailingRepository implements DiaryRepository {
  @override
  String get ownerId => 'alice';
  @override
  Future<List<DiaryEntry>> list(String date) async =>
      throw StateError('TEST ONLY read');
  @override
  Future<void> add(DiaryEntry entry) async =>
      throw StateError('TEST ONLY write');
  @override
  Future<void> update(DiaryEntry entry, {required int expectedVersion}) async =>
      throw StateError('TEST ONLY write');
  @override
  Future<void> delete(String id, {required int expectedVersion}) async =>
      throw StateError('TEST ONLY write');
}

class FailingWritesRepository implements DiaryRepository {
  final inner = MemoryDiaryRepository('alice', clock: () => now);
  bool fail = true;
  @override
  String get ownerId => inner.ownerId;
  @override
  Future<List<DiaryEntry>> list(String date) => inner.list(date);
  @override
  Future<void> add(DiaryEntry entry) async {
    if (fail) throw StateError('TEST ONLY write failure');
    await inner.add(entry);
  }

  @override
  Future<void> update(DiaryEntry entry, {required int expectedVersion}) async {
    if (fail) throw StateError('TEST ONLY write failure');
    await inner.update(entry, expectedVersion: expectedVersion);
  }

  @override
  Future<void> delete(String id, {required int expectedVersion}) async {
    if (fail) throw StateError('TEST ONLY write failure');
    await inner.delete(id, expectedVersion: expectedVersion);
  }
}
