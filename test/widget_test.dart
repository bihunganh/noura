import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/core/theme/app_colors.dart';
import 'package:noura/core/theme/app_tokens.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';

import 'helpers/auth_fakes.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_add_screen.dart';
import 'package:noura/features/workout/presentation/workout_page.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';

void main() {
  Future<GoRouter> pumpNouraApp(
    WidgetTester tester, {
    Size viewport = const Size(390, 844),
    double bottomSafeInset = 0,
    FakeProfileGateway? profile,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    tester.view.padding = FakeViewPadding(bottom: bottomSafeInset);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => tester.view.padding = const FakeViewPadding());

    final auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'test-user'),
      onboardingComplete: true,
    );
    addTearDown(auth.dispose);
    const completed = AuthViewState(
      session: AuthSessionState(
        status: AuthStatus.signedInComplete,
        userId: 'test-user',
      ),
    );
    final router = createAppRouter(
      initialLocation: '/today',
      readAuth: () => completed,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          if (profile != null)
            profileGatewayProvider.overrideWithValue(profile),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            FakeOnboardingPersistenceGateway(),
          ),
        ],
        child: NouraApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  void expectNavigationLabelsInsideViewport(
    WidgetTester tester, {
    required Size viewport,
    double bottomSafeInset = 0,
  }) {
    const labels = ['Hôm nay', 'Nhật ký', 'Thêm', 'Tiến trình', 'Hồ sơ'];
    final navigationBar = find.byType(NavigationBar);
    final labelRects = <String, Rect>{};

    for (final label in labels) {
      final finder = find.descendant(
        of: navigationBar,
        matching: find.text(label),
      );
      expect(finder, findsOneWidget);
      final rect = tester.getRect(finder);
      labelRects[label] = rect;
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(viewport.width));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(viewport.height - bottomSafeInset));
    }

    final addRect = labelRects['Thêm']!;
    for (final peer in ['Hôm nay', 'Nhật ký', 'Hồ sơ', 'Tiến trình']) {
      // Vietnamese labels can span two lines; align label centers in either case.
      final other = labelRects[peer]!;
      expect(other.height, lessThanOrEqualTo(addRect.height * 2 + 1));
      if ((other.height - addRect.height).abs() < 1) {
        expect((addRect.top - other.top).abs(), lessThanOrEqualTo(1));
      }
      expect(
        (addRect.center.dy - other.center.dy).abs(),
        lessThanOrEqualTo(1),
        reason: 'Navigation labels must stay aligned: $labelRects',
      );
    }
  }

  testWidgets('NouraApp starts with the light theme and app shell', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    final context = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(context).brightness, Brightness.light);
    expect(Localizations.localeOf(context), const Locale('vi', 'VN'));
    expect(MediaQuery.alwaysUse24HourFormatOf(context), isTrue);
    expect(Theme.of(context).scaffoldBackgroundColor, AppColors.background);
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
  });

  testWidgets('app shell shows every main navigation destination', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(find.text('Hôm nay'), findsWidgets);
    expect(find.text('Nhật ký'), findsOneWidget);
    expect(find.text('Thêm'), findsOneWidget);
    expect(find.text('Tiến trình'), findsOneWidget);
    expect(find.text('Hồ sơ'), findsOneWidget);

    await tester.tap(find.text('Tiến trình'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
  });

  testWidgets('nutrition, Progress and remaining destinations open correctly', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    await tester.tap(find.text('Nhật ký'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-diary-page')), findsOneWidget);

    await tester.tap(find.text('Tiến trình'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa kết nối nguồn tiến trình.'), findsOneWidget);

    await tester.tap(find.text('Hồ sơ'));
    await tester.pumpAndSettle();
    expect(find.text('Hồ sơ cá nhân'), findsOneWidget);

    await tester.tap(find.text('Hôm nay').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
  });

  testWidgets(
    'Profile edit validates, cancels, and persists once after confirmation',
    (tester) async {
      final gateway = FakeProfileGateway();
      await pumpNouraApp(
        tester,
        profile: gateway,
        viewport: const Size(320, 680),
      );
      await tester.tap(find.text('Hồ sơ'));
      await tester.pumpAndSettle();
      Future<void> open() async {
        await tester.tap(find.byKey(const Key('profile-edit')));
        await tester.pumpAndSettle();
      }

      await open();
      final field = find.byKey(const Key('profile-name'));
      await tester.enterText(field, 'A');
      await tester.tap(find.text('Lưu tên'));
      await tester.pumpAndSettle();
      expect(gateway.calls, 0);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(gateway.calls, 0);
      await open();
      await tester.enterText(field, '  Minh Anh  ');
      await tester.tap(find.text('Lưu tên'));
      await tester.pumpAndSettle();
      expect(gateway.calls, 1);
      expect(gateway.submittedNickname, 'Minh Anh');
      expect(find.text('Minh Anh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('tab body and selected indicator use the shared motion system', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    final context = tester.element(find.byKey(const Key('app-navigation-bar')));
    expect(
      NavigationBarTheme.of(context).indicatorColor,
      AppColors.secondaryContainer,
    );
    expect(find.byKey(const Key('tab-body-transition')), findsOneWidget);

    await tester.tap(find.text('Nhật ký'));
    await tester.pump(const Duration(milliseconds: 40));
    final opacity = tester.widget<Opacity>(
      find.descendant(
        of: find.byKey(const Key('tab-body-transition')),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, inInclusiveRange(0.88, 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-diary-page')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'rapid tab switching settles on the latest branch without blanks',
    (tester) async {
      final router = await pumpNouraApp(tester);

      await tester.tap(find.text('Nhật ký'));
      await tester.pump(const Duration(milliseconds: 24));
      await tester.tap(find.text('Tiến trình'));
      await tester.pump(const Duration(milliseconds: 24));
      await tester.tap(find.text('Hồ sơ'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        4,
      );
      expect(find.text('Hồ sơ cá nhân'), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/profile');
      expect(find.byKey(const Key('tab-body-transition')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('indexed tab body preserves its element when revisited', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    final todayText = find.byKey(const Key('nutrition-today-page'));
    final originalElement = tester.element(todayText);
    await tester.tap(find.text('Nhật ký'));
    await tester.pumpAndSettle();
    final offstageToday = find.byKey(
      const Key('nutrition-today-page'),
      skipOffstage: false,
    );
    expect(offstageToday, findsOneWidget);
    expect(tester.element(offstageToday), same(originalElement));

    await tester.tap(find.text('Hôm nay').last);
    await tester.pumpAndSettle();
    expect(tester.element(todayText), same(originalElement));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add and Back preserve the selected tab after switching', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    await tester.tap(find.text('Tiến trình'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('quick-add-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-add-page')), findsOneWidget);

    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa kết nối nguồn tiến trình.'), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('central Add opens food logging and back restores the shell', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    await tester.tap(find.text('Thêm'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('quick-add-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-add-page')), findsOneWidget);
    expect(find.text('Hôm nay'), findsNothing);

    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    expect(find.text('Hôm nay'), findsWidgets);
  });

  testWidgets(
    '8027 quick sheet closes on same tab, opens all food destinations and exercises',
    (tester) async {
      await pumpNouraApp(tester, viewport: const Size(320, 740));
      Future<void> choose(String action) async {
        await tester.tap(find.byKey(const Key('add-navigation-destination')));
        await tester.pumpAndSettle();
        final button = find.byKey(Key('quick-add-$action'));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('quick-add-sheet')), findsNothing);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.text('Thêm'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
      for (final entry in FoodEntry.values) {
        await choose(entry.name);
        expect(
          tester
              .widget<NutritionAddScreen>(find.byType(NutritionAddScreen))
              .entry,
          entry,
        );
        await tester.tap(find.byTooltip('Quay lại'));
        await tester.pumpAndSettle();
      }
      for (final action in ['exercises', 'workout']) {
        await choose(action);
        expect(
          tester.widget<WorkoutPage>(find.byType(WorkoutPage)).openExercises,
          action == 'exercises',
        );
        await tester.tap(find.byTooltip('Quay lại'));
        await tester.pumpAndSettle();
      }
      for (final action in [
        'phases',
        'photos',
        'daily',
        'comparison',
        'daily',
      ]) {
        await choose(action);
        expect(
          tester
              .widget<ProgressPage>(find.byType(ProgressPage))
              .initialSection
              .name,
          action,
        );
      }
      await choose('review');
      expect(find.byKey(const Key('quick-add-sheet')), findsNothing);
    },
  );

  testWidgets('mobile viewport renders without overflow', (tester) async {
    const viewport = Size(360, 800);
    await pumpNouraApp(tester, viewport: viewport);

    expect(tester.takeException(), isNull);
    expectNavigationLabelsInsideViewport(tester, viewport: viewport);
    final frame = tester.getSize(
      find.byKey(const ValueKey('noura-responsive-frame')),
    );
    expect(frame.width, 360);
  });

  testWidgets('large mobile viewport renders without overflow', (tester) async {
    const viewport = Size(412, 915);
    await pumpNouraApp(tester, viewport: viewport);

    expect(tester.takeException(), isNull);
    expectNavigationLabelsInsideViewport(tester, viewport: viewport);
    final frame = tester.getSize(
      find.byKey(const ValueKey('noura-responsive-frame')),
    );
    expect(frame.width, 412);
  });

  testWidgets('bottom navigation respects a gesture-navigation safe inset', (
    tester,
  ) async {
    const viewport = Size(390, 844);
    const bottomSafeInset = 34.0;
    await pumpNouraApp(
      tester,
      viewport: viewport,
      bottomSafeInset: bottomSafeInset,
    );

    expect(tester.takeException(), isNull);
    expectNavigationLabelsInsideViewport(
      tester,
      viewport: viewport,
      bottomSafeInset: bottomSafeInset,
    );
    expect(
      tester.getSize(find.byType(NavigationBar)).height,
      AppSizes.navigationHeight + bottomSafeInset,
    );
    final addTarget = tester.getSize(
      find.byKey(const ValueKey('add-navigation-destination')),
    );
    expect(addTarget.width, greaterThanOrEqualTo(48));
    expect(addTarget.height, greaterThanOrEqualTo(48));
  });

  testWidgets('desktop viewport keeps a centered mobile-width app', (
    tester,
  ) async {
    await pumpNouraApp(tester, viewport: const Size(1440, 900));

    expect(tester.takeException(), isNull);
    expectNavigationLabelsInsideViewport(
      tester,
      viewport: const Size(1440, 900),
    );
    final frame = tester.getSize(
      find.byKey(const ValueKey('noura-responsive-frame')),
    );
    expect(frame.width, 480);
    expect(
      tester.getCenter(find.byKey(const ValueKey('noura-responsive-frame'))).dx,
      720,
    );
  });
}
