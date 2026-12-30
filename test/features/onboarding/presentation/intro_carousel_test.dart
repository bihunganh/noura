import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_mascot_stage.dart';
import 'package:noura/core/widgets/noura_scene_background.dart';

import '../../../helpers/m6_capture.dart';

void main() {
  String mascotAsset(WidgetTester tester, String page) {
    final image = find
        .descendant(
          of: find.byKey(Key('intro-mascot-$page')),
          matching: find.byType(Image),
        )
        .first;
    final provider = tester.widget<Image>(image).image;
    // The fixed 390 x 844 viewport uses the size-aware decode path.
    expect(provider, isA<ResizeImage>());
    final sized = provider as ResizeImage;
    expect(sized.width, greaterThanOrEqualTo(tester.getSize(image).width));
    expect(sized.height, isNull);
    return (sized.imageProvider as AssetImage).assetName;
  }

  Future<void> pumpIntro(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final router = createAppRouter(initialLocation: AppRoutes.introPath);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          theme: NouraTheme.light,
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('intro pages use approved scenes, paging, and page semantics', (
    tester,
  ) async {
    await pumpIntro(tester);

    expect(find.text('Chào bạn đến với NOURA'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('noura-scene-${NouraBackgroundAssets.introWelcome}'),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Trang 1 trên 3'), findsOneWidget);
    expect(find.byKey(const Key('noura-wordmark')), findsWidgets);
    expect(mascotAsset(tester, 'welcome'), NouraMascotAssets.mainHero);
    expect(
      find.descendant(
        of: find.byKey(const Key('intro-bubble-welcome')),
        matching: find.text('Chào bạn!'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('intro-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Hiểu rõ bữa ăn'), findsOneWidget);
    expect(find.text('Ăn ngon nhé!'), findsOneWidget);
    for (final nutrient in ['Calo', 'Đạm', 'Tinh bột']) {
      expect(find.text(nutrient), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Trang 2 trên 3'), findsOneWidget);
    expect(find.byKey(const Key('intro-board-nutrition')), findsOneWidget);
    expect(
      mascotAsset(tester, 'nutrition'),
      NouraMascotAssets.presentingNutrition,
    );
    expect(
      tester.getCenter(find.byKey(const Key('intro-board-nutrition'))).dx,
      lessThan(
        tester.getCenter(find.byKey(const Key('intro-mascot-nutrition'))).dx,
      ),
    );

    await tester.tap(find.byKey(const Key('intro-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Nhìn lại tiến trình'), findsOneWidget);
    expect(find.text('Từng bước nhé!'), findsOneWidget);
    expect(find.text('Tiến trình'), findsOneWidget);
    expect(find.bySemanticsLabel('Trang 3 trên 3'), findsOneWidget);
    expect(find.byKey(const Key('intro-board-progress')), findsOneWidget);
    expect(
      mascotAsset(tester, 'progress'),
      NouraMascotAssets.celebratingProgress,
    );
    expect(
      tester.getCenter(find.byKey(const Key('intro-board-progress'))).dx,
      greaterThan(
        tester.getCenter(find.byKey(const Key('intro-mascot-progress'))).dx,
      ),
    );
  });

  testWidgets('intro card excludes CTA and keeps the visual hierarchy', (
    tester,
  ) async {
    await pumpIntro(tester);

    final card = find.byKey(const Key('intro-card-0'));
    final continueButton = find.byKey(const Key('intro-continue'));
    final mascot = find.byKey(const Key('intro-mascot-welcome')).first;
    final wordmark = find.byKey(const Key('noura-wordmark')).first;
    final viewportCenter = tester.view.physicalSize.width / 2;

    expect(
      find.descendant(of: card, matching: find.byType(FilledButton)),
      findsNothing,
    );
    expect(
      tester.getTopLeft(continueButton).dy,
      greaterThan(tester.getBottomLeft(card).dy),
    );
    expect(tester.getSize(mascot).width, greaterThan(330));
    expect(
      tester.getBottomLeft(wordmark).dy,
      lessThan(tester.getTopLeft(card).dy),
    );
    expect(tester.getCenter(card).dx, closeTo(viewportCenter, 0.5));
    expect(tester.getCenter(continueButton).dx, closeTo(viewportCenter, 0.5));
  });

  testWidgets('Skip opens gateway and Back returns to the intro', (
    tester,
  ) async {
    await pumpIntro(tester);

    await tester.tap(find.byKey(const Key('intro-skip')));
    await tester.pumpAndSettle();
    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Chào bạn đến với NOURA'), findsOneWidget);
    await tester.tap(find.byKey(const Key('intro-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Hiểu rõ bữa ăn'), findsOneWidget);
  });

  testWidgets('system Back moves to the previous carousel page', (
    tester,
  ) async {
    await pumpIntro(tester);
    await tester.tap(find.byKey(const Key('intro-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Hiểu rõ bữa ăn'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Chào bạn đến với NOURA'), findsOneWidget);
  });

  testWidgets('final intro action opens Get Started only once', (tester) async {
    await pumpIntro(tester);
    for (var page = 0; page < 3; page++) {
      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pumpAndSettle();
    }

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.byKey(const Key('welcome-content-card')), findsOneWidget);
  });

  for (final configuration in <({Size size, double scale})>[
    (size: const Size(320, 568), scale: 2.0),
    (size: const Size(360, 640), scale: 1.6),
    (size: const Size(360, 800), scale: 1.5),
    (size: const Size(390, 844), scale: 1.6),
    (size: const Size(412, 915), scale: 1.5),
    (size: const Size(432, 960), scale: 1.6),
    (size: const Size(844, 390), scale: 1.5),
    (size: const Size(1200, 900), scale: 1.6),
  ]) {
    testWidgets(
      'intro remains scrollable at ${configuration.size} and ${configuration.scale}x text',
      (tester) async {
        await pumpIntro(
          tester,
          size: configuration.size,
          textScale: configuration.scale,
        );

        const compositions = ['welcome', 'nutrition', 'progress'];
        for (var page = 0; page < compositions.length; page++) {
          final continueButton = find.byKey(const Key('intro-continue'));
          final card = find.byKey(Key('intro-card-$page'));
          await tester.ensureVisible(continueButton);
          await tester.pumpAndSettle();
          expect(continueButton, findsOneWidget);
          expect(
            find.byKey(Key('intro-mascot-${compositions[page]}')),
            findsOneWidget,
          );
          expect(
            tester.getSize(continueButton).height,
            greaterThanOrEqualTo(48),
          );
          final cardRect = tester.getRect(card);
          final buttonRect = tester.getRect(continueButton);
          expect(cardRect.left, greaterThanOrEqualTo(0));
          expect(cardRect.right, lessThanOrEqualTo(configuration.size.width));
          expect(buttonRect.left, greaterThanOrEqualTo(0));
          expect(buttonRect.right, lessThanOrEqualTo(configuration.size.width));
          expect(buttonRect.top, greaterThanOrEqualTo(cardRect.bottom));
          expect(tester.takeException(), isNull);
          await tester.tap(continueButton);
          await tester.pumpAndSettle();
        }

        await tester.ensureVisible(find.byKey(const Key('welcome-sign-in')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('get-started')), findsOneWidget);
        expect(find.byKey(const Key('welcome-sign-in')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('welcome-content-card')),
            matching: find.byKey(const Key('get-started')),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('mobile introduction, scenes and welcome actions', (
    tester,
  ) async {
    await loadM6Fonts();
    await pumpIntro(tester, size: const Size(360, 780));
    for (var page = 0; page < 3; page++) {
      expect(find.byKey(Key('intro-title-$page')), findsOneWidget);
      await captureM6(tester, 'intro-$page');
      await tester.ensureVisible(find.byKey(const Key('intro-continue')));
      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('get-started')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await captureM6(tester, 'welcome');
  });
}
