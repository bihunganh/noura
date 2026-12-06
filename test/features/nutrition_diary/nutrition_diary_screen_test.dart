import 'dart:async';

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
  }) async {
    final auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'widget-user'),
      onboardingComplete: true,
    );
    final container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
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

  testWidgets('unconfigured production route shows no fake zero totals', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    expect(find.text('Nhật ký chưa được kết nối'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
    expect(find.text('0.0 kcal'), findsNothing);
    await tester.tap(find.text('Diary'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-diary-page')), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsNothing);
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
      '0.3 kcal',
    );
    expect(source.calls, 1);
    await tester.tap(find.text('Xem nhật ký bữa ăn'));
    await tester.pumpAndSettle();
    expect(find.text('Bữa 1'), findsOneWidget);
    expect(find.text('Ăn phụ'), findsOneWidget);
    expect(find.text('Cơm mẫu'), findsOneWidget);
    expect(find.text('Sữa mẫu'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('nutrition-total-kcal'))).data,
      '0.3 kcal',
    );
    expect(source.calls, 1);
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
    await tester.tap(find.text('Diary'));
    await tester.pumpAndSettle();
    expect(find.text('29/02/1904'), findsOneWidget);
    expect(source.calls, 2);
    await tester.tap(find.text('Hôm nay'));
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
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có mục ăn trong ngày này.'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-summary')), findsOneWidget);
    expect(find.text('0.0 kcal'), findsOneWidget);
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
