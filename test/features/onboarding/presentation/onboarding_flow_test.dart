import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/core/errors/safe_error_mapper.dart';
import 'package:noura/core/widgets/noura_mascot_stage.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';
import 'package:noura/features/profile/application/nickname_draft_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../helpers/auth_fakes.dart';

void main() {
  Future<(ProviderContainer, GoRouter)> pumpApp(
    WidgetTester tester, {
    String initialLocation = '/welcome',
    Size viewport = const Size(390, 844),
    double keyboardInset = 0,
    void Function(OnboardingController controller)? seed,
    Object? authError,
    FakeProfileGateway? profile,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboardInset);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => tester.view.viewInsets = const FakeViewPadding());

    final auth = FakeAuthenticationGateway();
    auth.nextError = authError;
    final persistence = FakeOnboardingPersistenceGateway();
    final profileGateway = profile ?? FakeProfileGateway();
    addTearDown(auth.dispose);
    final container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        onboardingPersistenceGatewayProvider.overrideWithValue(persistence),
        profileGatewayProvider.overrideWithValue(profileGateway),
      ],
    );
    seed?.call(container.read(onboardingControllerProvider.notifier));
    final router = createAppRouter(
      initialLocation: initialLocation,
      readOnboarding: () => container.read(onboardingControllerProvider),
    );
    addTearDown(container.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: NouraApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    return (container, router);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enterNicknameAndContinue(
    WidgetTester tester, {
    String nickname = 'Alex',
  }) async {
    await tester.enterText(find.byKey(const Key('nickname-input')), nickname);
    await tapVisible(tester, find.byKey(const Key('nickname-continue')));
  }

  Future<void> startOnboardingDetails(
    WidgetTester tester, {
    String nickname = 'Alex',
  }) async {
    await tapVisible(tester, find.text('Get Started'));
    await enterNicknameAndContinue(tester, nickname: nickname);
  }

  Future<void> chooseWeightGoal(WidgetTester tester, String goalLabel) async {
    await startOnboardingDetails(tester);
    await tapVisible(tester, find.text('Weight management'));
    await tapVisible(tester, find.text(goalLabel));
    await tapVisible(tester, find.text('Continue'));
  }

  Future<void> chooseBodyGoal(WidgetTester tester, String goalLabel) async {
    await startOnboardingDetails(tester);
    await tapVisible(tester, find.text('Muscle & body composition'));
    await tapVisible(tester, find.text(goalLabel));
    await tapVisible(tester, find.text('Continue'));
  }

  Future<void> fillBody(
    WidgetTester tester, {
    String currentWeight = '67.4',
    String? targetWeight,
  }) async {
    await tapVisible(tester, find.text('Female equation'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '29');
    await tester.enterText(fields.at(1), '164.5');
    await tester.enterText(fields.at(2), currentWeight);
    if (targetWeight != null) {
      await tester.enterText(fields.at(3), targetWeight);
    }
    await tapVisible(tester, find.text('Continue'));
  }

  void seedWeightPlan(OnboardingController controller) {
    controller.selectWeightGoal(WeightGoal.maintainWeight);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 29,
      heightCm: 164.5,
      currentWeightKg: 67.4,
      targetWeightKg: null,
    );
    controller.selectActivity(ActivityLevel.moderate);
  }

  void seedBodyPlan(OnboardingController controller) {
    controller.selectBodyCompositionGoal(BodyCompositionGoal.buildMuscle);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 29,
      heightCm: 164.5,
      currentWeightKg: 67.4,
      targetWeightKg: null,
    );
    controller.selectActivity(ActivityLevel.moderate);
    controller.selectResistanceTrainingFrequency(
      ResistanceTrainingFrequency.threeToFour,
    );
  }

  void seedProteinCapPlan(OnboardingController controller) {
    controller.selectBodyCompositionGoal(BodyCompositionGoal.loseFat);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 100,
      heightCm: 100,
      currentWeightKg: 350,
      targetWeightKg: null,
    );
    controller.selectActivity(ActivityLevel.sedentary);
    controller.selectResistanceTrainingFrequency(
      ResistanceTrainingFrequency.notCurrently,
    );
  }

  testWidgets('Welcome uses a large layered hero and centered content', (
    tester,
  ) async {
    await pumpApp(tester);

    final headline = find.text('Fuel your progress.');
    final subtitle = find.text('Smarter calorie tracking, built around you.');
    final getStarted = find.widgetWithText(FilledButton, 'Get Started');
    final signIn = find.widgetWithText(OutlinedButton, 'Sign In');
    final frameCenter = tester
        .getCenter(find.byKey(const ValueKey('noura-responsive-frame')))
        .dx;

    expect(tester.widget<Text>(headline).textAlign, TextAlign.center);
    expect(tester.widget<Text>(subtitle).textAlign, TextAlign.center);
    expect(find.byKey(const Key('intro-mascot-getStarted')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('intro-mascot-getStarted'))).width,
      greaterThan(350),
    );
    expect(
      tester.getCenter(find.byKey(const Key('intro-bubble-getStarted'))).dx,
      greaterThan(frameCenter),
    );
    for (final element in [
      find.byKey(const Key('noura-wordmark')),
      headline,
      subtitle,
      getStarted,
      signIn,
    ]) {
      expect(tester.getCenter(element).dx, closeTo(frameCenter, 0.5));
    }
    expect(find.byKey(const Key('get-started')), findsOneWidget);
    expect(find.byKey(const Key('welcome-sign-in')), findsOneWidget);
    expect(find.bySemanticsLabel('Ready when you are!'), findsOneWidget);
  });

  testWidgets('Welcome remains scrollable with increased text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, viewport: const Size(360, 800));

    await tester.ensureVisible(find.text('Sign In'));
    await tester.pumpAndSettle();
    expect(find.text('Get Started'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Get Started opens nickname before onboarding details', (
    tester,
  ) async {
    final profile = FakeProfileGateway();
    await pumpApp(tester, profile: profile);

    await tapVisible(tester, find.text('Get Started'));

    expect(find.text('What should we call you?'), findsOneWidget);
    expect(find.text('What should your nutrition plan support?'), findsNothing);
    final backButton = find.byKey(const Key('nickname-back'));
    final backSurface = find
        .ancestor(of: backButton, matching: find.byType(DecoratedBox))
        .first;
    final decoration =
        tester.widget<DecoratedBox>(backSurface).decoration as BoxDecoration;
    expect(tester.getTopLeft(backButton).dx, lessThan(48));
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color, const Color(0xD9FFFFFF));
    expect(profile.calls, 0);
  });

  testWidgets('nickname draft survives Next and Back without an RPC', (
    tester,
  ) async {
    final profile = FakeProfileGateway();
    final (container, _) = await pumpApp(tester, profile: profile);
    await tapVisible(tester, find.text('Get Started'));
    await enterNicknameAndContinue(tester, nickname: '  Nguyễn An  ');

    expect(
      find.text('What should your nutrition plan support?'),
      findsOneWidget,
    );
    expect(container.read(nicknameDraftControllerProvider), 'Nguyễn An');
    expect(profile.calls, 0);

    await tapVisible(tester, find.byKey(const Key('onboarding-back')));

    expect(find.text('What should we call you?'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('nickname-input')))
          .controller
          ?.text,
      '  Nguyễn An  ',
    );
    expect(profile.calls, 0);
  });

  testWidgets('double Continue does not duplicate nickname navigation', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapVisible(tester, find.text('Get Started'));
    await tester.enterText(find.byKey(const Key('nickname-input')), 'Alex');
    final continueButton = find.byKey(const Key('nickname-continue'));
    await tester.tap(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(
      find.text('What should your nutrition plan support?'),
      findsOneWidget,
    );
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('What should we call you?'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Fuel your progress.'), findsOneWidget);
  });

  testWidgets('goal reveals only the selected focus subgoals', (tester) async {
    await pumpApp(tester);
    await startOnboardingDetails(tester);

    expect(
      find.byKey(const ValueKey(NouraMascotAssets.pointingUp)),
      findsOneWidget,
    );

    expect(find.text('Weight management'), findsOneWidget);
    expect(find.text('Muscle & body composition'), findsOneWidget);
    expect(find.text('Lose weight'), findsNothing);
    await tapVisible(tester, find.text('Weight management'));
    expect(find.text('Lose weight'), findsOneWidget);
    expect(find.text('Lose fat'), findsNothing);

    await tapVisible(tester, find.text('Muscle & body composition'));
    expect(find.text('Lose fat'), findsOneWidget);
    expect(find.text('Lose weight'), findsNothing);
    expect(
      find.byKey(const ValueKey(NouraMascotAssets.holdingDumbbell)),
      findsOneWidget,
    );
  });

  testWidgets('goal Continue requires both focus and matching subgoal', (
    tester,
  ) async {
    await pumpApp(tester);
    await startOnboardingDetails(tester);
    FilledButton button() =>
        tester.widget(find.widgetWithText(FilledButton, 'Continue'));

    expect(button().onPressed, isNull);
    await tapVisible(tester, find.text('Weight management'));
    expect(button().onPressed, isNull);
    await tapVisible(tester, find.text('Maintain weight'));
    expect(button().onPressed, isNotNull);
  });

  testWidgets('lose weight requires a lower target weight', (tester) async {
    await pumpApp(tester);
    await chooseWeightGoal(tester, 'Lose weight');
    await fillBody(tester, currentWeight: '65');

    expect(
      find.text('Target weight is required for this goal.'),
      findsOneWidget,
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(3), '70');
    await tapVisible(tester, find.text('Continue'));
    expect(
      find.text('Target weight must be lower than current weight.'),
      findsOneWidget,
    );
    expect(find.text('Tell us about you'), findsOneWidget);
  });

  testWidgets('maintenance permits an empty target without inventing one', (
    tester,
  ) async {
    final (container, _) = await pumpApp(tester);
    await chooseWeightGoal(tester, 'Maintain weight');
    await fillBody(tester);

    expect(find.text('How active are you?'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).targetWeightKg, isNull);
  });

  testWidgets('body composition shows optional target context', (tester) async {
    await pumpApp(tester);
    await chooseBodyGoal(tester, 'Body recomposition');

    expect(find.text('Target weight (optional)'), findsOneWidget);
    expect(find.byKey(const Key('target-weight-helper')), findsOneWidget);
    expect(
      find.byKey(const Key('body-composition-weight-note')),
      findsOneWidget,
    );
  });

  testWidgets('resistance frequency appears only for body composition', (
    tester,
  ) async {
    await pumpApp(tester);
    await chooseBodyGoal(tester, 'Build muscle');
    await fillBody(tester);

    expect(
      find.byKey(const Key('resistance-frequency-heading')),
      findsOneWidget,
    );
    final calculateButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Calculate my plan'),
    );
    expect(calculateButton.onPressed, isNull);

    await tapVisible(tester, find.text('Moderately active'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Calculate my plan'),
          )
          .onPressed,
      isNull,
    );
    await tapVisible(tester, find.text('3–4 days/week'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Calculate my plan'),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('weight management hides resistance frequency', (tester) async {
    await pumpApp(tester);
    await chooseWeightGoal(tester, 'Maintain weight');
    await fillBody(tester);

    expect(find.byKey(const Key('resistance-frequency-heading')), findsNothing);
  });

  testWidgets('back and forward retain body and resistance choices', (
    tester,
  ) async {
    final (container, _) = await pumpApp(tester);
    await chooseBodyGoal(tester, 'Lose fat');
    await fillBody(tester, targetWeight: '62');
    await tapVisible(tester, find.text('Lightly active'));
    await tapVisible(tester, find.text('1–2 days/week'));

    await tester.ensureVisible(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();
    expect(find.text('Tell us about you'), findsOneWidget);
    expect(
      tester
          .widgetList<TextFormField>(find.byType(TextFormField))
          .last
          .controller!
          .text,
      '62',
    );
    await tapVisible(tester, find.text('Continue'));

    final profile = container.read(onboardingControllerProvider);
    expect(profile.activityLevel, ActivityLevel.light);
    expect(
      profile.resistanceTrainingFrequency,
      ResistanceTrainingFrequency.oneToTwo,
    );
  });

  testWidgets('weight plan uses weight hierarchy and account gate', (
    tester,
  ) async {
    final (container, _) = await pumpApp(
      tester,
      initialLocation: '/onboarding/plan',
      seed: seedWeightPlan,
    );

    expect(find.text('Carbs'), findsOneWidget);
    expect(find.text('Daily protein'), findsNothing);
    expect(find.text('Weight direction'), findsOneWidget);
    expect(find.text('Create account & save plan'), findsOneWidget);
    expect(find.textContaining('Skip'), findsNothing);
    expect(find.textContaining('guest'), findsNothing);

    await tapVisible(tester, find.text('Create account & save plan'));
    expect(find.text('Save your plan'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-today-page')), findsNothing);
    expect(container.read(onboardingControllerProvider).isCompleted, isFalse);
    container.read(authControllerProvider.notifier).clearPendingSignup();
  });

  testWidgets(
    'body-composition plan prioritizes protein and training context',
    (tester) async {
      await pumpApp(
        tester,
        initialLocation: '/onboarding/plan',
        seed: seedBodyPlan,
      );

      expect(find.text('Daily protein'), findsOneWidget);
      expect(find.text('Resistance training'), findsOneWidget);
      expect(
        find.byKey(const Key('body-composition-plan-explanation')),
        findsOneWidget,
      );
      expect(find.textContaining('Nutrition is only one part'), findsOneWidget);
    },
  );

  testWidgets('not-currently resistance choice shows the training note', (
    tester,
  ) async {
    await pumpApp(
      tester,
      initialLocation: '/onboarding/plan',
      seed: (controller) {
        seedBodyPlan(controller);
        controller.selectResistanceTrainingFrequency(
          ResistanceTrainingFrequency.notCurrently,
        );
      },
    );

    expect(find.byKey(const Key('resistance-training-note')), findsOneWidget);
  });

  testWidgets('protein cap is explained instead of hidden', (tester) async {
    await pumpApp(
      tester,
      initialLocation: '/onboarding/plan',
      seed: seedProteinCapPlan,
    );

    expect(find.byKey(const Key('protein-cap-note')), findsOneWidget);
  });

  testWidgets('Sign Up back returns to Daily Plan with state intact', (
    tester,
  ) async {
    final (container, _) = await pumpApp(
      tester,
      initialLocation: '/onboarding/plan',
      seed: seedWeightPlan,
    );
    final target = container
        .read(onboardingControllerProvider)
        .dailyPlan!
        .calorieTarget;

    await tapVisible(tester, find.text('Create account & save plan'));
    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Your daily plan'), findsOneWidget);
    expect(
      container.read(onboardingControllerProvider).dailyPlan!.calorieTarget,
      target,
    );
  });

  testWidgets('Welcome Sign In opens email sign in', (tester) async {
    await pumpApp(tester);

    await tapVisible(tester, find.text('Sign In'));
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.byKey(const Key('auth-email')), findsOneWidget);
    expect(find.byKey(const Key('auth-password')), findsOneWidget);
    expect(find.byKey(const Key('nutrition-today-page')), findsNothing);
  });

  testWidgets('Sign Up validates then opens OTP after a real gateway result', (
    tester,
  ) async {
    final (container, _) = await pumpApp(
      tester,
      initialLocation: '/onboarding/plan',
      seed: seedWeightPlan,
    );
    await tapVisible(tester, find.text('Create account & save plan'));

    await tester.enterText(find.byKey(const Key('auth-email')), 'invalid');
    await tester.enterText(find.byKey(const Key('auth-password')), 'short');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'different',
    );
    await tapVisible(tester, find.text('Create account'));
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(
      find.text('Password must be at least 8 characters.'),
      findsOneWidget,
    );
    expect(find.text('Passwords must match.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'alex@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Create account'));
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-today-page')), findsNothing);
    expect(container.read(onboardingControllerProvider).isCompleted, isFalse);
    container.read(authControllerProvider.notifier).clearPendingSignup();
  });

  testWidgets('valid Sign In submits without fake success notice', (
    tester,
  ) async {
    await pumpApp(tester, initialLocation: '/auth/sign-in');

    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'alex@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tapVisible(tester, find.text('Sign in'));

    expect(find.textContaining('Nothing was sent or saved'), findsNothing);
    expect(find.text('Welcome back'), findsNothing);
    expect(
      find.text('What should your nutrition plan support?'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('nutrition-today-page')), findsNothing);
  });

  testWidgets('incomplete direct plan route returns to earliest missing step', (
    tester,
  ) async {
    await pumpApp(tester, initialLocation: '/onboarding/plan');

    expect(
      find.text('What should your nutrition plan support?'),
      findsOneWidget,
    );
    expect(find.text('Your daily plan'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('auth CTA remains reachable with a keyboard inset', (
    tester,
  ) async {
    await pumpApp(
      tester,
      initialLocation: '/auth/sign-up',
      viewport: const Size(360, 800),
      keyboardInset: 300,
    );

    await tester.ensureVisible(find.text('Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Create account'), findsWidgets);
    expect(
      find.byKey(const ValueKey(NouraMascotAssets.encouraging)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'rapid branded-route changes settle without duplicate navigation',
    (tester) async {
      final (_, router) = await pumpApp(tester, seed: seedBodyPlan);

      router.go('/onboarding/goal');
      await tester.pump(const Duration(milliseconds: 24));
      router.go('/onboarding/body');
      await tester.pump(const Duration(milliseconds: 24));
      router.go('/onboarding/plan');
      await tester.pumpAndSettle();

      expect(find.text('Your daily plan'), findsOneWidget);
      expect(find.text('Tell us about you'), findsNothing);
      expect(
        router.routeInformationProvider.value.uri.path,
        '/onboarding/plan',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('signup renders safe server copy for an Auth HTTP 500', (
    tester,
  ) async {
    await pumpApp(
      tester,
      initialLocation: '/auth/sign-up',
      authError: AuthRetryableFetchException(
        message: 'tls: first record does not look like a TLS handshake',
        statusCode: '500',
      ),
    );

    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'person@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Create account'));

    expect(find.text(SafeErrorMapper.signUpServerMessage), findsOneWidget);
    expect(find.text(SafeErrorMapper.connectionMessage), findsNothing);
    expect(find.textContaining('TLS'), findsNothing);
  });

  for (final viewport in const [
    Size(360, 640),
    Size(360, 800),
    Size(390, 844),
    Size(412, 915),
    Size(1440, 900),
  ]) {
    testWidgets(
      'Welcome is overflow-free at ${viewport.width}x${viewport.height}',
      (tester) async {
        await pumpApp(tester, viewport: viewport);
        expect(tester.takeException(), isNull);
        expect(find.text('Get Started'), findsOneWidget);
      },
    );
  }

  for (final viewport in const [
    Size(360, 640),
    Size(360, 800),
    Size(390, 844),
    Size(412, 915),
    Size(1440, 900),
  ]) {
    testWidgets(
      'body-composition plan is overflow-free at ${viewport.width}x${viewport.height}',
      (tester) async {
        await pumpApp(
          tester,
          initialLocation: '/onboarding/plan',
          viewport: viewport,
          seed: seedBodyPlan,
        );
        await tester.ensureVisible(find.text('Create account & save plan'));
        await tester.pumpAndSettle();
        expect(find.text('Your daily plan'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
