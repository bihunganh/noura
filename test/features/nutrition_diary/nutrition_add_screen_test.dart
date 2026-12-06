import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_add_screen.dart';

import '../../helpers/auth_fakes.dart';
import 'nutrition_add_controller_test.dart'
    show AddGateway, receiptId, testFood;

void main() {
  Future<AddGateway> pump(
    WidgetTester tester, {
    bool largeText = false,
    DateTime Function()? clock,
    NutritionFood? food,
  }) async {
    final auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'widget-owner'),
      onboardingComplete: true,
    );
    final gateway = AddGateway();
    if (food != null) gateway.respond = (_, offset) => [food];
    final container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        nutritionFoodGatewayProvider.overrideWithValue(gateway),
        nutritionDiaryClockProvider.overrideWithValue(
          clock ?? () => DateTime(2026, 11, 29),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await auth.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: largeText
              ? (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.8)),
                  child: child!,
                )
              : null,
          home: const NutritionAddScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return gateway;
  }

  Future<void> findFood(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const Key('nutrition-food-search')),
      'com',
    );
    await tester.tap(find.byKey(const Key('nutrition-search-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Món kiểm thử').first);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'search/preview has no write; confirm saves once with exact grams',
    (tester) async {
      final gateway = await pump(tester);
      await findFood(tester);
      expect(
        find.textContaining('Món tự nhập • chưa kiểm chứng'),
        findsOneWidget,
      );
      expect(gateway.writes, isEmpty);
      await tester.ensureVisible(find.byKey(const Key('nutrition-log-grams')));
      await tester.enterText(
        find.byKey(const Key('nutrition-log-grams')),
        '125.5',
      );
      await tester.pump();
      expect(find.textContaining('125.6 kcal'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('nutrition-log-confirm')),
      );
      await tester.tap(find.byKey(const Key('nutrition-log-confirm')));
      await tester.pumpAndSettle();
      expect(gateway.writes, hasLength(1));
      expect(gateway.writes.single.command.grams.decimal, '125.5000');
      expect(find.byKey(const Key('nutrition-save-success')), findsOneWidget);
    },
  );
  testWidgets('unknown save blocks editing; retry is same operation', (
    tester,
  ) async {
    final gateway = await pump(tester);
    await findFood(tester);
    gateway.write = (_) => throw TimeoutException('Synthetic');
    await tester.ensureVisible(find.byKey(const Key('nutrition-log-confirm')));
    await tester.tap(find.byKey(const Key('nutrition-log-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-log-grams')), findsNothing);
    expect(find.text('Chưa xác định kết quả lưu'), findsOneWidget);
    gateway.write = (_) => const NutritionLogReceipt(receiptId, 1, true);
    await tester.tap(find.byKey(const Key('nutrition-retry-pending')));
    await tester.pumpAndSettle();
    expect(gateway.writes[0].command.key, gateway.writes[1].command.key);
  });
  testWidgets('approved catalog shows provenance and requires entered grams', (
    tester,
  ) async {
    final private = testFood();
    final catalog = NutritionFood(
      id: private.id,
      kind: 'catalog',
      name: private.name,
      estimated: false,
      per100g: private.per100g,
      source: NutritionFoodSource(
        type: 'usda_fdc',
        reference: 'fdc:169757',
        version: 'SR Legacy',
        preparation: 'cooked, no salt',
        attribution: 'U.S. Department of Agriculture, FoodData Central',
      ),
    );
    final gateway = await pump(tester, food: catalog);
    await findFood(tester);
    expect(find.textContaining('Nguồn usda_fdc: fdc:169757'), findsOneWidget);
    expect(
      find.textContaining('U.S. Department of Agriculture'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
          .controller!
          .text,
      isEmpty,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('nutrition-log-confirm')))
          .onPressed,
      isNull,
    );
    expect(gateway.writes, isEmpty);
  });

  testWidgets('date picker clamps captured date after local clock moves', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 29);
    await pump(tester, clock: () => now);
    await findFood(tester);
    now = DateTime(2028, 11, 29);
    await tester.ensureVisible(find.byKey(const Key('nutrition-log-date')));
    await tester.tap(find.byKey(const Key('nutrition-log-date')));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('2026-11-29'), findsOneWidget);
  });

  testWidgets('narrow enlarged UI stays usable and rejects invalid grams', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = await pump(tester, largeText: true);
    await findFood(tester);
    await tester.ensureVisible(find.byKey(const Key('nutrition-log-grams')));
    await tester.enterText(find.byKey(const Key('nutrition-log-grams')), '-1');
    await tester.pump();
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('nutrition-log-confirm')),
    );
    expect(button.onPressed, isNull);
    expect(gateway.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
