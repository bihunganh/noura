import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/food_action.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/assistant/presentation/food_action_panel.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/progress_review/application/review_providers.dart';

import '../progress_review/review_app_host_test.dart' show AppFixture;
import 'food_action_test.dart' show FakeGateway, catalog;
import 'food_route_test.dart' show Search;

const _day = '2026-12-14';
final _now = DateTime.utc(2026, 12, 14);

class _Diary extends NutritionDiaryController {
  final dates = <String>[];

  @override
  NutritionDiaryViewState build() => const NutritionDiaryViewState(
    date: _day,
    phase: NutritionDiaryPhase.unavailable,
  );

  @override
  Future<void> selectDate(String date) async {
    dates.add(date);
  }
}

class _RiceCatalog extends Fake implements NutritionFoodGateway {
  _RiceCatalog(this.owner);
  final String owner;
  final food = Search().rows.singleWhere(
    (row) => row.source!.reference == 'fdc:169757',
  );

  @override
  Future<List<NutritionFood>> search({
    required String ownerId,
    required String query,
    required int offset,
  }) async {
    expect((ownerId, query, offset), (owner, 'com', 0));
    return [food];
  }
}

class _Proofs extends FakeGateway {
  _Proofs(this.rice);
  final NutritionFood rice;
  final previews = <NutritionLogCommand>[];

  @override
  Future<FoodProof> preview(NutritionLogCommand command) async {
    previews.add(command);
    return FoodProof(
      command,
      catalog.per100g.forGrams(command.grams),
      _now.add(const Duration(minutes: 3)),
      nutritionUuid(),
      rice.source!,
    );
  }
}

void main() {
  testWidgets(
    'F-01: one confirmed preview retires its key and reloads both views',
    (tester) => checkFood(tester, cancel: false),
  );
  testWidgets(
    'F-03: cancel retires preview without journal, receipt or refresh',
    (tester) => checkFood(tester, cancel: true),
  );
}

Future<void> checkFood(WidgetTester tester, {required bool cancel}) async {
  final fixture = AppFixture(0);
  final host = fixture.host;
  addTearDown(host.dispose);
  await host.select(fixture.source.selection);
  final request = host.controller.currentRequest!;
  final scope = AssistantScope(host.controller, host.capture(request));
  final foods = _RiceCatalog(fixture.owner);
  final server = _Proofs(foods.food);
  final journal = MemoryNutritionPendingStore();
  final diary = _Diary();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reviewAppHostProvider.overrideWithValue(host),
        nutritionFoodGatewayProvider.overrideWithValue(foods),
        nutritionPendingStoreProvider.overrideWithValue(journal),
        nutritionDiaryClockProvider.overrideWithValue(() => _now),
        // An approval is valid for three real minutes, independent of civil time.
        nutritionDiaryCalendarProvider.overrideWithValue(
          () => _now.add(const Duration(hours: 7)),
        ),
        nutritionDiaryControllerProvider.overrideWith(() => diary),
        foodProofFactoryProvider.overrideWithValue((s) {
          expect(s, same(scope));
          return server;
        }),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FoodActionPanel(
              scope: scope,
              input: FoodInput(
                query: 'com gao trang nau chin',
                quantity: '150',
                day: _day,
                today: _now,
                meal: 2,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Future<void> press(String text) async {
    final target = find.text(text);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  const confirm = 'Xác nhận ghi nhật ký';
  await press('Tìm trong danh mục');
  expect(server.previews, isEmpty);
  expect(find.text(confirm), findsNothing);
  await press(foods.food.name);
  final command = server.previews.single;
  expect(command.foodId, foods.food.id);
  expect(command.assistant, isTrue);
  expect(
    find.textContaining('14/12/2026 · Bữa trưa · 150,0000 g'),
    findsOneWidget,
  );
  expect(
    find.textContaining(
      'Chất đạm 4,0350 g · Tinh bột và đường 42,3000 g · Chất béo 0,4200 g',
    ),
    findsOneWidget,
  );
  expect(find.text('195,0000 kcal'), findsOneWidget);
  expect(find.textContaining('Dữ liệu DEV'), findsNothing);
  expect(find.textContaining('Mã 169757'), findsNothing);
  await press('Nguồn dinh dưỡng');
  expect(find.textContaining('Mã 169757'), findsOneWidget);
  expect(find.textContaining(foods.food.source!.preparation), findsOneWidget);
  await press('Nguồn dinh dưỡng');
  expect(server.calls, 0);
  expect(server.receipts, isEmpty);
  expect(await journal.load(fixture.owner), isNull);
  expect(diary.dates, isEmpty);
  expect(host.controller.currentRequest, same(request));
  if (cancel) {
    await press('Hủy hoặc sửa');
    expect(find.text(confirm), findsNothing);
    expect(find.text('Đã hủy bản xem trước.'), findsOneWidget);
    expect(server.calls, 0);
    expect(server.receipts, isEmpty);
    expect(await journal.load(fixture.owner), isNull);
    expect(diary.dates, isEmpty);
    expect(host.controller.currentRequest, same(request));
    return;
  }
  await press(confirm);
  expect(server.calls, 1);
  expect(server.receipts.keys.single, command.key);
  expect(await journal.load(fixture.owner), isNull);
  expect(diary.dates, [_day]);
  expect(host.controller.currentRequest, isNotNull);
  expect(host.controller.currentRequest, isNot(same(request)));
  expect(host.controller.currentRequest!.selection, same(scope.selection));
  expect(find.text(confirm), findsNothing);
}
