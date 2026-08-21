import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

import '../../../helpers/auth_fakes.dart';

void main() {
  late FakeAuthenticationGateway auth;
  late FakeOnboardingPersistenceGateway persistence;
  late ProviderContainer container;

  setUp(() {
    auth = FakeAuthenticationGateway();
    persistence = FakeOnboardingPersistenceGateway();
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        onboardingPersistenceGatewayProvider.overrideWithValue(persistence),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await auth.dispose();
  });

  void seedPlan() {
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

  test('bootstrap restores a completed session', () async {
    auth.session = const AuthUserSession(userId: 'restored');
    auth.onboardingComplete = true;
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInComplete,
    );
  });

  test('signup requiring confirmation retains only pending email', () async {
    final controller = container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    expect(
      await controller.signUp(email: 'alex@example.com', password: 'password1'),
      isTrue,
    );
    final state = container.read(authControllerProvider);
    expect(state.session.pendingEmail, 'alex@example.com');
    expect(state.session.status, AuthStatus.signedOut);
    expect(state.resendSecondsRemaining, 60);
    expect(auth.signUpCalls, 1);
  });

  test('signup maps provider failures to safe copy', () async {
    auth.nextError = const AuthFailure('Safe signup error.');
    final result = await container
        .read(authControllerProvider.notifier)
        .signUp(email: 'alex@example.com', password: 'password1');
    expect(result, isFalse);
    expect(
      container.read(authControllerProvider).errorMessage,
      'Safe signup error.',
    );
  });

  test('six-digit verification persists exactly once then completes', () async {
    seedPlan();
    final controller = container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    controller.prepareOtpForEmail('alex@example.com');
    expect(await controller.verifyOtp('12345'), isFalse);
    expect(auth.verifyCalls, 0);
    expect(await controller.verifyOtp('123456'), isTrue);
    expect(auth.verifyCalls, 1);
    expect(persistence.calls, 1);
    expect(persistence.payload?.dailyPlan, isNotNull);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInComplete,
    );
    expect(container.read(onboardingControllerProvider).isCompleted, isTrue);
  });

  test(
    'failed persistence keeps session and supports idempotent retry',
    () async {
      seedPlan();
      persistence.nextError = Exception('offline');
      final controller = container.read(authControllerProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      controller.prepareOtpForEmail('alex@example.com');
      expect(await controller.verifyOtp('123456'), isFalse);
      expect(
        container.read(authControllerProvider).session.status,
        AuthStatus.signedInIncomplete,
      );
      expect(container.read(authControllerProvider).persistenceFailed, isTrue);
      expect(container.read(onboardingControllerProvider).isCompleted, isFalse);
      expect(await controller.retryPersistence(), isTrue);
      expect(persistence.calls, 2);
      expect(
        container.read(authControllerProvider).session.status,
        AuthStatus.signedInComplete,
      );
    },
  );

  test('invalid OTP exposes safe failure and does not persist', () async {
    seedPlan();
    auth.nextError = const AuthFailure('That code is invalid or expired.');
    final controller = container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    controller.prepareOtpForEmail('alex@example.com');
    expect(await controller.verifyOtp('123456'), isFalse);
    expect(persistence.calls, 0);
    expect(
      container.read(authControllerProvider).errorMessage,
      contains('invalid or expired'),
    );
  });

  test('resend enforces local cooldown and prevents repeated calls', () async {
    final controller = container.read(authControllerProvider.notifier);
    controller.prepareOtpForEmail('alex@example.com');
    expect(await controller.resendOtp(), isFalse);
    expect(auth.resendCalls, 0);
  });

  test('sign in resolves incomplete and complete profiles', () async {
    final controller = container.read(authControllerProvider.notifier);
    auth.onboardingComplete = false;
    expect(
      await controller.signIn(email: 'alex@example.com', password: 'password1'),
      isTrue,
    );
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInIncomplete,
    );
    auth.onboardingComplete = true;
    expect(
      await controller.signIn(email: 'alex@example.com', password: 'password1'),
      isTrue,
    );
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInComplete,
    );
  });

  test('unconfirmed sign in preserves email for OTP recovery', () async {
    auth.nextError = const AuthFailure(
      'Confirm your email before signing in.',
      emailUnconfirmed: true,
    );
    await container
        .read(authControllerProvider.notifier)
        .signIn(email: 'alex@example.com', password: 'password1');
    expect(
      container.read(authControllerProvider).session.pendingEmail,
      'alex@example.com',
    );
  });

  test('sign out clears auth and onboarding state', () async {
    seedPlan();
    auth.session = const AuthUserSession(userId: 'user-1');
    final controller = container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    expect(await controller.signOut(), isTrue);
    expect(auth.signOutCalls, 1);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedOut,
    );
    expect(container.read(onboardingControllerProvider).dailyPlan, isNull);
  });
}
