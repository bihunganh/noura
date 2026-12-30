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
import '../../../helpers/m6_capture.dart';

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
    await tapVisible(tester, find.text('Bắt đầu'));
    await enterNicknameAndContinue(tester, nickname: nickname);
  }

  Future<void> chooseWeightGoal(WidgetTester tester, String goalLabel) async {
    await startOnboardingDetails(tester);
    await tapVisible(tester, find.text(goalLabel));
    await tapVisible(tester, find.text('Tiếp tục'));
  }

  Future<void> chooseBodyGoal(WidgetTester tester, String goalLabel) async {
    await startOnboardingDetails(tester);
    await tapVisible(tester, find.text(goalLabel));
    await tapVisible(tester, find.text('Tiếp tục'));
  }

  Future<void> fillBody(
    WidgetTester tester, {
    String currentWeight = '67.4',
    String? targetWeight,
  }) async {
    await tapVisible(tester, find.text('Cho nữ'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '29');
    await tester.enterText(fields.at(1), '164.5');
    await tester.enterText(fields.at(2), currentWeight);
    if (targetWeight != null) {
      await tester.enterText(fields.at(3), targetWeight);
    }
    await tapVisible(tester, find.text('Tiếp tục'));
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

  testWidgets('Welcome keeps the illustration centered within the page', (
    tester,
  ) async {
    await pumpApp(tester);

    final headline = find.text('Cùng bắt đầu nhé!');
    final subtitle = find.text('Lập kế hoạch ăn uống theo mục tiêu của bạn.');
    final getStarted = find.widgetWithText(FilledButton, 'Bắt đầu');
    final signIn = find.widgetWithText(OutlinedButton, 'Đăng nhập');
    final frameCenter = tester
        .getCenter(find.byKey(const ValueKey('noura-responsive-frame')))
        .dx;

    expect(tester.widget<Text>(headline).textAlign, TextAlign.center);
    expect(tester.widget<Text>(subtitle).textAlign, TextAlign.center);
    expect(find.byKey(const Key('intro-mascot-getStarted')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('intro-mascot-getStarted'))).width,
      inInclusiveRange(300, 350),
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
    expect(find.bySemanticsLabel('Mình sẵn sàng rồi!'), findsOneWidget);
  });

  testWidgets('Welcome remains scrollable with increased text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, viewport: const Size(360, 800));

    await tester.ensureVisible(find.text('Đăng nhập'));
    await tester.pumpAndSettle();
    expect(find.text('Bắt đầu'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Get Started opens nickname before onboarding details', (
    tester,
  ) async {
    final profile = FakeProfileGateway();
    await pumpApp(tester, profile: profile);

    await tapVisible(tester, find.text('Bắt đầu'));

    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsNothing);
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
    await tapVisible(tester, find.text('Bắt đầu'));
    await enterNicknameAndContinue(tester, nickname: '  Nguyễn An  ');

    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(container.read(nicknameDraftControllerProvider), 'Nguyễn An');
    expect(profile.calls, 0);

    await tapVisible(tester, find.byKey(const Key('onboarding-back')));

    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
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
    await tapVisible(tester, find.text('Bắt đầu'));
    await tester.enterText(find.byKey(const Key('nickname-input')), 'Alex');
    final continueButton = find.byKey(const Key('nickname-continue'));
    await tester.tap(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Bạn muốn được gọi là gì?'), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Cùng bắt đầu nhé!'), findsOneWidget);
  });

  testWidgets('mobile UX02 direct goals match all existing plan types', (
    tester,
  ) async {
    await loadM6Fonts();
    final (container, _) = await pumpApp(
      tester,
      viewport: const Size(360, 780),
    );
    await startOnboardingDetails(tester);
    expect(
      find.byKey(const ValueKey(NouraMascotAssets.pointingUp)),
      findsOneWidget,
    );
    expect(find.text('Giảm cân'), findsOneWidget);
    expect(find.text('Giảm mỡ'), findsOneWidget);
    await tapVisible(tester, find.text('Tôi chưa biết nên chọn mục tiêu nào'));
    expect(find.textContaining('con số trên cân'), findsOneWidget);
    expect(find.textContaining('vóc dáng hơn số cân'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).hasValidGoal, isFalse);
    await tester.ensureVisible(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();
    await captureM6(tester, 'onboarding-goal-guide');
    await tapVisible(tester, find.text('Tôi chưa biết nên chọn mục tiêu nào'));
    for (final goal in WeightGoal.values) {
      await tapVisible(tester, find.text(goal.label));
      final state = container.read(onboardingControllerProvider);
      expect(state.nutritionFocus, NutritionFocus.weightManagement);
      expect(state.weightGoal, goal);
      expect(state.bodyCompositionGoal, isNull);
    }
    for (final goal in BodyCompositionGoal.values) {
      await tapVisible(tester, find.text(goal.label));
      final state = container.read(onboardingControllerProvider);
      expect(state.nutritionFocus, NutritionFocus.muscleAndBodyComposition);
      expect(state.bodyCompositionGoal, goal);
      expect(state.weightGoal, isNull);
    }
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
        tester.widget(find.widgetWithText(FilledButton, 'Tiếp tục'));

    expect(button().onPressed, isNull);
    await tapVisible(tester, find.text('Giữ cân'));
    expect(button().onPressed, isNotNull);
  });

  testWidgets('lose weight requires a lower target weight', (tester) async {
    await pumpApp(tester);
    await chooseWeightGoal(tester, 'Giảm cân');
    await fillBody(tester, currentWeight: '65');

    expect(find.text('Hãy nhập cân nặng mục tiêu.'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(3), '70');
    await tapVisible(tester, find.text('Tiếp tục'));
    expect(
      find.text('Cân nặng mục tiêu phải thấp hơn cân nặng hiện tại.'),
      findsOneWidget,
    );
    expect(find.text('Chỉ số cơ thể của bạn'), findsOneWidget);
  });

  testWidgets('body fields preserve decimal commas and compare both formats', (
    tester,
  ) async {
    final (container, _) = await pumpApp(tester);
    await chooseWeightGoal(tester, 'Giảm cân');
    await tapVisible(tester, find.text('Cho nữ'));
    final fields = find.byType(TextFormField);
    expect(find.byIcon(Icons.cake_outlined), findsOneWidget);
    expect(find.byIcon(Icons.height_rounded), findsOneWidget);
    expect(find.byIcon(Icons.monitor_weight_outlined), findsNWidgets(2));
    await tester.enterText(fields.at(0), '29');
    await tester.enterText(fields.at(1), '164,5');
    await tester.enterText(fields.at(2), '30,5');
    await tester.enterText(fields.at(3), '30.6');
    await tapVisible(tester, find.text('Tiếp tục'));
    expect(
      find.text('Cân nặng mục tiêu phải thấp hơn cân nặng hiện tại.'),
      findsOneWidget,
    );
    expect(
      container.read(onboardingControllerProvider).currentWeightKg,
      isNull,
    );

    await tester.enterText(fields.at(3), '30,4');
    await tapVisible(tester, find.text('Tiếp tục'));
    expect(find.text('Bạn vận động ở mức nào?'), findsOneWidget);
    final profile = container.read(onboardingControllerProvider);
    expect(profile.heightCm, 164.5);
    expect(profile.currentWeightKg, 30.5);
    expect(profile.targetWeightKg, 30.4);
  });

  testWidgets('rejects weight pairs that would round to the same SQL value', (
    tester,
  ) async {
    final (container, _) = await pumpApp(tester);
    await chooseWeightGoal(tester, 'Giảm cân');
    await fillBody(tester, currentWeight: '70,004', targetWeight: '70,003');
    expect(
      find.text('Nhập số có tối đa 2 chữ số thập phân.'),
      findsNWidgets(2),
    );
    expect(
      container.read(onboardingControllerProvider).currentWeightKg,
      isNull,
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(2), '70,04');
    await tester.enterText(fields.at(3), '70.03');
    await tapVisible(tester, find.text('Tiếp tục'));
    final profile = container.read(onboardingControllerProvider);
    expect(profile.currentWeightKg, 70.04);
    expect(profile.targetWeightKg, 70.03);
  });

  testWidgets(
    'malformed input stays visible without saving or dropping digits',
    (tester) async {
      final (container, _) = await pumpApp(tester);
      await chooseWeightGoal(tester, 'Giữ cân');
      await tapVisible(tester, find.text('Cho nữ'));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), '29');
      await tester.enterText(fields.at(1), '164.5');
      await tester.enterText(fields.at(2), '67.4');
      for (final (index, input, corrected) in [
        (0, '2,9', '29'),
        (1, '1e2', '164.5'),
        (1, '164.567', '164.5'),
        (2, '30,,5', '67.4'),
        (2, '67,4.5', '67.4'),
        (2, '67,', '67.4'),
        (2, '-67', '67.4'),
        (3, '65kg', ''),
      ]) {
        await tester.enterText(fields.at(index), input);
        await tapVisible(tester, find.text('Tiếp tục'));
        expect(find.text('Chỉ số cơ thể của bạn'), findsOneWidget);
        expect(
          tester.widget<TextFormField>(fields.at(index)).controller!.text,
          input,
        );
        expect(
          container.read(onboardingControllerProvider).currentWeightKg,
          isNull,
        );
        await tester.enterText(fields.at(index), corrected);
      }
      await tapVisible(tester, find.text('Tiếp tục'));
      expect(
        container.read(onboardingControllerProvider).currentWeightKg,
        67.4,
      );
      expect(
        container.read(onboardingControllerProvider).targetWeightKg,
        isNull,
      );
    },
  );

  testWidgets('maintenance permits an empty target without inventing one', (
    tester,
  ) async {
    final (container, _) = await pumpApp(tester);
    await chooseWeightGoal(tester, 'Giữ cân');
    await fillBody(tester);

    expect(find.text('Bạn vận động ở mức nào?'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).targetWeightKg, isNull);
  });

  testWidgets('body composition shows optional target context', (tester) async {
    await pumpApp(tester);
    await chooseBodyGoal(tester, 'Tăng cơ và giảm mỡ');

    expect(find.text('Cân nặng mục tiêu (tùy chọn)'), findsOneWidget);
    expect(find.byKey(const Key('target-weight-helper')), findsOneWidget);
    expect(
      find.byKey(const Key('body-composition-weight-note')),
      findsOneWidget,
    );
  });

  testWidgets(
    'mobile Persona B decides three days by intensity and confirms frequency',
    (tester) async {
      await loadM6Fonts();
      final (container, _) = await pumpApp(
        tester,
        viewport: const Size(360, 780),
      );
      await chooseBodyGoal(tester, 'Tăng cơ');
      await fillBody(tester);

      expect(
        find.byKey(const Key('resistance-frequency-heading')),
        findsOneWidget,
      );
      final calculateButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Tính kế hoạch'),
      );
      expect(calculateButton.onPressed, isNull);
      await tapVisible(
        tester,
        find.text('Tôi tập đúng 3 ngày thì chọn mức nào?'),
      );
      expect(find.textContaining('chọn Vận động nhẹ'), findsOneWidget);
      expect(find.textContaining('chọn Vận động vừa'), findsOneWidget);
      expect(find.textContaining('tập tạ, chống đẩy'), findsOneWidget);
      expect(
        container.read(onboardingControllerProvider).activityLevel,
        isNull,
      );
      await captureM6(tester, 'onboarding-activity-guide');

      await tapVisible(tester, find.text('Vận động vừa'));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Tính kế hoạch'),
            )
            .onPressed,
        isNull,
      );
      await tapVisible(tester, find.text('3–4 ngày/tuần'));
      final state = container.read(onboardingControllerProvider);
      expect(state.activityLevel, ActivityLevel.moderate);
      expect(
        state.resistanceTrainingFrequency,
        ResistanceTrainingFrequency.threeToFour,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Tính kế hoạch'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('weight management hides resistance frequency', (tester) async {
    await pumpApp(tester);
    await chooseWeightGoal(tester, 'Giữ cân');
    await fillBody(tester);

    expect(find.byKey(const Key('resistance-frequency-heading')), findsNothing);
  });

  testWidgets('back and forward retain body and resistance choices', (
    tester,
  ) async {
    final (container, _) = await pumpApp(tester);
    await chooseBodyGoal(tester, 'Giảm mỡ');
    await fillBody(tester, targetWeight: '62');
    await tapVisible(tester, find.text('Vận động nhẹ'));
    await tapVisible(tester, find.text('1–2 ngày/tuần'));

    await tester.ensureVisible(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();
    expect(find.text('Chỉ số cơ thể của bạn'), findsOneWidget);
    expect(
      tester
          .widgetList<TextFormField>(find.byType(TextFormField))
          .last
          .controller!
          .text,
      '62',
    );
    await tapVisible(tester, find.text('Tiếp tục'));

    final profile = container.read(onboardingControllerProvider);
    expect(profile.activityLevel, ActivityLevel.light);
    expect(
      profile.resistanceTrainingFrequency,
      ResistanceTrainingFrequency.oneToTwo,
    );
  });

  testWidgets('mobile UX01 UX03 Persona A fat loss without a scale', (
    tester,
  ) async {
    await loadM6Fonts();
    final (container, _) = await pumpApp(
      tester,
      viewport: const Size(360, 780),
    );
    await chooseBodyGoal(tester, 'Giảm mỡ');
    expect(find.textContaining('Mifflin'), findsNothing);
    await tapVisible(tester, find.text('Vì sao cần thông tin này?'));
    expect(find.textContaining('Mifflin'), findsOneWidget);
    await tapVisible(tester, find.text('Cho nam'));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '26');
    await tester.enterText(fields.at(1), '170');
    await tester.enterText(fields.at(2), '75');
    await tapVisible(tester, find.text('Tiếp tục'));
    await tapVisible(tester, find.text('Ít vận động'));
    await tapVisible(tester, find.text('Hiện chưa tập'));
    await tapVisible(tester, find.text('Tính kế hoạch'));
    final plan = container.read(onboardingControllerProvider).dailyPlan!;
    expect(plan.proteinGrams, 135);
    expect(find.text('135 g'), findsOneWidget);
    expect(find.textContaining('Ghi món ăn'), findsOneWidget);
    expect(find.byKey(const Key('resistance-training-note')), findsOneWidget);
    await captureM6(tester, 'onboarding-plan-beginner');
    await tapVisible(tester, find.text('Những con số này có nghĩa gì?'));
    expect(
      find.textContaining('135 g chất đạm không đồng nghĩa với 135 g thịt'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        '${plan.carbohydrateGrams} g tinh bột và đường không đồng nghĩa với ${plan.carbohydrateGrams} g cơm',
      ),
      findsOneWidget,
    );
    await tapVisible(tester, find.text('Tôi không có cân thực phẩm thì sao?'));
    expect(find.textContaining('trên nhãn'), findsOneWidget);
    await tester.ensureVisible(find.text('Những con số này có nghĩa gì?'));
    await tester.pumpAndSettle();
    await captureM6(tester, 'onboarding-plan-guide');
    await tester.ensureVisible(find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.pumpAndSettle();
    await captureM6(tester, 'onboarding-plan-next-step');
    expect(container.read(onboardingControllerProvider).dailyPlan, same(plan));
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
    expect(container.read(onboardingControllerProvider).isCompleted, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Vietnamese plan stays readable on a small phone at 150%', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(
      tester,
      viewport: const Size(320, 640),
      initialLocation: '/onboarding/plan',
      seed: seedWeightPlan,
    );
    expect(
      find.textContaining(RegExp(r'^[0-9]\.[0-9]{3} kcal$')),
      findsOneWidget,
    );
    expect(find.text('Tinh bột và đường'), findsOneWidget);
    for (final title in [
      'Những con số này có nghĩa gì?',
      'Tôi không có cân thực phẩm thì sao?',
      'NOURA tính thế nào?',
    ]) {
      await tapVisible(tester, find.text(title));
      expect(tester.takeException(), isNull);
    }
    expect(find.textContaining('Mifflin'), findsOneWidget);
    await tester.ensureVisible(find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('weight plan uses weight hierarchy and account gate', (
    tester,
  ) async {
    final (container, _) = await pumpApp(
      tester,
      initialLocation: '/onboarding/plan',
      seed: seedWeightPlan,
    );

    expect(find.text('Tinh bột và đường'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Tinh bột và đường')).dy,
      lessThan(tester.getTopLeft(find.text('Chất đạm')).dy),
    );
    expect(find.text('Hướng thay đổi cân nặng'), findsNothing);
    await tapVisible(tester, find.text('NOURA tính thế nào?'));
    expect(find.text('Hướng thay đổi cân nặng'), findsOneWidget);
    expect(find.text('Tạo tài khoản và lưu kế hoạch'), findsOneWidget);
    expect(find.textContaining('Bỏ qua'), findsNothing);
    expect(find.textContaining('khách'), findsNothing);

    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    expect(find.text('Lưu kế hoạch của bạn'), findsOneWidget);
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

      expect(
        tester.getTopLeft(find.text('Chất đạm')).dy,
        lessThan(tester.getTopLeft(find.text('Tinh bột và đường')).dy),
      );
      expect(find.textContaining('Mifflin'), findsNothing);
      await tapVisible(tester, find.text('NOURA tính thế nào?'));
      expect(find.textContaining('Mifflin'), findsOneWidget);
      expect(find.text('Tập sức mạnh'), findsOneWidget);
      expect(
        find.byKey(const Key('body-composition-plan-explanation')),
        findsOneWidget,
      );
      expect(find.textContaining('hỗ trợ cơ bắp'), findsOneWidget);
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

    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));
    await tester.tap(find.byKey(const Key('auth-back')));
    await tester.pumpAndSettle();

    expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
    expect(
      container.read(onboardingControllerProvider).dailyPlan!.calorieTarget,
      target,
    );
  });

  testWidgets('Welcome Sign In opens email sign in', (tester) async {
    await pumpApp(tester);

    await tapVisible(tester, find.text('Đăng nhập'));
    expect(find.text('Chào mừng bạn trở lại'), findsOneWidget);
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
    await tapVisible(tester, find.text('Tạo tài khoản và lưu kế hoạch'));

    await tester.enterText(find.byKey(const Key('auth-email')), 'invalid');
    await tester.enterText(find.byKey(const Key('auth-password')), 'short');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'different',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.text('Hãy nhập địa chỉ email hợp lệ.'), findsOneWidget);
    expect(find.text('Mật khẩu phải có ít nhất 8 ký tự.'), findsOneWidget);
    expect(find.text('Mật khẩu nhập lại chưa khớp.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('auth-email')),
      'alex@example.com',
    );
    await tester.enterText(find.byKey(const Key('auth-password')), 'password1');
    await tester.enterText(
      find.byKey(const Key('auth-confirm-password')),
      'password1',
    );
    await tapVisible(tester, find.text('Tạo tài khoản'));
    expect(find.text('Kiểm tra email'), findsOneWidget);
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
    await tapVisible(tester, find.text('Đăng nhập'));

    expect(find.textContaining('Chưa gửi hoặc lưu dữ liệu'), findsNothing);
    expect(find.text('Chào mừng bạn trở lại'), findsNothing);
    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-today-page')), findsNothing);
  });

  testWidgets('incomplete direct plan route returns to earliest missing step', (
    tester,
  ) async {
    await pumpApp(tester, initialLocation: '/onboarding/plan');

    expect(find.text('Bạn muốn đạt mục tiêu gì?'), findsOneWidget);
    expect(find.text('Kế hoạch hằng ngày'), findsNothing);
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

    await tester.ensureVisible(find.text('Tạo tài khoản'));
    await tester.pumpAndSettle();
    expect(find.text('Tạo tài khoản'), findsWidgets);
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

      expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
      expect(find.text('Chỉ số cơ thể của bạn'), findsNothing);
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
    await tapVisible(tester, find.text('Tạo tài khoản'));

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
        expect(find.text('Bắt đầu'), findsOneWidget);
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
        await tester.ensureVisible(find.text('Tạo tài khoản và lưu kế hoạch'));
        await tester.pumpAndSettle();
        expect(find.text('Kế hoạch hằng ngày'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('mobile nickname, goal, body information and activity', (
    tester,
  ) async {
    await loadM6Fonts();
    await pumpApp(tester, viewport: const Size(360, 780));
    await tapVisible(tester, find.text('Bắt đầu'));
    await captureM6(tester, 'onboarding-nickname');
    await enterNicknameAndContinue(tester);
    await tapVisible(tester, find.text('Giữ cân'));
    await tester.ensureVisible(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();
    await captureM6(tester, 'onboarding-goal');
    await tapVisible(tester, find.text('Tiếp tục'));
    await captureM6(tester, 'onboarding-body');
    await fillBody(tester);
    expect(find.text('Bạn vận động ở mức nào?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await captureM6(tester, 'onboarding-activity');
  });
}
