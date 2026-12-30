import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/core/widgets/noura_mascot_stage.dart';
import 'package:noura/core/widgets/noura_scene_background.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/shell/presentation/account_page.dart';

import 'helpers/auth_fakes.dart';

const _capturePhase = String.fromEnvironment('NOURA_UI_1C_CAPTURE');
bool _fontsLoaded = false;

Future<void> _loadLocalFonts() async {
  if (_capturePhase.isEmpty || _fontsLoaded) return;
  await TestWidgetsFlutterBinding.instance.runAsync(() async {
    final fontFiles = [
      for (final name in ['segoeui', 'seguisb', 'segoeuib'])
        File('C:/Windows/Fonts/$name.ttf'),
    ].where((file) => file.existsSync()).toList();
    if (fontFiles.isNotEmpty) {
      final bytes = [
        for (final file in fontFiles)
          file.readAsBytesSync().buffer.asByteData(),
      ];
      for (final alias in ['Roboto', 'Ahem', 'Segoe UI']) {
        final loader = FontLoader(alias);
        for (final data in bytes) {
          loader.addFont(Future.value(data));
        }
        await loader.load();
      }
    }
    final iconCandidates = [
      File(
        'C:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
      File(
        'C:/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      ),
    ];
    for (final iconFile in iconCandidates) {
      if (iconFile.existsSync()) {
        final loader = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(iconFile.readAsBytesSync().buffer.asByteData()),
          );
        await loader.load();
        break;
      }
    }
    _fontsLoaded = true;
  });
}

Future<void> _saveShot(WidgetTester tester, String suffix) async {
  if (_capturePhase.isEmpty) return;
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final area =
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  await tester.runAsync(() async {
    final image = await layer.toImage(area, pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = Directory('build/ui-1c')..createSync(recursive: true);
      File(
        '${out.path}/${_capturePhase}_$suffix.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<void> _pumpIntro(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  await _loadLocalFonts();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  if (textScale != 1.0) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (disableAnimations) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final auth = FakeAuthenticationGateway();
  final router = createAppRouter(initialLocation: AppRoutes.introPath);
  addTearDown(() async {
    router.dispose();
    await auth.dispose();
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [authenticationGatewayProvider.overrideWithValue(auth)],
      child: NouraApp(router: router),
    ),
  );
  if (_capturePhase.isNotEmpty) {
    final context = tester.element(find.byType(Scaffold).first);
    await tester.runAsync(() async {
      for (final asset in [
        NouraBackgroundAssets.introWelcome,
        NouraBackgroundAssets.introNutrition,
        NouraBackgroundAssets.introProgress,
        NouraMascotAssets.mainHero,
        NouraMascotAssets.presentingNutrition,
        NouraMascotAssets.celebratingProgress,
      ]) {
        await precacheImage(AssetImage(asset), context);
      }
    });
  }
  await tester.pumpAndSettle();
}

Future<({FakeAuthenticationGateway auth, FakeProfileGateway profile})>
_pumpProfile(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  String nickname = 'Minh Anh',
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  await _loadLocalFonts();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  if (textScale != 1.0) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (disableAnimations) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final auth = FakeAuthenticationGateway(
    session: const AuthUserSession(userId: 'synth-1c-user'),
    onboardingComplete: true,
  )..nickname = nickname;
  final profile = FakeProfileGateway();
  final container = ProviderContainer(
    overrides: [
      authenticationGatewayProvider.overrideWithValue(auth),
      profileGatewayProvider.overrideWithValue(profile),
    ],
  );
  final router = createAppRouter(
    initialLocation: AppRoutes.profilePath,
    readAuth: () {
      final state = container.read(authControllerProvider);
      return state.session.status == AuthStatus.bootstrapping
          ? const AuthViewState(
              session: AuthSessionState(
                status: AuthStatus.signedInComplete,
                userId: 'synth-1c-user',
              ),
            )
          : state;
    },
  );
  addTearDown(() async {
    router.dispose();
    container.dispose();
    await auth.dispose();
  });

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: NouraApp(router: router),
    ),
  );
  await tester.pumpAndSettle();
  return (auth: auth, profile: profile);
}

void main() {
  group('NOURA-UI-1C visual capture', () {
    for (final width in [320.0, 390.0, 480.0]) {
      testWidgets('captures Intro page 1 at ${width.toInt()} px', (
        tester,
      ) async {
        await _pumpIntro(tester, size: Size(width, 844));
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'intro_0_${width.toInt()}');
      });

      testWidgets('captures Profile at ${width.toInt()} px', (tester) async {
        await _pumpProfile(tester, size: Size(width, 844));
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'profile_${width.toInt()}');
      });
    }

    testWidgets('captures Intro slides 2 and 3 at 390 px', (tester) async {
      await _pumpIntro(tester, size: const Size(390, 844));
      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pumpAndSettle();
      await _saveShot(tester, 'intro_1_390');

      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pumpAndSettle();
      await _saveShot(tester, 'intro_2_390');
      expect(tester.takeException(), isNull);
    });

    testWidgets('captures Profile with long name and 1.5x text at 320 px', (
      tester,
    ) async {
      await _pumpProfile(
        tester,
        size: const Size(320, 740),
        nickname: 'Nguyễn Trần Minh Anh Khoa',
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'profile_long_large_320');
    });

    testWidgets('captures Intro with 1.5x text at 320 px', (tester) async {
      await _pumpIntro(tester, size: const Size(320, 740), textScale: 1.5);
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'intro_large_320');
      for (var page = 0; page < 3; page++) {
        final action = find.byKey(const Key('intro-continue'));
        if (_capturePhase.isEmpty) {
          // The test fallback font has wide square glyphs. Verify scroll access too.
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
        }
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.getBottomRight(action).dy, lessThanOrEqualTo(740));
        if (page < 2) {
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(find.byKey(Key('intro-title-${page + 1}')), findsOneWidget);
        }
      }
    });

    testWidgets('captures reduced-motion Intro jump at 390 px', (tester) async {
      await _pumpIntro(
        tester,
        size: const Size(390, 844),
        disableAnimations: true,
      );
      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'reduced_motion_intro_390');
    });
  });

  group('NOURA-UI-1C Intro behavior, motion & a11y', () {
    testWidgets(
      'guides beginners across 3 steps and switches final CTA to Bắt đầu',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await _pumpIntro(tester);

          expect(find.text('Bước 1/3 · Khởi đầu'), findsOneWidget);
          expect(find.text('Mục tiêu'), findsOneWidget);
          expect(find.text('Tiếp tục'), findsOneWidget);
          expect(find.byKey(const Key('intro-skip')), findsOneWidget);
          expect(
            tester.getSize(find.byKey(const Key('intro-skip'))).height,
            greaterThanOrEqualTo(48),
          );
          expect(
            tester.getSize(find.byKey(const Key('intro-continue'))).height,
            greaterThanOrEqualTo(48),
          );

          await tester.tap(find.byKey(const Key('intro-continue')));
          await tester.pumpAndSettle();
          expect(find.text('Bước 2/3 · Dinh dưỡng'), findsOneWidget);
          expect(find.text('Năng lượng'), findsOneWidget);
          expect(find.text('Tiếp tục'), findsOneWidget);

          await tester.tap(find.byKey(const Key('intro-continue')));
          await tester.pumpAndSettle();
          expect(find.text('Bước 3/3 · Giai đoạn'), findsOneWidget);
          expect(find.text('Tổng kết giai đoạn'), findsOneWidget);
          expect(find.text('Bắt đầu'), findsOneWidget);
          expect(find.bySemanticsLabel('Trang 3 trên 3'), findsOneWidget);

          await tester.tap(find.byKey(const Key('intro-continue')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('get-started')), findsOneWidget);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('ignores rapid double-tap while animating to next slide', (
      tester,
    ) async {
      await _pumpIntro(tester);

      final primaryButton = tester.widget<NouraPrimaryButton>(
        find.byKey(const Key('intro-continue')),
      );
      primaryButton.onPressed!.call();
      await tester.pump(const Duration(milliseconds: 24));
      primaryButton.onPressed!.call();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('intro-title-1')), findsOneWidget);
      expect(find.byKey(const Key('intro-title-2')), findsNothing);
    });

    testWidgets('jumps pages immediately when reduced motion is enabled', (
      tester,
    ) async {
      await _pumpIntro(tester, disableAnimations: true);

      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pump();
      expect(find.byKey(const Key('intro-title-1')), findsOneWidget);

      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pump();
      expect(find.byKey(const Key('intro-title-2')), findsOneWidget);
      expect(find.text('Bắt đầu'), findsOneWidget);
    });

    testWidgets('skip action opens gateway cleanly from any slide', (
      tester,
    ) async {
      await _pumpIntro(tester);
      await tester.tap(find.byKey(const Key('intro-continue')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('intro-skip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('get-started')), findsOneWidget);
    });
  });

  group('NOURA-UI-1C Profile hierarchy, terminology & flows', () {
    testWidgets(
      'uses unified Tổng kết giai đoạn label and consistent section dividers',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await _pumpProfile(tester);

          expect(find.text('Hồ sơ cá nhân'), findsOneWidget);
          expect(find.text('Minh Anh'), findsOneWidget);
          expect(find.text('Nhật ký bữa ăn'), findsOneWidget);
          expect(find.text('Tập luyện'), findsOneWidget);
          expect(find.text('Tổng kết giai đoạn'), findsOneWidget);
          expect(find.text('Tổng kết tiến trình'), findsNothing);
          expect(find.text('Múi giờ tập luyện'), findsOneWidget);
          expect(find.text('Đăng xuất'), findsOneWidget);

          final dividers = tester.widgetList<Divider>(find.byType(Divider));
          expect(dividers, hasLength(3));
          expect(find.text('Giao diện'), findsOneWidget);
          for (final divider in dividers) {
            expect(divider.indent, 68);
            expect(divider.endIndent, 16);
          }

          expect(
            tester.getSize(find.byKey(const Key('profile-edit'))).height,
            greaterThanOrEqualTo(48),
          );
          expect(
            tester.getSize(find.byKey(const Key('profile-sign-out'))).height,
            greaterThanOrEqualTo(48),
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('profile-sign-out')))
                .label,
            'Đăng xuất',
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'renders 24-char Vietnamese name cleanly without horizontal squishing at 320 px and 1.5x scale',
      (tester) async {
        const longName = 'Nguyễn Trần Minh Anh Khoa';
        await _pumpProfile(
          tester,
          size: const Size(320, 740),
          nickname: longName,
          textScale: 1.5,
        );

        expect(tester.takeException(), isNull);
        final nameFinder = find.text(longName);
        expect(nameFinder, findsOneWidget);
        expect(tester.getSize(nameFinder).width, greaterThanOrEqualTo(200));
        expect(
          tester.getSize(find.byKey(const Key('profile-edit'))).height,
          greaterThanOrEqualTo(48),
        );
      },
    );

    testWidgets('edits display name with validation and shows feedback', (
      tester,
    ) async {
      final gateways = await _pumpProfile(tester, nickname: 'Minh Anh');

      await tester.tap(find.byKey(const Key('profile-edit')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('profile-name')), 'A');
      await tester.tap(find.text('Lưu tên'));
      await tester.pumpAndSettle();
      expect(find.text('Sửa tên hiển thị'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('profile-name')), 'Lan Chi');
      await tester.tap(find.text('Lưu tên'));
      await tester.pumpAndSettle();

      expect(gateways.profile.submittedNickname, 'Lan Chi');
      expect(find.text('Lan Chi'), findsOneWidget);
      expect(find.text('Đã cập nhật tên hiển thị.'), findsOneWidget);
    });

    testWidgets('restricted mode hides edit and sections but keeps sign-out', (
      tester,
    ) async {
      final auth = FakeAuthenticationGateway(
        session: const AuthUserSession(userId: 'synth-1c-restricted'),
        onboardingComplete: true,
      )..nickname = 'Minh Anh';
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authenticationGatewayProvider.overrideWithValue(auth)],
          child: MaterialApp(
            theme: NouraTheme.light,
            home: const AccountPage(restricted: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Minh Anh'), findsOneWidget);
      expect(find.byKey(const Key('profile-edit')), findsNothing);
      expect(find.text('Hoạt động của bạn'), findsNothing);
      expect(find.text('Cài đặt'), findsNothing);
      expect(find.byKey(const Key('profile-sign-out')), findsOneWidget);
    });

    testWidgets('signs out and navigates to welcome', (tester) async {
      final gateways = await _pumpProfile(tester);

      final signOutFinder = find.byKey(const Key('profile-sign-out'));
      await tester.ensureVisible(signOutFinder);
      await tester.tap(signOutFinder);
      await tester.pumpAndSettle();

      expect(gateways.auth.signOutCalls, 1);
      expect(find.byKey(const Key('get-started')), findsOneWidget);
    });
  });
}
