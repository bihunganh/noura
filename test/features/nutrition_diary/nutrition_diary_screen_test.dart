import 'dart:async';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/nutrition_diary/application/daily_goal_provider.dart';
import 'package:noura/features/progress_review/domain/nutrition_adherence.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_diary_screen.dart';

import '../../helpers/auth_fakes.dart';
import '../../helpers/m6_capture.dart';

class _Source implements NutritionDiaryPageSource {
  _Source(this.respond);

  final FutureOr<NutritionDiaryPage> Function(String date) respond;
  int calls = 0;

  @override
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  }) async {
    calls++;
    return respond(date);
  }
}

Map<String, Object?> _row(String date, {bool snack = false}) => {
  'id': snack ? 'snack' : 'meal',
  'user_id': 'widget-user',
  'diary_date': date,
  'meal_kind': snack ? 'snack' : 'meal',
  'meal_number': snack ? null : 1,
  'quantity_grams': '100',
  'food_name_snapshot': snack ? 'Sữa mẫu' : 'Cơm mẫu',
  'calories_snapshot': snack ? '0.2' : '0.1',
  'carbohydrate_snapshot': '0.3',
  'protein_snapshot': '0.4',
  'fat_snapshot': '0.5',
};

void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    NutritionDiaryPageSource? source,
    bool standalone = false,
    DailyGoalReader? goal,
    bool todayNamed = false,
  }) async {
    final auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'widget-user'),
      onboardingComplete: true,
    )..nickname = 'Minh';
    final store = MemoryNutritionPendingStore();
    if (todayNamed) {
      for (final id in ['meal', 'chicken']) {
        await store.markNamed(mealDigest('widget-user', id, '2026-11-29', 1));
      }
    }
    final container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        nutritionPendingStoreProvider.overrideWithValue(store),
        dailyGoalReaderProvider.overrideWithValue(goal),
        nutritionDiarySourceProvider.overrideWithValue(
          source == null ? null : () => source,
        ),
        nutritionDiaryClockProvider.overrideWithValue(
          () => DateTime(2026, 11, 29),
        ),
      ],
    );
    final router = createAppRouter(
      initialLocation: '/today',
      readAuth: () => const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'widget-user',
        ),
      ),
    );
    addTearDown(() async {
      router.dispose();
      container.dispose();
      await auth.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: standalone
            ? const MaterialApp(home: NutritionDiaryScreen.diary())
            : NouraApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'Home, diary and profile mobile navigation with a synthetic day',
    (tester) async {
      await loadM6Fonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await pump(
        tester,
        todayNamed: true,
        source: _Source(
          (date) => NutritionDiaryPage(
            rows: [
              {
                ..._row(date),
                'food_name_snapshot': 'Cơm gạo trắng',
                'quantity_grams': '150',
                'calories_snapshot': '195',
                'protein_snapshot': '4.035',
                'carbohydrate_snapshot': '42.3',
                'fat_snapshot': '0.42',
              },
              {
                ..._row(date),
                'id': 'chicken',
                'food_name_snapshot': 'Ức gà nướng',
                'quantity_grams': '200',
                'calories_snapshot': '330',
                'protein_snapshot': '62',
                'carbohydrate_snapshot': '0',
                'fat_snapshot': '7.2',
              },
              {
                ..._row(date, snack: true),
                'food_name_snapshot': 'Chuối chín',
                'quantity_grams': '100',
                'calories_snapshot': '89',
                'protein_snapshot': '1.1',
                'carbohydrate_snapshot': '22.8',
                'fat_snapshot': '0.3',
              },
            ],
            isComplete: true,
          ),
        ),
        goal: (owner, date) async => DailyGoal.fromRow(owner, {
          'user_id': owner,
          'effective_on': date,
          'recorded_at': '2026-11-28T04:00:00Z',
          'daily_calories': 1850,
          'protein_grams': 125,
        }),
      );
      expect(
        find.byKey(const Key('today-workout')).hitTestable(),
        findsOneWidget,
      );
      expect(find.byKey(const Key('today-add')).hitTestable(), findsOneWidget);
      expect(find.text('614,0 kcal'), findsOneWidget);
      await captureM6(tester, 'today');
      await tester.tap(find.text('Nhật ký'));
      await tester.pumpAndSettle();
      expect(find.text('Ức gà nướng'), findsOneWidget);
      expect(find.text('Bữa sáng'), findsOneWidget);
      await captureM6(tester, 'diary');
      await tester.tap(find.text('Hồ sơ'));
      await tester.pumpAndSettle();
      await captureM6(tester, 'profile');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unconfigured production route shows no fake zero totals', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    expect(find.text('Nhật ký chưa được kết nối'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
    expect(find.text('0,0 kcal'), findsNothing);
    await tester.tap(find.text('Nhật ký'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-diary-page')), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
  });

  testWidgets('legacy and new snacks share a single diary section', (
    tester,
  ) async {
    await pump(
      tester,
      standalone: true,
      source: _Source(
        (date) => NutritionDiaryPage(
          rows: [
            _row(date, snack: true),
            {
              ..._row(date, snack: true),
              'id': 'new',
              'food_name_snapshot': 'Táo',
            },
            for (final n in [4, 8])
              {
                ..._row(date),
                'id': 'old-$n',
                'meal_number': n,
                'food_name_snapshot': 'Món cũ $n',
              },
          ],
          isComplete: true,
        ),
      ),
    );
    expect(find.text('Bữa phụ'), findsOneWidget);
    expect(find.textContaining('nhóm'), findsNothing);
    for (final title in ['Táo', 'Sữa mẫu', 'Món cũ 4', 'Món cũ 8']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(
      tester.widget<Text>(find.byKey(const Key('nutrition-total-kcal'))).data,
      '0,6 kcal',
    );
  });

  testWidgets('Today and Diary share totals, date and the loaded snapshot', (
    tester,
  ) async {
    final source = _Source(
      (date) => NutritionDiaryPage(
        rows: [_row(date), _row(date, snack: true)],
        isComplete: true,
      ),
    );
    await pump(tester, source: source);
    expect(
      tester.widget<Text>(find.byKey(const Key('nutrition-total-kcal'))).data,
      '0,3 kcal',
    );
    expect(source.calls, 1);
    await tester.ensureVisible(find.text('Xem nhật ký bữa ăn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem nhật ký bữa ăn'));
    await tester.pumpAndSettle();
    expect(find.text('Bữa đã ghi · nhóm 1'), findsOneWidget);
    expect(find.text('Bữa phụ'), findsOneWidget);
    expect(find.text('Cơm mẫu'), findsOneWidget);
    expect(find.text('Sữa mẫu'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('nutrition-total-kcal'))).data,
      '0,3 kcal',
    );
    expect(source.calls, 1);
  });

  testWidgets(
    'Today shows the effective target and discards it on date change',
    (tester) async {
      final requests = <String>[];
      final container = await pump(
        tester,
        source: _Source(
          (date) => NutritionDiaryPage(rows: [_row(date)], isComplete: true),
        ),
        goal: (owner, date) async {
          requests.add('$owner/$date');
          if (date != '2026-11-29') return null;
          return DailyGoal.fromRow(owner, {
            'user_id': owner,
            'effective_on': '2026-11-29',
            'recorded_at': '2026-11-28T04:00:00Z',
            'daily_calories': 1850,
            'protein_grams': 125,
          });
        },
      );
      expect(find.text('1.850 kcal'), findsOneWidget);
      expect(find.bySemanticsLabel('Chất đạm · 0,4 / 125 g'), findsOneWidget);
      await container
          .read(nutritionDiaryControllerProvider.notifier)
          .selectDate('2026-11-28');
      await tester.pumpAndSettle();
      expect(find.textContaining('1.850 kcal'), findsNothing);
      expect(find.textContaining('Chưa có mục tiêu'), findsOneWidget);
      expect(find.textContaining('0 giờ ngày mai'), findsNothing);
      expect(requests, ['widget-user/2026-11-29', 'widget-user/2026-11-28']);
    },
  );

  testWidgets(
    'Today handles missing plans without promising next-day activation',
    (tester) async {
      await pump(
        tester,
        source: _Source(
          (_) => const NutritionDiaryPage(rows: [], isComplete: true),
        ),
        goal: (_, _) async => null,
      );
      expect(find.text('Chưa có mục tiêu'), findsOneWidget);
      expect(find.textContaining('0 giờ ngày mai'), findsNothing);
      await tester.tap(find.byKey(const Key('goal-info')));
      await tester.pumpAndSettle();
      expect(
        find.text('Chưa có mục tiêu cho hôm nay. Hãy tải lại.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      expect(find.text('0,0 kcal'), findsOneWidget);
      expect(find.byKey(const Key('today-add')), findsOneWidget);
      expect(find.byKey(const Key('nutrition-energy-ring')), findsNothing);
    },
  );

  testWidgets('Today keeps a goal read failure distinct from an absent goal', (
    tester,
  ) async {
    await pump(
      tester,
      source: _Source(
        (_) => const NutritionDiaryPage(rows: [], isComplete: true),
      ),
      goal: (_, _) async => throw StateError('goal unavailable'),
    );
    expect(find.text('Chưa tải được mục tiêu. Hãy thử lại.'), findsOneWidget);
    expect(find.textContaining('0 giờ ngày mai'), findsNothing);
    expect(find.byKey(const Key('today-add')), findsOneWidget);
  });

  testWidgets('historical day stays selected when switching tabs', (
    tester,
  ) async {
    final source = _Source(
      (date) => NutritionDiaryPage(rows: [_row(date)], isComplete: true),
    );
    final container = await pump(tester, source: source);
    await container
        .read(nutritionDiaryControllerProvider.notifier)
        .selectDate('1904-02-29');
    await tester.pumpAndSettle();
    expect(find.text('29/02/1904'), findsOneWidget);
    await tester.tap(find.text('Nhật ký'));
    await tester.pumpAndSettle();
    expect(find.text('29/02/1904'), findsOneWidget);
    expect(source.calls, 2);
    await tester.tap(find.text('Về hôm nay'));
    await tester.pumpAndSettle();
    expect(find.text('29/11/2026'), findsOneWidget);
    expect(source.calls, 3);
  });

  testWidgets('failure is sanitized; retry distinguishes an empty day', (
    tester,
  ) async {
    var fail = true;
    final source = _Source((date) {
      if (fail) throw StateError('private backend credential');
      return const NutritionDiaryPage(rows: [], isComplete: true);
    });
    await pump(tester, source: source);
    expect(find.byKey(const Key('nutrition-load-error')), findsOneWidget);
    expect(find.textContaining('private backend'), findsNothing);
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
    fail = false;
    await tester.ensureVisible(find.text('Thử lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Xem nhật ký bữa ăn'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa ghi món nào trong ngày này.'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsOneWidget);
    expect(find.text('0,0 kcal'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-load-error')), findsNothing);
  });

  testWidgets('loading and sign-out remove visible old nutrition', (
    tester,
  ) async {
    final pending = Completer<NutritionDiaryPage>();
    var calls = 0;
    final source = _Source((date) {
      if (++calls > 1) return pending.future;
      return NutritionDiaryPage(rows: [_row(date)], isComplete: true);
    });
    final container = await pump(tester, source: source);
    final reload = container
        .read(nutritionDiaryControllerProvider.notifier)
        .reload();
    await tester.pump();
    expect(find.byKey(const Key('nutrition-loading')), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
    final auth =
        container.read(authenticationGatewayProvider)
            as FakeAuthenticationGateway;
    auth.emit(null);
    await tester.pump();
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
    pending.complete(
      NutritionDiaryPage(rows: [_row('2026-11-29')], isComplete: true),
    );
    await reload;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-session-locked')), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
  });

  testWidgets('canceling date selection preserves the query and date', (
    tester,
  ) async {
    final source = _Source(
      (_) => const NutritionDiaryPage(rows: [], isComplete: true),
    );
    await pump(tester, source: source);
    await tester.tap(find.byKey(const Key('nutrition-select-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('29/11/2026'), findsOneWidget);
    expect(source.calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Diary supports narrow viewport and enlarged text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final source = _Source(
      (date) => NutritionDiaryPage(
        rows: [
          {
            ..._row(date),
            'food_name_snapshot': List.filled(8, 'Món ăn kiểm thử').join(' '),
          },
          _row(date, snack: true),
        ],
        isComplete: true,
      ),
    );
    await pump(tester, source: source, standalone: true);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Sữa mẫu'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Sữa mẫu'), findsOneWidget);
  });
}
