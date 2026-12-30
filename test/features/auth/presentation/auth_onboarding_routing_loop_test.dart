import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/core/errors/safe_error_mapper.dart';
import 'package:noura/core/widgets/noura_mascot_stage.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';
import 'package:noura/features/profile/application/nickname_draft_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../helpers/auth_fakes.dart';
import '../../../helpers/m6_capture.dart';

void main() {
  late FakeAuthenticationGateway authentication;
  late FakeOnboardingPersistenceGateway persistence;
  late FakeProfileGateway profile;
  late ProviderContainer container;

  setUp(() {
    authentication = FakeAuthenticationGateway();
    persistence = FakeOnboardingPersistenceGateway();
    profile = FakeProfileGateway();
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(authentication),
        onboardingPersistenceGatewayProvider.overrideWithValue(persistence),
        profileGatewayProvider.overrideWithValue(profile),
        authSignInTimeoutProvider.overrideWithValue(
          const Duration(milliseconds: 100),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await authentication.dispose();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NouraApp()),
    );
    await tester.pumpAndSettle();
    // These tests exercise the existing gateway/auth lifecycle. The intro has
    // its own routing suite, so enter the gateway deterministically here.
    if (find.byKey(const Key('intro-skip')).evaluate().isNotEmpty) {
      final context = tester.element(find.byType(Scaffold).first);
      GoRouter.of(context).go(AppRoutes.welcomePath);
      await tester.pumpAndSettle();
    }
  }

  void seedPlan() {
    container.read(nicknameDraftControllerProvider.notifier).update('Alex');
    final onboarding = container.read(onboardingControllerProvider.notifier);
    onboarding.selectWeightGoal(WeightGoal.maintainWeight);
    onboarding.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 29,
      heightCm: 164.5,
      currentWeightKg: 67.4,
      targetWeightKg: null,
    );
    onboarding.selectActivity(ActivityLevel.moderate);
  }

  void goTo(WidgetTester tester, String location) {
    final context = tester.element(find.byType(Scaffold).first);
    GoRouter.of(context).go(location);
  }

  GoRouter routerFor(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byType(Scaffold).first));

  void expectLocation(WidgetTester tester, String path) {
    expect(routerFor(tester).routeInformationProvider.value.uri.path, path);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openSignIn(WidgetTester tester) async {
    await tapVisible(tester, find.text('Đăng nhập'));
    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
    expect(
      find.byKey(const ValueKey(NouraMascotAssets.encouraging)),
      findsOneWidget,
    );
  }

  Future<void> openGoalFromSignIn(WidgetTester tester) async {
    await openSignIn(tester);
    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('nickname-input')), 'Alex');
    await tapVisible(tester, find.byKey(const Key('nickname-continue')));
    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
  }

  Future<void> selectGoalAndContinue(WidgetTester tester) async {
    await tapVisible(tester, find.text('Giữ cân'));
    await tapVisible(tester, find.text('Tiếp tục'));
    expect(find.text('Chỉ số cơ thể của bạn'), findsOneWidget);
  }

  Future<void> submitSignIn(
    WidgetTester tester, {
    String email = 'synthetic@example.com',
  }) async {
    await tester.enterText(find.byKey(const Key('auth-email')), email);
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tapVisible(tester, find.text('Đăng nhập'));
  }

  Finder editableFor(Key key) =>
      find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

  testWidgets(
    'session loss clears mounted body inputs and account B starts blank',
    (tester) async {
      authentication.session = const AuthUserSession(userId: 'A');
      await pumpApp(tester);
      seedPlan();
      goTo(tester, AppRoutes.bodyPath);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<EditableText>(find.byType(EditableText))
            .any((field) => field.controller.text == '29'),
        isTrue,
      );
      await tapVisible(tester, find.byKey(const Key('age-field')));
      expect(find.byType(CupertinoPicker), findsWidgets);
      authentication.emit(null);
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoPicker), findsNothing);
      expect(tester.takeException(), isNull);
      authentication.emit(const AuthUserSession(userId: 'B'));
      await tester.pumpAndSettle();
      container
          .read(onboardingControllerProvider.notifier)
          .selectWeightGoal(WeightGoal.maintainWeight);
      goTo(tester, AppRoutes.bodyPath);
      await tester.pumpAndSettle();
      final inputs = tester.widgetList<EditableText>(find.byType(EditableText));
      expect(inputs.length, greaterThanOrEqualTo(3));
      expect(inputs.every((field) => field.controller.text.isEmpty), isTrue);
      expect(persistence.calls, 0);
    },
  );

  testWidgets('expired owner cannot leave unsaved nickname in mounted form', (
    tester,
  ) async {
    authentication.nickname = null;
    authentication.session = const AuthUserSession(userId: 'A');
    await pumpApp(tester);
    const input = Key('nickname-input');
    await tester.enterText(find.byKey(input), 'Alpha');
    authentication.emit(null);
    await tester.pumpAndSettle();
    authentication.emit(const AuthUserSession(userId: 'B'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(editableFor(input)).controller.text,
      isEmpty,
    );
    expect(profile.calls, 0);
  });

  testWidgets('signed-out plan CTA preserves draft and opens Sign Up', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));

    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
    final router = GoRouter.of(tester.element(find.byType(Scaffold)));
    expect(router.canPop(), isTrue);
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.signUpPath,
    );
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
    expect(persistence.calls, 0);
  });

  testWidgets('Sign Up onscreen Back returns to Daily Plan with draft', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
  });

  testWidgets('browser Back from Sign Up returns to Daily Plan', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
  });

  testWidgets('Sign Up to Sign In Back restores Sign Up and draft', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tapVisible(tester, find.text('Đã có tài khoản? Đăng nhập'));

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();
    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);

    await tapVisible(tester, find.byKey(const Key('auth-back')));
    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
  });

  testWidgets('browser Back from Sign In opened by Sign Up restores Sign Up', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tapVisible(tester, find.text('Đã có tài khoản? Đăng nhập'));

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
  });

  testWidgets('Welcome Sign In onscreen Back returns to Welcome', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
  });

  testWidgets('Welcome Sign In browser Back returns to Welcome', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
  });

  testWidgets('Backspace edits password without navigating back', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();

    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(editableFor(const Key('auth-password')))
          .controller
          .text,
      'password',
    );
  });

  testWidgets('deep-linked Sign In Back uses Welcome fallback', (tester) async {
    await pumpApp(tester);
    goTo(tester, '/auth/sign-in');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deep-linked Sign Up without a draft resumes at nickname', (
    tester,
  ) async {
    await pumpApp(tester);
    goTo(tester, '/auth/sign-up');
    await tester.pumpAndSettle();

    expect(find.text('Lưu kế hoạch của bạn'), findsNothing);
    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deep-linked valid Sign Up Back falls back to Daily Plan', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/auth/sign-up');
    await tester.pumpAndSettle();
    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
  });

  testWidgets(
    'signed-in incomplete plan CTA completes once and reaches Today',
    (tester) async {
      authentication.session = const AuthUserSession(userId: 'user-1');
      authentication.profileStatus = OnboardingProfileStatus.incomplete;
      seedPlan();
      await pumpApp(tester);
      goTo(tester, '/onboarding/plan');
      await tester.pumpAndSettle();

      expect(find.text('Lưu kế hoạch'), findsOneWidget);
      expect(find.text('Lưu kế hoạch của bạn'), findsNothing);
      await tapVisible(tester, find.text('Lưu kế hoạch'));

      expect(persistence.calls, 1);
      expect(
        container.read(authControllerProvider).session.status,
        AuthStatus.signedInComplete,
      );
      expect(container.read(onboardingControllerProvider).isCompleted, isTrue);
      expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    },
  );

  testWidgets('double tap cannot duplicate incomplete-user completion', (
    tester,
  ) async {
    authentication.session = const AuthUserSession(userId: 'user-1');
    authentication.profileStatus = OnboardingProfileStatus.incomplete;
    final delayed = persistence.delayNextCompletion();
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();

    final button = find.text('Lưu kế hoạch');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();

    expect(persistence.calls, 1);
    expect(container.read(authControllerProvider).isSubmitting, isTrue);
    delayed.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
  });

  testWidgets('completion failure preserves plan and retry succeeds', (
    tester,
  ) async {
    authentication.session = const AuthUserSession(userId: 'user-1');
    authentication.profileStatus = OnboardingProfileStatus.incomplete;
    persistence.nextError = Exception('raw persistence detail');
    seedPlan();
    final originalPlan = container.read(onboardingControllerProvider).dailyPlan;
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('Lưu kế hoạch'));

    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(
      find.byKey(const Key('onboarding-persistence-error')),
      findsOneWidget,
    );
    expect(find.textContaining('raw persistence detail'), findsNothing);
    expect(
      container.read(onboardingControllerProvider).dailyPlan,
      originalPlan,
    );
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
    expect(persistence.calls, 1);

    await tapVisible(tester, find.text('Lưu kế hoạch'));
    expect(persistence.calls, 2);
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
  });

  testWidgets(
    'Create an account from Sign In resets draft and starts nickname',
    (tester) async {
      seedPlan();
      await pumpApp(tester);
      await openSignIn(tester);

      await tapVisible(tester, find.text('Tạo tài khoản'));

      expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
      expect(find.text('Lưu kế hoạch của bạn'), findsNothing);
      expect(container.read(onboardingControllerProvider).dailyPlan, isNull);
      expect(container.read(nicknameDraftControllerProvider), isEmpty);
    },
  );

  testWidgets('Sign In account flow walks Goal Nickname Sign In on Back', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    await openGoalFromSignIn(tester);

    final router = GoRouter.of(tester.element(find.byType(Scaffold)));
    expect(router.canPop(), isTrue);
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.goalPath);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNull);
    await tapVisible(tester, find.byKey(const Key('onboarding-back')));

    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('nickname-back')));

    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.signInPath,
    );
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedOut,
    );
  });

  testWidgets('Sign In account flow browser Back walks through Nickname', (
    tester,
  ) async {
    await pumpApp(tester);
    await openGoalFromSignIn(tester);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
    expect(
      GoRouter.of(
        tester.element(find.byType(Scaffold)),
      ).routeInformationProvider.value.uri.path,
      AppRoutes.signInPath,
    );
  });

  testWidgets('Welcome Get Started Nickname onscreen Back restores Welcome', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapVisible(tester, find.text('Bắt đầu'));

    await tapVisible(tester, find.byKey(const Key('nickname-back')));

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(
      GoRouter.of(
        tester.element(find.byType(Scaffold)),
      ).routeInformationProvider.value.uri.path,
      AppRoutes.welcomePath,
    );
  });

  testWidgets('Welcome Get Started Nickname browser Back restores Welcome', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapVisible(tester, find.text('Bắt đầu'));

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sign In internal Back walks Body Goal Nickname Sign In', (
    tester,
  ) async {
    await pumpApp(tester);
    await openGoalFromSignIn(tester);
    await selectGoalAndContinue(tester);
    final selected = container.read(onboardingControllerProvider).goalSelection;

    await tapVisible(tester, find.byKey(const Key('onboarding-back')));
    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(
      container.read(onboardingControllerProvider).goalSelection,
      selected,
    );

    await tapVisible(tester, find.byKey(const Key('onboarding-back')));
    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(container.read(nicknameDraftControllerProvider), 'Alex');

    await tapVisible(tester, find.byKey(const Key('nickname-back')));
    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
    expect(
      container.read(onboardingControllerProvider).goalSelection,
      selected,
    );
  });

  testWidgets('Welcome internal Back walks Body Goal Welcome with draft', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapVisible(tester, find.text('Bắt đầu'));
    await tester.enterText(find.byKey(const Key('nickname-input')), 'Alex');
    await tapVisible(tester, find.byKey(const Key('nickname-continue')));
    await selectGoalAndContinue(tester);
    final selected = container.read(onboardingControllerProvider).goalSelection;

    await tapVisible(tester, find.byKey(const Key('onboarding-back')));
    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(
      container.read(onboardingControllerProvider).goalSelection,
      selected,
    );

    await tapVisible(tester, find.byKey(const Key('onboarding-back')));
    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(
      container.read(onboardingControllerProvider).goalSelection,
      selected,
    );

    await tapVisible(tester, find.byKey(const Key('nickname-back')));
    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
  });

  testWidgets('direct signed-out Goal Back falls back to nickname', (
    tester,
  ) async {
    await pumpApp(tester);
    goTo(tester, AppRoutes.goalPath);
    await tester.pumpAndSettle();
    expect(
      GoRouter.of(
        tester.element(find.byType(Scaffold)),
      ).routeInformationProvider.value.uri.path,
      AppRoutes.goalPath,
    );

    await tester.tap(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();

    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reloaded signed-out Goal Back uses nickname fallback', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final router = createAppRouter(
      initialLocation: AppRoutes.goalPath,
      readOnboarding: () => container.read(onboardingControllerProvider),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: NouraApp(router: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(router.canPop(), isFalse);
    await tester.tap(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();

    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.onboardingNicknamePath,
    );
  });

  testWidgets('signed-in incomplete Goal cannot Back into Sign In', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);
    authentication.profileStatus = OnboardingProfileStatus.incomplete;
    await submitSignIn(tester);

    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInIncomplete,
    );
    expect(
      GoRouter.of(
        tester.element(find.byType(Scaffold)),
      ).routeInformationProvider.value.uri.path,
      AppRoutes.goalPath,
    );
    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('onboarding-back')))
          .onPressed,
      isNull,
    );
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(find.text('Đăng xuất'), findsOneWidget);
    expect(
      GoRouter.of(
        tester.element(find.byType(Scaffold)),
      ).routeInformationProvider.value.uri.path,
      AppRoutes.goalPath,
    );
  });

  testWidgets('incomplete user can confirm sign out from onboarding', (
    tester,
  ) async {
    authentication.session = const AuthUserSession(userId: 'user-1');
    authentication.profileStatus = OnboardingProfileStatus.incomplete;
    seedPlan();
    await pumpApp(tester);

    await tester.tap(find.byKey(const Key('incomplete-onboarding-sign-out')));
    await tester.pumpAndSettle();
    expect(
      find.text('Thông tin thiết lập chưa lưu sẽ bị xóa.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng xuất'));
    await tester.pumpAndSettle();

    expect(authentication.signOutCalls, 1);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedOut,
    );
    expect(container.read(authControllerProvider).session.pendingEmail, isNull);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNull);
    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
  });

  testWidgets('missing profile is bootstrap failure with retry and sign out', (
    tester,
  ) async {
    authentication.session = const AuthUserSession(userId: 'user-1');
    authentication.profileStatus = OnboardingProfileStatus.missing;
    await pumpApp(tester);

    expect(find.text(AuthController.missingProfileMessage), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.text('Đăng xuất'), findsOneWidget);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.failure,
    );
  });

  testWidgets('persisted incomplete session settles at Goal without a cycle', (
    tester,
  ) async {
    authentication.session = const AuthUserSession(userId: 'user-1');
    authentication.profileStatus = OnboardingProfileStatus.incomplete;

    await pumpApp(tester);

    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fixing credentials clears inline errors without submitting', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);
    final email = find.byKey(const Key('auth-email'));
    await tester.enterText(email, 'm');
    await tester.pumpAndSettle();
    expect(find.text('Hãy nhập địa chỉ email hợp lệ.'), findsNothing);
    await tapVisible(tester, find.text('Đăng nhập'));
    expect(find.text('Hãy nhập địa chỉ email hợp lệ.'), findsOneWidget);
    await tester.enterText(email, 'minh@example.com');
    await tester.pumpAndSettle();
    expect(find.text('Hãy nhập địa chỉ email hợp lệ.'), findsNothing);
    expect(find.text('Mật khẩu phải có ít nhất 8 ký tự.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('auth-password')), 'synthetic');
    await tester.pumpAndSettle();
    expect(find.text('Mật khẩu phải có ít nhất 8 ký tự.'), findsNothing);
    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
  });

  testWidgets('invalid sign-in remains visible and loading ends', (
    tester,
  ) async {
    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);

    expect(find.text('Email hoặc mật khẩu không đúng.'), findsOneWidget);
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
  });

  testWidgets('four invalid sign-ins keep email, focus and password recovery', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );

    for (var attempt = 0; attempt < 4; attempt++) {
      authentication.nextError = const AuthFailure(
        'Email hoặc mật khẩu không đúng.',
      );
      await tester.enterText(
        find.byKey(const Key('auth-password')),
        'wrong-password-$attempt',
      );
      await tapVisible(tester, find.text('Đăng nhập'));

      expect(authentication.signInCalls, attempt + 1);
      expect(container.read(authControllerProvider).isSubmitting, isFalse);
      expect(find.text('Email hoặc mật khẩu không đúng.'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(editableFor(const Key('auth-email')))
            .controller
            .text,
        'synthetic@example.com',
      );
      final password = tester.widget<EditableText>(
        editableFor(const Key('auth-password')),
      );
      expect(password.controller.text, isEmpty);
      expect(password.focusNode.hasFocus, isTrue);
    }

    await tester.enterText(
      find.byKey(const Key('auth-password')),
      'correctable-password',
    );
    expect(
      tester
          .widget<EditableText>(editableFor(const Key('auth-password')))
          .controller
          .text,
      'correctable-password',
    );
    await tester.tap(find.byTooltip('Hiện mật khẩu'));
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(editableFor(const Key('auth-password')))
          .obscureText,
      isFalse,
    );
  });

  testWidgets('unknown AuthException and generic error restore the form', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );

    for (final error in <Object>[
      const AuthApiException(
        'raw unfamiliar detail',
        statusCode: '418',
        code: 'unfamiliar_code',
      ),
      Exception('raw generic detail'),
    ]) {
      authentication.nextError = error;
      await tester.enterText(
        find.byKey(const Key('auth-password')),
        'wrong-password',
      );
      await tapVisible(tester, find.text('Đăng nhập'));

      expect(container.read(authControllerProvider).isSubmitting, isFalse);
      expect(find.textContaining('raw'), findsNothing);
      expect(
        tester
            .widget<EditableText>(editableFor(const Key('auth-password')))
            .focusNode
            .hasFocus,
        isTrue,
      );
    }
  });

  testWidgets('synchronous gateway exception restores the form', (
    tester,
  ) async {
    authentication.nextSynchronousSignInError = StateError(
      'raw synchronous detail',
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);

    expect(container.read(authControllerProvider).isSubmitting, isFalse);
    expect(find.textContaining('raw synchronous detail'), findsNothing);
    expect(
      tester
          .widget<EditableText>(editableFor(const Key('auth-password')))
          .focusNode
          .hasFocus,
      isTrue,
    );
  });

  testWidgets('HTTP 429 restores form with sanitized rate-limit message', (
    tester,
  ) async {
    authentication.nextError = const AuthApiException(
      'Request rejected',
      statusCode: '429',
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);

    expect(
      find.text('Bạn đã thử quá nhiều lần. Vui lòng đợi rồi thử lại.'),
      findsOneWidget,
    );
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
    expect(
      tester
          .widget<EditableText>(editableFor(const Key('auth-password')))
          .focusNode
          .hasFocus,
      isTrue,
    );
  });

  testWidgets('sign-in timeout restores form and permits retry', (
    tester,
  ) async {
    authentication.delayNextSignIn();
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('auth-password')),
      'wrong-password',
    );
    await tester.tap(find.text('Đăng nhập'));
    await tester.pump();

    expect(container.read(authControllerProvider).isSubmitting, isTrue);
    await tester.pump(const Duration(milliseconds: 101));
    await tester.pumpAndSettle();

    expect(find.text(SafeErrorMapper.signInTimeoutMessage), findsOneWidget);
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
    expect(
      tester
          .widget<EditableText>(editableFor(const Key('auth-password')))
          .focusNode
          .hasFocus,
      isTrue,
    );

    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await tester.enterText(
      find.byKey(const Key('auth-password')),
      'another-password',
    );
    await tapVisible(tester, find.text('Đăng nhập'));
    expect(authentication.signInCalls, 2);
  });

  testWidgets('double click during active sign-in reaches gateway once', (
    tester,
  ) async {
    final delayed = authentication.delayNextSignIn();
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');

    final submit = find.text('Đăng nhập');
    await tester.tap(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(authentication.signInCalls, 1);

    delayed.complete(const AuthUserSession(userId: 'user-1'));
    await tester.pumpAndSettle();
    expect(authentication.signInCalls, 1);
  });

  testWidgets('repeated Enter during active sign-in reaches gateway once', (
    tester,
  ) async {
    final delayed = authentication.delayNextSignIn();
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(authentication.signInCalls, 1);

    delayed.complete(const AuthUserSession(userId: 'user-1'));
    await tester.pumpAndSettle();
    expect(authentication.signInCalls, 1);
  });

  testWidgets('late auth event after timeout resolves consistently', (
    tester,
  ) async {
    authentication.delayNextSignIn();
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.tap(find.text('Đăng nhập'));
    await tester.pump(const Duration(milliseconds: 101));
    await tester.pumpAndSettle();
    expect(find.text(SafeErrorMapper.signInTimeoutMessage), findsOneWidget);

    authentication.profileStatus = OnboardingProfileStatus.complete;
    authentication.emit(const AuthUserSession(userId: 'late-user'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    expect(container.read(authControllerProvider).errorMessage, isNull);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInComplete,
    );
  });

  Future<void> openRecovery(WidgetTester tester) async {
    authentication.nextError = const AuthFailure(
      'Chưa xác nhận.',
      emailUnconfirmed: true,
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);
    await tapVisible(tester, find.text('Nhập mã xác nhận'));
  }

  for (final withDraft in [false, true]) {
    testWidgets(
      'recovery flow from sign-in resolves the real profile, draft=$withDraft',
      (tester) async {
        if (withDraft) seedPlan();
        authentication.nickname = null;
        authentication.onboardingComplete = withDraft;
        if (withDraft) authentication.nickname = 'Existing';
        await openRecovery(tester);
        await tester.enterText(find.byKey(const Key('otp-code')), '123456');
        await tapVisible(tester, find.text('Xác nhận'));
        expect(authentication.verifyCalls, 1);
        expect(persistence.calls, 0);
        expect(profile.calls, 0);
        expect(
          find.byKey(
            Key(withDraft ? 'nutrition-today-page' : 'nickname-input'),
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('recovery flow Back goes to the sign-in form', (tester) async {
    await openRecovery(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expectLocation(tester, AppRoutes.signInPath);
    expect(container.read(authControllerProvider).session.pendingEmail, isNull);
  });

  testWidgets(
    'recovery flow no resend while verifying and no verify during resend',
    (tester) async {
      await openRecovery(tester);
      final controller = container.read(authControllerProvider.notifier);
      final resend = authentication.delayNextResend();
      final first = controller.resendOtp();
      await tester.pump();
      expect(await controller.verifyOtp('123456'), isFalse);
      expect(authentication.verifyCalls, 0);
      resend.complete();
      await first;
      await tester.pump(const Duration(seconds: 61));
      final delayed = authentication.delayNextVerify();
      final check = controller.verifyOtp('123456');
      await tester.pump();
      expect(await controller.resendOtp(), isFalse);
      expect(authentication.resendCalls, 1);
      delayed.completeError(const AuthFailure('Invalid'));
      await check;
      await tester.pumpAndSettle();
      expect(container.read(authControllerProvider).isSubmitting, isFalse);
      expect(container.read(authControllerProvider).isResending, isFalse);
    },
  );

  testWidgets(
    'recovery flow after confirmed signup retries save without asking for another code',
    (tester) async {
      seedPlan();
      await pumpApp(tester);
      final controller = container.read(authControllerProvider.notifier);
      controller.prepareOtpForEmail('test@example.org');
      goTo(tester, AppRoutes.otpPath);
      await tester.pumpAndSettle();
      persistence.nextError = Exception('offline');
      await tester.enterText(find.byKey(const Key('otp-code')), '123456');
      await tapVisible(tester, find.text('Xác nhận'));
      expect(find.byKey(const Key('otp-code')), findsNothing);
      expect(find.text('Gửi lại mã'), findsNothing);
      expect(await controller.resendOtp(), isFalse);
      expect(await controller.verifyOtp('123456'), isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expectLocation(tester, AppRoutes.planPath);
      expect(container.read(authControllerProvider).session.isSignedIn, isTrue);
      expect(
        container.read(authControllerProvider).session.pendingEmail,
        isNull,
      );
      await tapVisible(tester, find.text('Lưu kế hoạch'));
      expect(authentication.verifyCalls, 1);
      expect(profile.calls, 1);
      expect(persistence.calls, 2);
      expectLocation(tester, AppRoutes.todayPath);
    },
  );

  testWidgets(
    'recovery flow does not offer the old code after changing email',
    (tester) async {
      authentication.nextError = const AuthFailure(
        'Chưa xác nhận.',
        emailUnconfirmed: true,
      );
      await pumpApp(tester);
      await openSignIn(tester);
      await submitSignIn(tester);
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('auth-email')),
        'second@example.org',
      );
      await tester.pumpAndSettle();
      expect(find.text('Nhập mã xác nhận'), findsNothing);
      expect(find.byKey(const Key('auth-error')), findsNothing);
      expect(authentication.resendCalls, 0);
    },
  );

  testWidgets(
    'recovery flow keeps a verified session on retry after saving fails',
    (tester) async {
      seedPlan();
      await pumpApp(tester);
      final controller = container.read(authControllerProvider.notifier);
      controller.prepareOtpForEmail('test@example.org');
      goTo(tester, AppRoutes.otpPath);
      await tester.pumpAndSettle();
      persistence.nextError = Exception('offline');
      await tester.enterText(find.byKey(const Key('otp-code')), '123456');
      await tapVisible(tester, find.text('Xác nhận'));
      await tapVisible(tester, find.text('Thử lưu lại kế hoạch'));
      expect(authentication.verifyCalls, 1);
      expect(profile.calls, 1);
      expect(persistence.calls, 2);
      expectLocation(tester, AppRoutes.todayPath);
    },
  );

  testWidgets('unconfirmed sign-in remains visible with OTP recovery', (
    tester,
  ) async {
    authentication.nextError = const AuthFailure(
      'Hãy xác nhận email trước khi đăng nhập.',
      emailUnconfirmed: true,
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);

    expect(
      find.text('Hãy xác nhận email trước khi đăng nhập.'),
      findsOneWidget,
    );
    expect(find.text('Nhập mã xác nhận'), findsOneWidget);
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
  });

  testWidgets('onscreen Back and a fresh Sign In visit clear attempt error', (
    tester,
  ) async {
    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);
    expect(find.byKey(const Key('auth-error')), findsOneWidget);

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    expect(routerFor(tester).canPop(), isFalse);

    await openSignIn(tester);

    expect(find.byKey(const Key('auth-error')), findsNothing);
    expect(
      tester
          .widget<EditableText>(editableFor(const Key('auth-password')))
          .controller
          .text,
      isEmpty,
    );
  });

  testWidgets('browser Back and a fresh Sign In visit clear attempt error', (
    tester,
  ) async {
    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);
    expect(find.byKey(const Key('auth-error')), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    expect(routerFor(tester).canPop(), isFalse);

    await openSignIn(tester);

    expect(find.byKey(const Key('auth-error')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('browser Back is lifecycle-safe for all Sign In errors', (
    tester,
  ) async {
    await pumpApp(tester);
    final failures = <Object>[
      const AuthFailure(
        'Hãy xác nhận email trước khi đăng nhập.',
        emailUnconfirmed: true,
      ),
      const AuthApiException('Request rejected', statusCode: '429'),
      Exception('raw generic failure'),
    ];

    for (final failure in failures) {
      await openSignIn(tester);
      authentication.nextError = failure;
      await submitSignIn(tester);
      expect(find.byKey(const Key('auth-error')), findsOneWidget);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();

      expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
      expect(find.text('Chào mừng bạn trở lại'), findsNothing);
      expectLocation(tester, AppRoutes.welcomePath);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('browser Back is lifecycle-safe after Sign In timeout', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);
    authentication.delayNextSignIn();
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.tap(find.text('Đăng nhập'));
    await tester.pump(const Duration(milliseconds: 101));
    await tester.pumpAndSettle();
    expect(find.text(SafeErrorMapper.signInTimeoutMessage), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    expect(tester.takeException(), isNull);
  });

  testWidgets('browser Back during pending Sign In ignores late failure', (
    tester,
  ) async {
    final delayed = authentication.delayNextSignIn();
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.tap(find.text('Đăng nhập'));
    await tester.pump();

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expectLocation(tester, AppRoutes.welcomePath);

    delayed.completeError(const AuthFailure('Late browser failure.'));
    await tester.pumpAndSettle();
    await openSignIn(tester);

    expect(find.text('Late browser failure.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('generic Sign In failure leaves for Welcome in one Back', (
    tester,
  ) async {
    authentication.nextError = Exception('raw generic failure');
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);
    expect(find.byKey(const Key('auth-error')), findsOneWidget);

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expect(find.textContaining('raw generic'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    expect(routerFor(tester).canPop(), isFalse);
  });

  testWidgets('failed deep-linked Sign In Back uses Welcome once', (
    tester,
  ) async {
    await pumpApp(tester);
    goTo(tester, AppRoutes.signInPath);
    await tester.pumpAndSettle();
    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await submitSignIn(tester);
    expect(routerFor(tester).canPop(), isFalse);

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    expect(find.byKey(const Key('auth-error')), findsNothing);
  });

  testWidgets('Sign In error does not leak through onboarding and Back', (
    tester,
  ) async {
    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);

    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.byKey(const Key('auth-error')), findsNothing);
    await tapVisible(tester, find.byKey(const Key('nickname-back')));

    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
    expect(find.byKey(const Key('auth-error')), findsNothing);

    authentication.nextError = const AuthFailure('Newest failed attempt.');
    await submitSignIn(tester);
    expect(find.text('Newest failed attempt.'), findsOneWidget);
  });

  testWidgets('unconfirmed pending email survives while its error is scoped', (
    tester,
  ) async {
    const email = 'pending@example.com';
    authentication.nextError = const AuthFailure(
      'Hãy xác nhận email trước khi đăng nhập.',
      emailUnconfirmed: true,
    );
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester, email: email);
    expect(
      find.text('Hãy xác nhận email trước khi đăng nhập.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    await openSignIn(tester);

    expect(find.text('Hãy xác nhận email trước khi đăng nhập.'), findsNothing);
    expect(find.text('Nhập mã xác nhận'), findsOneWidget);
    expect(container.read(authControllerProvider).session.pendingEmail, email);
  });

  testWidgets('timeout and rate-limit errors are scoped to their visits', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSignIn(tester);
    authentication.delayNextSignIn();
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.tap(find.text('Đăng nhập'));
    await tester.pump(const Duration(milliseconds: 101));
    await tester.pumpAndSettle();
    expect(find.text(SafeErrorMapper.signInTimeoutMessage), findsOneWidget);
    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    await openSignIn(tester);
    expect(find.text(SafeErrorMapper.signInTimeoutMessage), findsNothing);

    authentication.nextError = const AuthApiException(
      'Request rejected',
      statusCode: '429',
    );
    await submitSignIn(tester);
    expect(
      find.text('Bạn đã thử quá nhiều lần. Vui lòng đợi rồi thử lại.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    await openSignIn(tester);
    expect(
      find.text('Bạn đã thử quá nhiều lần. Vui lòng đợi rồi thử lại.'),
      findsNothing,
    );
  });

  testWidgets('Sign Up error does not leak to Sign In or a new Sign Up', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    authentication.nextError = const AuthFailure('Sign Up attempt failed.');
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.text('Sign Up attempt failed.'), findsOneWidget);

    await tapVisible(tester, find.text('Đã có tài khoản? Đăng nhập'));
    expect(find.text('Sign Up attempt failed.'), findsNothing);
    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();
    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
    expect(find.text('Sign Up attempt failed.'), findsNothing);
  });

  testWidgets('failed Sign In opened from Sign Up pops once to Sign Up', (
    tester,
  ) async {
    seedPlan();
    final originalPlan = container.read(onboardingControllerProvider).dailyPlan;
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tapVisible(tester, find.text('Đã có tài khoản? Đăng nhập'));
    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await submitSignIn(tester);

    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.signUpPath);
    expect(
      container.read(onboardingControllerProvider).dailyPlan,
      originalPlan,
    );

    await tapVisible(tester, find.text('Đã có tài khoản? Đăng nhập'));
    expect(find.byKey(const Key('auth-error')), findsNothing);
  });

  testWidgets('failed Sign In browser Back pops once to Sign Up', (
    tester,
  ) async {
    seedPlan();
    final originalPlan = container.read(onboardingControllerProvider).dailyPlan;
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tapVisible(tester, find.text('Đã có tài khoản? Đăng nhập'));
    authentication.nextError = const AuthFailure(
      'Email hoặc mật khẩu không đúng.',
    );
    await submitSignIn(tester);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.signUpPath);
    expect(
      container.read(onboardingControllerProvider).dailyPlan,
      originalPlan,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sign Up error clears after Back to plan and reopen', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    authentication.nextError = const AuthFailure('Sign Up attempt failed.');
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    await tapVisible(tester, find.byKey(const Key('auth-back')));
    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(find.text('Lưu kế hoạch của bạn'), findsNothing);
    expectLocation(tester, AppRoutes.planPath);
    goTo(tester, AppRoutes.signUpPath);
    await tester.pumpAndSettle();

    expect(find.text('Sign Up attempt failed.'), findsNothing);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
  });

  testWidgets('Sign Up error browser Back reaches Daily Plan safely', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    authentication.nextError = const AuthFailure('Sign Up attempt failed.');
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();

    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(find.text('Lưu kế hoạch của bạn'), findsNothing);
    expectLocation(tester, AppRoutes.planPath);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OTP failure stays in Verify and clears on a new valid flow', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    authentication.nextError = const AuthFailure('Invalid confirmation code.');
    await tester.enterText(find.byKey(const Key('otp-code')), '123456');
    await tapVisible(tester, find.text('Xác nhận'));
    expect(find.text('Invalid confirmation code.'), findsOneWidget);

    await tester.tap(find.byTooltip('Quay lại đăng ký'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid confirmation code.'), findsNothing);
    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
    expect(find.text('Kiểm tra email'), findsNothing);
    expectLocation(tester, AppRoutes.signUpPath);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.text('Invalid confirmation code.'), findsNothing);
    expect(
      container.read(authControllerProvider).session.pendingEmail,
      isNotNull,
    );
    container.read(authControllerProvider.notifier).clearPendingSignup();
    await tester.pump();
  });

  testWidgets('invalid OTP root router Back has no lifecycle mutation', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    authentication.nextError = const AuthFailure('Invalid confirmation code.');
    await tester.enterText(find.byKey(const Key('otp-code')), '123456');
    await tapVisible(tester, find.text('Xác nhận'));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expectLocation(tester, AppRoutes.otpPath);
    expect(find.text('Kiểm tra email'), findsOneWidget);
    expect(
      find.byKey(const ValueKey(NouraMascotAssets.curious)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Quay lại đăng ký'));
    await tester.pumpAndSettle();
  });

  testWidgets('resend failure root router Back has no lifecycle mutation', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    await tester.pump(const Duration(seconds: 60));
    authentication.nextError = const AuthFailure('Resend failed safely.');
    await tapVisible(tester, find.text('Gửi lại mã'));
    expect(find.text('Resend failed safely.'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expectLocation(tester, AppRoutes.otpPath);
    expect(find.text('Kiểm tra email'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Quay lại đăng ký'));
    await tester.pumpAndSettle();
  });

  testWidgets('leaving during OTP prevents a late failure leak', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    final delayed = authentication.delayNextVerify();
    await tester.enterText(find.byKey(const Key('otp-code')), '123456');
    await tester.tap(find.text('Xác nhận'));
    await tester.pump();

    goTo(tester, AppRoutes.planPath);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    delayed.completeError(const AuthFailure('Late OTP route failure.'));
    await tester.pumpAndSettle();
    goTo(tester, AppRoutes.signUpPath);
    await tester.pumpAndSettle();

    expect(find.text('Late OTP route failure.'), findsNothing);
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
    expect(
      container.read(authControllerProvider).session.pendingEmail,
      'synthetic@example.com',
    );
    container.read(authControllerProvider.notifier).clearPendingSignup();
    await tester.pump();
  });

  testWidgets('resend failure clears and a later resend succeeds', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    await tester.pump(const Duration(seconds: 60));
    authentication.nextError = const AuthFailure('Resend failed safely.');
    await tapVisible(tester, find.text('Gửi lại mã'));
    expect(find.text('Resend failed safely.'), findsOneWidget);

    await tapVisible(tester, find.text('Gửi lại mã'));
    expect(authentication.resendCalls, 2);
    expect(find.text('Resend failed safely.'), findsNothing);
    expect(find.textContaining('mã xác nhận mới'), findsOneWidget);
    container.read(authControllerProvider.notifier).clearPendingSignup();
    await tester.pump();
  });

  testWidgets('late Sign In failure cannot contaminate a later visit', (
    tester,
  ) async {
    final delayed = authentication.delayNextSignIn();
    await pumpApp(tester);
    await openSignIn(tester);
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.tap(find.text('Đăng nhập'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();
    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expectLocation(tester, AppRoutes.welcomePath);
    delayed.completeError(const AuthFailure('Late Sign In failure.'));
    await tester.pumpAndSettle();
    expectLocation(tester, AppRoutes.welcomePath);
    await openSignIn(tester);

    expect(find.text('Late Sign In failure.'), findsNothing);
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
  });

  testWidgets('late Sign Up failure cannot contaminate a later visit', (
    tester,
  ) async {
    final delayed = authentication.delayNextSignUp();
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tester.tap(find.text('Tạo tài khoản'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();
    delayed.completeError(const AuthFailure('Late Sign Up failure.'));
    await tester.pumpAndSettle();
    goTo(tester, AppRoutes.signUpPath);
    await tester.pumpAndSettle();

    expect(find.text('Late Sign Up failure.'), findsNothing);
    expect(container.read(authControllerProvider).isSubmitting, isFalse);
  });

  testWidgets('onboarding completion error is absent after re-entry', (
    tester,
  ) async {
    authentication.session = const AuthUserSession(userId: 'user-1');
    authentication.profileStatus = OnboardingProfileStatus.incomplete;
    persistence.nextError = Exception('persistence failure');
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Lưu kế hoạch'));
    expect(
      find.byKey(const Key('onboarding-persistence-error')),
      findsOneWidget,
    );

    goTo(tester, AppRoutes.activityPath);
    await tester.pumpAndSettle();
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('onboarding-persistence-error')), findsNothing);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
  });

  testWidgets('onboarding completion error browser Back is lifecycle-safe', (
    tester,
  ) async {
    authentication.session = const AuthUserSession(userId: 'user-1');
    authentication.profileStatus = OnboardingProfileStatus.incomplete;
    persistence.nextError = Exception('persistence failure');
    seedPlan();
    await pumpApp(tester);
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Lưu kế hoạch'));
    expect(
      find.byKey(const Key('onboarding-persistence-error')),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Bạn vận động ở mức nào?'), findsOneWidget);
    expect(find.byKey(const Key('onboarding-persistence-error')), findsNothing);
    expectLocation(tester, AppRoutes.activityPath);
    expect(tester.takeException(), isNull);
  });

  testWidgets('complete-user sign-in reaches Today', (tester) async {
    authentication.profileStatus = OnboardingProfileStatus.complete;
    await pumpApp(tester);
    await openSignIn(tester);
    await submitSignIn(tester);

    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInComplete,
    );
  });

  testWidgets('signup OTP path still persists draft and reaches Today', (
    tester,
  ) async {
    seedPlan();
    await pumpApp(tester);
    goTo(tester, '/onboarding/plan');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));

    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.text('Kiểm tra email'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('otp-code')), '123456');
    await tapVisible(tester, find.text('Xác nhận'));

    expect(persistence.calls, 1);
    expect(profile.calls, 1);
    expect(profile.submittedNickname, 'Alex');
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
  });

  testWidgets('mobile sign-in, account creation and masked code entry', (
    tester,
  ) async {
    await loadM6Fonts();
    await pumpApp(tester);
    await openSignIn(tester);
    await captureM6(tester, 'auth-sign-in');
    seedPlan();
    goTo(tester, AppRoutes.planPath);
    await tester.pumpAndSettle();
    await captureM6(tester, 'onboarding-plan');
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await captureM6(tester, 'auth-sign-up');
    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'synthetic@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.byKey(const Key('otp-code')), findsOneWidget);
    expect(find.textContaining('synthetic@example.com'), findsNothing);
    expect(tester.takeException(), isNull);
    await captureM6(tester, 'auth-otp');
    container.read(authControllerProvider.notifier).clearPendingSignup();
    await tester.pumpAndSettle();
  });
}
