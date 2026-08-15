import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/core/theme/app_colors.dart';

void main() {
  Future<GoRouter> pumpNouraApp(
    WidgetTester tester, {
    Size viewport = const Size(390, 844),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final router = createAppRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(NouraApp(router: router));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('NouraApp starts with the dark theme and app shell', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    final context = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(Theme.of(context).scaffoldBackgroundColor, AppColors.background);
    expect(find.text('Today foundation ready'), findsOneWidget);
  });

  testWidgets('app shell shows every main navigation destination', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    expect(find.text('Today'), findsWidgets);
    expect(find.text('Diary'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('main destinations open their placeholder pages', (tester) async {
    await pumpNouraApp(tester);

    await tester.tap(find.text('Diary'));
    await tester.pumpAndSettle();
    expect(find.text('Diary foundation ready'), findsOneWidget);

    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('Progress foundation ready'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Profile foundation ready'), findsOneWidget);

    await tester.tap(find.text('Today').last);
    await tester.pumpAndSettle();
    expect(find.text('Today foundation ready'), findsOneWidget);
  });

  testWidgets('central Add opens its placeholder and back restores the shell', (
    tester,
  ) async {
    await pumpNouraApp(tester);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add food foundation ready'), findsOneWidget);
    expect(find.text('Today'), findsNothing);

    await tester.tap(find.text('Back to app'));
    await tester.pumpAndSettle();
    expect(find.text('Today foundation ready'), findsOneWidget);
    expect(find.text('Today'), findsWidgets);
  });

  testWidgets('mobile viewport renders without overflow', (tester) async {
    await pumpNouraApp(tester, viewport: const Size(360, 800));

    expect(tester.takeException(), isNull);
    final frame = tester.getSize(
      find.byKey(const ValueKey('noura-responsive-frame')),
    );
    expect(frame.width, 360);
  });

  testWidgets('large mobile viewport renders without overflow', (tester) async {
    await pumpNouraApp(tester, viewport: const Size(412, 915));

    expect(tester.takeException(), isNull);
    final frame = tester.getSize(
      find.byKey(const ValueKey('noura-responsive-frame')),
    );
    expect(frame.width, 412);
  });

  testWidgets('desktop viewport keeps a centered mobile-width app', (
    tester,
  ) async {
    await pumpNouraApp(tester, viewport: const Size(1440, 900));

    expect(tester.takeException(), isNull);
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
