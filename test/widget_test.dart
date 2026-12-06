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

void main() {
  Future<GoRouter> pumpNouraApp(
    WidgetTester tester, {
    Size viewport = const Size(390, 844),
    double bottomSafeInset = 0,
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
    const labels = ['Today', 'Diary', 'Add', 'Progress', 'Profile'];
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

    final addRect = labelRects['Add']!;
    for (final peer in ['Today', 'Diary']) {
      expect(
        (addRect.top - labelRects[peer]!.top).abs(),
        lessThanOrEqualTo(1),
        reason: 'Add must align with a single-line peer: $labelRects',
      );
    }
  }

  testWidgets('NouraApp starts with the light theme and app shell', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    final context = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(context).brightness, Brightness.light);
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
    expect(find.text('Today'), findsWidgets);
    expect(find.text('Diary'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
  });

  testWidgets(
    'nutrition destinations and remaining placeholders open correctly',
    (tester) async {
      await pumpNouraApp(tester);

      await tester.tap(find.text('Diary'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nutrition-diary-page')), findsOneWidget);

      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
      expect(find.text('Progress foundation ready'), findsOneWidget);

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Profile foundation ready'), findsOneWidget);

      await tester.tap(find.text('Today').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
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

    await tester.tap(find.text('Diary'));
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

      await tester.tap(find.text('Diary'));
      await tester.pump(const Duration(milliseconds: 24));
      await tester.tap(find.text('Progress'));
      await tester.pump(const Duration(milliseconds: 24));
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        4,
      );
      expect(find.text('Profile foundation ready'), findsOneWidget);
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
    await tester.tap(find.text('Diary'));
    await tester.pumpAndSettle();
    final offstageToday = find.byKey(
      const Key('nutrition-today-page'),
      skipOffstage: false,
    );
    expect(offstageToday, findsOneWidget);
    expect(tester.element(offstageToday), same(originalElement));

    await tester.tap(find.text('Today').last);
    await tester.pumpAndSettle();
    expect(tester.element(todayText), same(originalElement));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add and Back preserve the selected tab after switching', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-add-page')), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Progress foundation ready'), findsOneWidget);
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

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-add-page')), findsOneWidget);
    expect(find.text('Today'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    expect(find.text('Today'), findsWidgets);
  });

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
