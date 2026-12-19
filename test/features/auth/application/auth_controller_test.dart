import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/errors/safe_error_mapper.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';
import 'package:noura/features/profile/application/nickname_draft_controller.dart';

import '../../../helpers/auth_fakes.dart';

void main() {
  late _AuthWithDelayedSignOut auth;
  late FakeOnboardingPersistenceGateway persistence;
  late FakeProfileGateway profile;
  late ProviderContainer container;

  setUp(() {
    auth = _AuthWithDelayedSignOut();
    persistence = FakeOnboardingPersistenceGateway();
    profile = FakeProfileGateway();
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        onboardingPersistenceGatewayProvider.overrideWithValue(persistence),
        profileGatewayProvider.overrideWithValue(profile),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await auth.dispose();
  });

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

  group('onboarding ownership', () {
    const a = AuthUserSession(userId: 'A');
    const b = AuthUserSession(userId: 'B');
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    for (final flow in ['signIn', 'signUp', 'confirmation', 'signUpError']) {
      test(
        'late auth result $flow cannot replace B or discard B draft',
        () async {
          final controller = container.read(authControllerProvider.notifier);
          await settle();
          final login = auth.delayNextSignIn();
          final signup = auth.delayNextSignUp();
          final pending = flow == 'signIn'
              ? controller.signIn(
                  email: 'a@example.invalid',
                  password: 'fixture',
                )
              : controller.signUp(
                  email: 'a@example.invalid',
                  password: 'fixture',
                );
          auth.emit(b);
          await settle();
          seedPlan();
          switch (flow) {
            case 'signIn':
              login.complete(a);
            case 'signUp':
              signup.complete(
                const SignUpOutcome(requiresConfirmation: false, session: a),
              );
            case 'confirmation':
              signup.complete(const SignUpOutcome(requiresConfirmation: true));
            case 'signUpError':
              signup.completeError(Exception('late failure'));
          }
          await pending;
          final state = container.read(authControllerProvider);
          expect(state.session.userId, 'B');
          expect(state.session.pendingEmail, isNull);
          expect(state.errorMessage, isNull);
          expect(state.isSubmitting, isFalse);
          expect(container.read(nicknameDraftControllerProvider), 'Alex');
          expect(container.read(onboardingControllerProvider).age, 29);
          expect(persistence.calls, 0);
        },
      );
    }

    for (final nicknameOnly in [false, true]) {
      test(
        'stale profile read cannot undo a successful save, nicknameOnly=$nicknameOnly',
        () async {
          auth.session = a;
          if (nicknameOnly) {
            auth.profileStatus = OnboardingProfileStatus.nicknameRequired;
          }
          final controller = container.read(authControllerProvider.notifier);
          await settle();
          seedPlan();
          final nickname = nicknameOnly ? profile.delayNextCompletion() : null;
          final plan = nicknameOnly ? null : persistence.delayNextCompletion();
          final save = nicknameOnly
              ? controller.submitNickname('Alex')
              : controller.completeSignedInOnboarding();
          final read = auth.delayNextOnboardingLookup();
          auth.emit(a);
          await settle();
          expect(container.read(authControllerProvider).isSubmitting, isTrue);
          nickname?.complete('Alex');
          plan?.complete();
          expect(await save, isTrue);
          final committed = container.read(authControllerProvider).session;
          expect(committed.status, AuthStatus.signedInComplete);
          if (nicknameOnly) {
            read.completeError(Exception('late profile read failed'));
          } else {
            read.complete(false);
          }
          await settle();
          final after = container.read(authControllerProvider).session;
          expect(after.status, AuthStatus.signedInComplete);
          expect(after, same(committed));
          expect(container.read(authControllerProvider).isSubmitting, isFalse);
          expect(persistence.calls, nicknameOnly ? 0 : 1);
          expect(await controller.editProfileNickname('An', committed), isTrue);
          auth.emit(b);
          await settle();
          expect(container.read(authControllerProvider).session.userId, 'B');
        },
      );
    }

    test('OTP cleanup does not cancel a newer SDK sign-in lookup', () async {
      final controller = container.read(authControllerProvider.notifier);
      await settle();
      controller.prepareOtpForEmail('alex@example.invalid');
      final lookup = auth.delayNextOnboardingLookup();
      auth.emit(a);
      await settle();
      // The previous OTP route schedules its cleanup after the pop frame.
      controller.clearPendingSignup();
      final waiting = container.read(authControllerProvider).session;
      expect(waiting.pendingEmail, isNull);
      expect(waiting.status, AuthStatus.bootstrapping);
      lookup.complete(true);
      await settle();
      final result = container.read(authControllerProvider);
      expect(result.session.status, AuthStatus.signedInComplete);
      expect(result.session.userId, 'A');
      expect(result.isSubmitting, isFalse);
      expect(result.resendSecondsRemaining, 0);
      expect(persistence.calls, 0);
    });

    for (final nicknameOnly in [false, true]) {
      test(
        'a mismatched nickname receipt blocks completion, nicknameOnly=$nicknameOnly',
        () async {
          auth.session = a;
          auth.nickname = null;
          if (nicknameOnly) {
            auth.profileStatus = OnboardingProfileStatus.nicknameRequired;
          }
          final controller = container.read(authControllerProvider.notifier);
          await settle();
          seedPlan();
          Future<bool> save() => nicknameOnly
              ? controller.submitNickname(' Alex ')
              : controller.completeSignedInOnboarding();
          final response = profile.delayNextCompletion();
          final pending = save();
          response.complete('Another name');
          expect(await pending, isFalse);
          final failed = container.read(authControllerProvider);
          expect(failed.session.onboardingComplete, isFalse);
          expect(failed.session.nickname, isNull);
          expect(failed.isSubmitting, isFalse);
          expect(failed.persistenceFailed, isTrue);
          expect(persistence.calls, 0);
          expect(container.read(nicknameDraftControllerProvider), 'Alex');
          expect(await save(), isTrue);
          expect(
            container.read(authControllerProvider).session.nickname,
            'Alex',
          );
          expect(persistence.calls, nicknameOnly ? 0 : 1);
        },
      );
    }

    test('late auth result after session loss stays signed out', () async {
      final controller = container.read(authControllerProvider.notifier);
      await settle();
      final login = auth.delayNextSignIn();
      final pending = controller.signIn(
        email: 'a@example.invalid',
        password: 'fixture',
      );
      auth.emit(a);
      await settle();
      auth.emit(null);
      await settle();
      login.complete(a);
      await pending;
      expect(
        container.read(authControllerProvider).session.status,
        AuthStatus.signedOut,
      );
      expect(container.read(authControllerProvider).isSubmitting, isFalse);
    });
    for (final fail in [true, false]) {
      test(
        'refresh during sign-out releases only its own lock, fail=$fail',
        () async {
          auth.session = b;
          final controller = container.read(authControllerProvider.notifier);
          await settle();
          seedPlan();
          final reply = auth.signOutReply = Completer<void>();
          final action = controller.signOut();
          auth.emit(b);
          await settle();
          expect(container.read(authControllerProvider).isSubmitting, isTrue);
          if (fail) {
            reply.completeError(const AuthFailure('synthetic'));
          } else {
            reply.complete();
          }
          expect(await action, isFalse);
          final result = container.read(authControllerProvider);
          expect(result.isSubmitting, isFalse);
          expect(result.session.userId, 'B');
          expect(container.read(nicknameDraftControllerProvider), 'Alex');
        },
      );
    }
    for (final transition in ['direct', 'expired', 'stream error']) {
      test(
        'draft and nickname cannot cross accounts via $transition',
        () async {
          auth.session = a;
          final controller = container.read(authControllerProvider.notifier);
          await settle();
          seedPlan();
          if (transition == 'expired') {
            auth.emit(null);
            await settle();
            expect(container.read(nicknameDraftControllerProvider), isEmpty);
            expect(container.read(onboardingControllerProvider).age, isNull);
          } else if (transition == 'stream error') {
            auth.emitError(Exception('synthetic offline'));
            await settle();
          }
          auth.emit(b);
          await settle();
          expect(container.read(authControllerProvider).session.userId, 'B');
          expect(container.read(nicknameDraftControllerProvider), isEmpty);
          expect(
            container.read(onboardingControllerProvider).dailyPlan,
            isNull,
          );
          expect(await controller.completeSignedInOnboarding(), isFalse);
          expect(persistence.calls, 0);
          expect(profile.calls, 0);
        },
      );
    }

    test(
      'guest draft survives anonymous replay and same-owner refresh',
      () async {
        seedPlan();
        container.read(authControllerProvider);
        await settle();
        auth.emit(null);
        await settle();
        auth.emit(a);
        await settle();
        auth.emit(a);
        await settle();
        expect(container.read(nicknameDraftControllerProvider), 'Alex');
        expect(
          container.read(onboardingControllerProvider).dailyPlan,
          isNotNull,
        );
        expect(persistence.calls, 0);
      },
    );

    test('SDK owner changes before the event reaches the controller', () async {
      auth.session = a;
      final controller = container.read(authControllerProvider.notifier);
      await settle();
      seedPlan();
      auth.session = b;
      expect(await controller.completeSignedInOnboarding(), isFalse);
      expect(persistence.calls, 0);
    });

    test(
      'OTP replay for the same owner keeps the pending confirmation route',
      () async {
        seedPlan();
        final controller = container.read(authControllerProvider.notifier);
        await settle();
        controller.prepareOtpForEmail('qa@example.test');
        final delayed = profile.delayNextCompletion();
        final check = controller.verifyOtp('123456');
        await settle();
        auth.emit(auth.session);
        await settle();
        expect(
          container.read(authControllerProvider).session.pendingEmail,
          isNotNull,
        );
        delayed.complete('Alex');
        expect(await check, isTrue);
        expect(persistence.calls, 1);
      },
    );

    test(
      'expired OTP session during nickname write never advances to plan',
      () async {
        seedPlan();
        final controller = container.read(authControllerProvider.notifier);
        await settle();
        controller.prepareOtpForEmail('qa@example.test');
        final delayed = profile.delayNextCompletion();
        final check = controller.verifyOtp('123456');
        await settle();
        expect(profile.calls, 1);
        auth.emit(null);
        await settle();
        auth.emit(b);
        await settle();
        delayed.complete('Alex');
        expect(await check, isFalse);
        expect(container.read(authControllerProvider).session.userId, 'B');
        expect(container.read(onboardingControllerProvider).age, isNull);
        expect(persistence.calls, 0);
      },
    );
  });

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

  test(
    'auth stream errors become safe recoverable bootstrap failure',
    () async {
      auth.session = const AuthUserSession(userId: 'restored');
      auth.onboardingComplete = true;
      final uncaught = <Object>[];

      await runZonedGuarded(() async {
        container.read(authControllerProvider);
        await Future<void>.delayed(Duration.zero);
        auth.emitError(Exception('raw provider and network detail'));
        await Future<void>.delayed(Duration.zero);

        final failed = container.read(authControllerProvider).session;
        expect(failed.status, AuthStatus.failure);
        expect(failed.message, SafeErrorMapper.serverMessage);

        await container.read(authControllerProvider.notifier).retryBootstrap();
        expect(
          container.read(authControllerProvider).session.status,
          AuthStatus.signedInComplete,
        );
      }, (error, stackTrace) => uncaught.add(error));

      expect(uncaught, isEmpty);
    },
  );

  group('editProfileNickname', () {
    Future<AuthSessionState> restore({bool complete = true}) async {
      auth.session = const AuthUserSession(userId: 'a');
      auth.onboardingComplete = complete;
      container.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);
      return container.read(authControllerProvider).session;
    }

    test(
      'normalizes once and keeps the completed profile and draft separate',
      () async {
        final session = await restore();
        final controller = container.read(authControllerProvider.notifier);
        seedPlan();
        expect(await controller.editProfileNickname('  An  ', session), isTrue);
        expect(profile.calls, 1);
        expect(profile.submittedNickname, 'An');
        final updated = container.read(authControllerProvider).session;
        expect(updated.nickname, 'An');
        expect(updated.userId, session.userId);
        expect(updated.status, AuthStatus.signedInComplete);
        expect(container.read(nicknameDraftControllerProvider), 'Alex');
        expect(persistence.calls, 0);
        expect(await controller.editProfileNickname('Other', session), isFalse);
        expect(profile.calls, 1);
      },
    );

    test('rejects incomplete accounts without invoking the gateway', () async {
      final session = await restore(complete: false);
      final controller = container.read(authControllerProvider.notifier);
      expect(await controller.editProfileNickname('An', session), isFalse);
      expect(profile.calls, 0);
    });

    test(
      'rejects malformed input, session copies, and a changed SDK user',
      () async {
        final session = await restore();
        final controller = container.read(authControllerProvider.notifier);
        for (final input in ['  ', ' A ', 'x' * 25]) {
          expect(await controller.editProfileNickname(input, session), isFalse);
        }
        expect(
          await controller.editProfileNickname('An', session.copyWith()),
          isFalse,
        );
        auth.session = const AuthUserSession(userId: 'b');
        expect(await controller.editProfileNickname('An', session), isFalse);
        expect(profile.calls, 0);
      },
    );

    test(
      'failed sign-out preserves editing only for the same SDK owner',
      () async {
        final session = await restore();
        final controller = container.read(authControllerProvider.notifier);
        auth.nextError = Exception('sign-out failed');
        expect(await controller.signOut(), isFalse);
        expect(container.read(authControllerProvider).session, same(session));
        expect(await controller.editProfileNickname('An', session), isTrue);
        expect(profile.calls, 1);
      },
    );

    test(
      'an account switch hides the old profile while the next lookup waits',
      () async {
        final session = await restore();
        final controller = container.read(authControllerProvider.notifier);
        seedPlan();
        final pending = profile.delayNextCompletion();
        final edit = controller.editProfileNickname('An', session);
        final lookup = auth.delayNextOnboardingLookup();
        auth.nickname = 'New user';
        auth.emit(const AuthUserSession(userId: 'b'));
        await Future<void>.delayed(Duration.zero);

        final masked = container.read(authControllerProvider).session;
        expect(masked.status, AuthStatus.bootstrapping);
        expect(masked.nickname, isNull);
        expect(masked.userId, isNull);
        expect(container.read(nicknameDraftControllerProvider), isEmpty);
        expect(container.read(onboardingControllerProvider).dailyPlan, isNull);
        expect(await controller.editProfileNickname('Other', session), isFalse);
        lookup.complete(true);
        await Future<void>.delayed(Duration.zero);
        pending.complete('An');
        expect(await edit, isFalse);
        final current = container.read(authControllerProvider).session;
        expect(current.userId, 'b');
        expect(current.nickname, 'New user');
        expect(profile.calls, 1);
      },
    );

    test('a failed save keeps the old name and allows a retry', () async {
      final session = await restore();
      final controller = container.read(authControllerProvider.notifier);
      profile.nextError = Exception('raw internal detail');
      expect(await controller.editProfileNickname('An', session), isFalse);
      expect(container.read(authControllerProvider).session, same(session));
      expect(container.read(authControllerProvider).errorMessage, isNull);
      expect(await controller.editProfileNickname('An', session), isTrue);
    });

    test(
      'rejects duplicate edits and stale completions after sign-out and return',
      () async {
        final session = await restore();
        final controller = container.read(authControllerProvider.notifier);
        final pending = profile.delayNextCompletion();
        final first = controller.editProfileNickname('An', session);
        expect(await controller.editProfileNickname('Other', session), isFalse);
        expect(profile.calls, 1);
        expect(await controller.signOut(), isTrue);
        auth.emit(const AuthUserSession(userId: 'a'));
        await Future<void>.delayed(Duration.zero);
        final fresh = container.read(authControllerProvider).session;
        expect(fresh.onboardingComplete, isTrue);
        expect(await controller.editProfileNickname('New', fresh), isTrue);
        pending.complete('An');
        expect(await first, isFalse);
        expect(container.read(authControllerProvider).session.nickname, 'New');
      },
    );

    test(
      'a pending same-user lookup invalidates old edits before state changes',
      () async {
        final session = await restore();
        final controller = container.read(authControllerProvider.notifier);
        final pending = profile.delayNextCompletion();
        final first = controller.editProfileNickname('An', session);
        final resolving = auth.delayNextOnboardingLookup();
        auth.emit(const AuthUserSession(userId: 'a'));
        await Future<void>.delayed(Duration.zero);
        expect(container.read(authControllerProvider).session, same(session));
        expect(await controller.editProfileNickname('Other', session), isFalse);
        pending.complete('An');
        expect(await first, isFalse);
        expect(profile.calls, 1);
        resolving.complete(true);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(authControllerProvider).session.nickname,
          session.nickname,
        );
      },
    );
  });

  test('signed out invalidates delayed session resolution', () async {
    final delayedA = auth.delayNextOnboardingLookup();
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);

    auth.emit(const AuthUserSession(userId: 'user-a'));
    await Future<void>.delayed(Duration.zero);
    auth.emit(null);
    await Future<void>.delayed(Duration.zero);
    delayedA.complete(true);
    await Future<void>.delayed(Duration.zero);

    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedOut,
    );
  });

  test('new user resolution wins when older user completes last', () async {
    final delayedA = auth.delayNextOnboardingLookup();
    final delayedB = auth.delayNextOnboardingLookup();
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);

    auth.emit(const AuthUserSession(userId: 'user-a'));
    await Future<void>.delayed(Duration.zero);
    auth.emit(const AuthUserSession(userId: 'user-b'));
    await Future<void>.delayed(Duration.zero);
    delayedB.complete(true);
    await Future<void>.delayed(Duration.zero);
    delayedA.complete(false);
    await Future<void>.delayed(Duration.zero);

    final session = container.read(authControllerProvider).session;
    expect(session.userId, 'user-b');
    expect(session.status, AuthStatus.signedInComplete);
  });

  test('stale failure cannot replace newer successful session', () async {
    final delayedA = auth.delayNextOnboardingLookup();
    final delayedB = auth.delayNextOnboardingLookup();
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);

    auth.emit(const AuthUserSession(userId: 'user-a'));
    await Future<void>.delayed(Duration.zero);
    auth.emit(const AuthUserSession(userId: 'user-b'));
    await Future<void>.delayed(Duration.zero);
    delayedB.complete(true);
    await Future<void>.delayed(Duration.zero);
    delayedA.completeError(Exception('stale raw failure'));
    await Future<void>.delayed(Duration.zero);

    final session = container.read(authControllerProvider).session;
    expect(session.userId, 'user-b');
    expect(session.status, AuthStatus.signedInComplete);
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
    expect(profile.calls, 1);
    expect(profile.submittedNickname, 'Alex');
    expect(persistence.calls, 1);
    expect(persistence.payload?.dailyPlan, isNotNull);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInComplete,
    );
    expect(container.read(onboardingControllerProvider).isCompleted, isTrue);
  });

  testWidgets('successful completion cancels resend cooldown ticks', (
    tester,
  ) async {
    seedPlan();
    final controller = container.read(authControllerProvider.notifier);
    await tester.pump();
    controller.prepareOtpForEmail('alex@example.com');
    expect(await controller.verifyOtp('123456'), isTrue);
    expect(container.read(authControllerProvider).resendSecondsRemaining, 0);

    await tester.pump(const Duration(seconds: 2));
    expect(container.read(authControllerProvider).resendSecondsRemaining, 0);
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
      expect(profile.calls, 1);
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
    await Future<void>.delayed(Duration.zero);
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

  test('missing profile resolves to an invariant bootstrap failure', () async {
    auth.session = const AuthUserSession(userId: 'missing-profile-user');
    auth.profileStatus = OnboardingProfileStatus.missing;
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final state = container.read(authControllerProvider);
    expect(state.session.status, AuthStatus.failure);
    expect(state.session.userId, 'missing-profile-user');
    expect(state.session.message, AuthController.missingProfileMessage);
  });

  test('completed legacy profile without nickname requires setup', () async {
    auth.profileStatus = OnboardingProfileStatus.nicknameRequired;
    final controller = container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);

    expect(
      await controller.signIn(email: 'alex@example.com', password: 'password1'),
      isTrue,
    );
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInNeedsNickname,
    );
    expect(await controller.submitNickname('  Nguyễn An  '), isTrue);
    expect(profile.calls, 1);
    expect(profile.submittedNickname, 'Nguyễn An');
    expect(persistence.calls, 0);
    expect(
      container.read(authControllerProvider).session.status,
      AuthStatus.signedInComplete,
    );
  });

  test('complete user completion action never persists again', () async {
    auth.profileStatus = OnboardingProfileStatus.complete;
    final controller = container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    expect(
      await controller.signIn(email: 'alex@example.com', password: 'password1'),
      isTrue,
    );

    expect(await controller.completeSignedInOnboarding(), isTrue);
    expect(persistence.calls, 0);
  });

  test('unconfirmed sign in preserves email for OTP recovery', () async {
    auth.nextError = const AuthFailure(
      'Hãy xác nhận email trước khi đăng nhập.',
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

  test(
    'transient clearing preserves pending signup and profile invariant',
    () async {
      final controller = container.read(authControllerProvider.notifier);
      controller.prepareOtpForEmail('alex@example.com');
      final otpOwner = controller.openTransientScope(AuthTransientScope.otp);
      controller.clearTransientScope(otpOwner);
      expect(
        container.read(authControllerProvider).session.pendingEmail,
        'alex@example.com',
      );

      auth.session = const AuthUserSession(userId: 'missing-profile-user');
      auth.profileStatus = OnboardingProfileStatus.missing;
      auth.emit(auth.session);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final signInOwner = controller.openTransientScope(
        AuthTransientScope.signIn,
      );
      controller.clearTransientScope(signInOwner);

      final state = container.read(authControllerProvider);
      expect(state.session.status, AuthStatus.failure);
      expect(state.session.message, AuthController.missingProfileMessage);
      controller.clearPendingSignup();
    },
  );

  test('late OTP failure is ignored after Verify scope is abandoned', () async {
    seedPlan();
    final controller = container.read(authControllerProvider.notifier);
    controller.prepareOtpForEmail('alex@example.com');
    final owner = controller.openTransientScope(AuthTransientScope.otp);
    final delayed = auth.delayNextVerify();
    final verification = controller.verifyOtp('123456', operationOwner: owner);
    await Future<void>.delayed(Duration.zero);
    controller.clearTransientScope(owner);
    controller.closeTransientScope(owner);
    delayed.completeError(const AuthFailure('Late OTP failure.'));

    expect(await verification, isFalse);
    final state = container.read(authControllerProvider);
    expect(state.errorMessage, isNull);
    expect(state.isSubmitting, isFalse);
    expect(persistence.calls, 0);
    controller.clearPendingSignup();
  });

  test('owner A cleanup cannot clear owner B transient error', () async {
    final controller = container.read(authControllerProvider.notifier);
    final ownerA = controller.openTransientScope(AuthTransientScope.signIn);
    final ownerB = controller.openTransientScope(AuthTransientScope.signIn);
    auth.nextError = const AuthFailure('Owner B failure.');

    expect(
      await controller.signIn(
        email: 'alex@example.com',
        password: 'password1',
        operationOwner: ownerB,
      ),
      isFalse,
    );
    controller.clearTransientScope(ownerA);

    final state = container.read(authControllerProvider);
    expect(
      state.errorFor(AuthTransientScope.signIn, ownerB),
      'Owner B failure.',
    );
    controller.closeTransientScope(ownerA);
    controller.closeTransientScope(ownerB);
  });

  testWidgets('late resend failure is ignored after Verify is abandoned', (
    tester,
  ) async {
    final controller = container.read(authControllerProvider.notifier);
    controller.prepareOtpForEmail('alex@example.com');
    await tester.pump(const Duration(seconds: 60));
    final owner = controller.openTransientScope(AuthTransientScope.otp);
    final delayed = auth.delayNextResend();
    final resend = controller.resendOtp(operationOwner: owner);
    await tester.pump();
    final resendExpectation = expectLater(resend, completion(isFalse));
    controller.clearTransientScope(owner);
    controller.closeTransientScope(owner);
    auth.nextError = const AuthFailure('Late resend failure.');
    delayed.complete();
    await tester.pump();

    await resendExpectation;
    final state = container.read(authControllerProvider);
    expect(state.errorMessage, isNull);
    expect(state.isResending, isFalse);
    controller.clearPendingSignup();
  });

  test(
    'late onboarding failure is ignored after plan scope is abandoned',
    () async {
      seedPlan();
      auth.session = const AuthUserSession(userId: 'user-1');
      auth.profileStatus = OnboardingProfileStatus.incomplete;
      final controller = container.read(authControllerProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final owner = controller.openTransientScope(
        AuthTransientScope.onboarding,
      );
      final delayed = persistence.delayNextCompletion();
      final completion = controller.completeSignedInOnboarding(
        operationOwner: owner,
      );
      await Future<void>.delayed(Duration.zero);
      controller.clearTransientScope(owner);
      controller.closeTransientScope(owner);
      delayed.completeError(Exception('late persistence failure'));

      expect(await completion, isFalse);
      final state = container.read(authControllerProvider);
      expect(state.errorMessage, isNull);
      expect(state.persistenceFailed, isFalse);
      expect(state.isSubmitting, isFalse);
      expect(state.session.status, AuthStatus.signedInIncomplete);
    },
  );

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
    expect(container.read(nicknameDraftControllerProvider), isEmpty);
  });

  test('sign out clears pending signup after failed OTP persistence', () async {
    seedPlan();
    persistence.nextError = Exception('offline');
    final controller = container.read(authControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    controller.prepareOtpForEmail('alex@example.com');
    expect(await controller.verifyOtp('123456'), isFalse);
    expect(
      container.read(authControllerProvider).session.pendingEmail,
      'alex@example.com',
    );

    expect(await controller.signOut(), isTrue);
    final state = container.read(authControllerProvider);
    expect(state.session.status, AuthStatus.signedOut);
    expect(state.session.pendingEmail, isNull);
    expect(container.read(onboardingControllerProvider).dailyPlan, isNull);
  });

  testWidgets('sign out cancels resend cooldown ticks', (tester) async {
    final controller = container.read(authControllerProvider.notifier);
    await tester.pump();
    controller.prepareOtpForEmail('alex@example.com');
    expect(container.read(authControllerProvider).resendSecondsRemaining, 60);

    expect(await controller.signOut(), isTrue);
    expect(container.read(authControllerProvider).resendSecondsRemaining, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(container.read(authControllerProvider).resendSecondsRemaining, 0);
  });
}

class _AuthWithDelayedSignOut extends FakeAuthenticationGateway {
  Completer<void>? signOutReply;
  @override
  Future<void> signOut() => signOutReply?.future ?? super.signOut();
}
