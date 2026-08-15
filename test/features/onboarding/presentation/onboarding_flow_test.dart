import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

void main() {
  Future<(ProviderContainer, GoRouter)> pumpApp(
    WidgetTester tester, {
    String initialLocation = '/welcome',
    Size viewport = const Size(390, 844),
    double keyboardInset = 0,
    void Function(OnboardingController controller)? seed,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboardInset);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => tester.view.viewInsets = const FakeViewPadding());

    final container = ProviderContainer();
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

  void seedCalculatedPlan(OnboardingController controller) {
    controller.selectGoal(NutritionGoal.lose);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 29,
      heightCm: 164.5,
      currentWeightKg: 67.4,
      targetWeightKg: 60,
    );
    controller.selectActivity(ActivityLevel.moderate);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> reachActivity(WidgetTester tester) async {
    await tapVisible(tester, find.text('Get Started'));
    await tapVisible(tester, find.text('Lose weight'));
    await tapVisible(tester, find.text('Continue'));

    await tapVisible(tester, find.text('Female equation'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '29');
    await tester.enterText(fields.at(1), '164.5');
    await tester.enterText(fields.at(2), '67.4');
    await tester.enterText(fields.at(3), '60');
    await tapVisible(tester, find.text('Continue'));
  }

  testWidgets('welcome offers onboarding and an honest sign-in notice', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.text('Fuel your\nprogress.'), findsOneWidget);
    await tester.tap(find.text('Sign In'));
    await tester.pump();
    expect(find.textContaining('Sign in is coming later'), findsOneWidget);
  });

  testWidgets('completes the full local onboarding flow and opens Today', (
    tester,
  ) async {
    final (container, _) = await pumpApp(tester);
    await reachActivity(tester);

    await tapVisible(tester, find.text('Moderately active'));
    await tapVisible(tester, find.text('Calculate my plan'));
    expect(find.text('Your daily plan'), findsOneWidget);
    expect(find.textContaining('kcal'), findsWidgets);
    expect(
      find.text('Estimated starting target for adults 18+.'),
      findsNothing,
    );

    await tapVisible(tester, find.text('Start tracking'));
    expect(find.text('Today foundation ready'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).isCompleted, isTrue);
  });

  testWidgets('body validation is inline and rejects blank input', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapVisible(tester, find.text('Get Started'));
    await tapVisible(tester, find.text('Maintain weight'));
    await tapVisible(tester, find.text('Continue'));

    await tapVisible(tester, find.text('Continue'));

    expect(find.text('Enter a whole number from 18 to 100.'), findsOneWidget);
    expect(find.text('Enter a number from 100 to 250.'), findsOneWidget);
    expect(find.text('Enter a number from 30 to 350.'), findsNWidgets(2));
    expect(find.byKey(const Key('sex-error-hint')), findsOneWidget);
    expect(find.text('Tell us about you'), findsOneWidget);
  });

  testWidgets('back navigation retains submitted body data', (tester) async {
    await pumpApp(tester);
    await reachActivity(tester);

    await tester.tap(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();

    expect(find.text('Tell us about you'), findsOneWidget);
    final fields = tester.widgetList<TextFormField>(find.byType(TextFormField));
    expect(fields.elementAt(0).controller!.text, '29');
    expect(fields.elementAt(1).controller!.text, '164.5');
    expect(fields.elementAt(2).controller!.text, '67.4');
    expect(fields.elementAt(3).controller!.text, '60');
  });

  testWidgets('incomplete direct route returns to earliest missing step', (
    tester,
  ) async {
    await pumpApp(tester, initialLocation: '/onboarding/plan');

    expect(find.text('What is your goal?'), findsOneWidget);
    expect(find.text('Your daily plan'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('body form remains scrollable with a software keyboard inset', (
    tester,
  ) async {
    await pumpApp(
      tester,
      initialLocation: '/onboarding/body',
      viewport: const Size(360, 800),
      keyboardInset: 300,
      seed: (controller) => controller.selectGoal(NutritionGoal.maintain),
    );

    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Continue'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final viewport in const [Size(360, 800), Size(1440, 900)]) {
    testWidgets(
      'daily plan is overflow-free at ${viewport.width}x${viewport.height}',
      (tester) async {
        await pumpApp(
          tester,
          initialLocation: '/onboarding/plan',
          viewport: viewport,
          seed: seedCalculatedPlan,
        );

        expect(find.text('Your daily plan'), findsOneWidget);
        await tester.ensureVisible(find.text('Start tracking'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final viewport in const [
    Size(360, 800),
    Size(390, 844),
    Size(412, 915),
    Size(1440, 900),
  ]) {
    testWidgets(
      'welcome is overflow-free at ${viewport.width}x${viewport.height}',
      (tester) async {
        await pumpApp(tester, viewport: viewport);

        expect(tester.takeException(), isNull);
        expect(find.text('Get Started'), findsOneWidget);
        final frameSize = tester.getSize(
          find.byKey(const ValueKey('noura-responsive-frame')),
        );
        expect(frameSize.width, viewport.width > 480 ? 480 : viewport.width);
      },
    );
  }
}
