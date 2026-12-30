import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/data/social_auth.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';
import 'package:noura/features/profile/application/nickname_draft_controller.dart';
import '../../helpers/auth_fakes.dart';

class _Social implements SocialAuth {
  final calls = <SocialAccount>[];
  Set<SocialAccount> enabled = SocialAccount.values.toSet();
  bool failed = false;
  Completer<void>? wait;
  int queries = 0;
  @override
  Future<Set<SocialAccount>> available() async {
    queries++;
    final wasOffline = failed;
    await wait?.future;
    if (wasOffline) throw StateError('offline');
    return enabled;
  }

  @override
  Future<bool> open(SocialAccount account) async {
    calls.add(account);
    return true;
  }
}

void main() {
  late FakeAuthenticationGateway auth;
  late FakeOnboardingPersistenceGateway persistence;
  late _Social social;
  late ProviderContainer container;
  setUp(() {
    auth = FakeAuthenticationGateway();
    persistence = FakeOnboardingPersistenceGateway();
    social = _Social();
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        onboardingPersistenceGatewayProvider.overrideWithValue(persistence),
        profileGatewayProvider.overrideWithValue(FakeProfileGateway()),
        socialAuthProvider.overrideWithValue(social),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await auth.dispose();
  });

  Future<GoRouter> showPage(WidgetTester tester, {bool signup = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const NouraApp()),
    );
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    if (signup) {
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
    router.go(signup ? AppRoutes.signUpPath : AppRoutes.signInPath);
    await tester.pumpAndSettle();
    return router;
  }

  final retry = find.byKey(const Key('auth-retry-social'));
  Future<void> resume(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
  }

  for (final online in [true, false]) {
    testWidgets(
      'resume while settings are pending retries once, online=$online',
      (t) async {
        social.failed = true;
        social.wait = Completer<void>();
        await showPage(t);
        expect(social.queries, 1);
        social.failed = !online;
        await resume(t);
        await resume(t);
        expect(social.queries, 1);
        social.wait!.complete();
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 10));
        expect(social.queries, 2);
        expect(
          find.byKey(const Key('auth-google')),
          online ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const Key('auth-facebook')),
          online ? findsOneWidget : findsNothing,
        );
        expect(retry, online ? findsNothing : findsOneWidget);
        expect(social.calls, isEmpty);
      },
    );
  }

  for (final signup in [false, true]) {
    testWidgets(
      'retry after offline at large text without submitting, signup=$signup',
      (t) async {
        social.failed = true;
        t.platformDispatcher.textScaleFactorTestValue = 1.8;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await showPage(t, signup: signup);
        expect(retry, findsOneWidget);
        await t.enterText(
          find.byKey(const Key('auth-email')),
          'qa@example.invalid',
        );
        social.failed = false;
        social.wait = Completer<void>();
        await t.ensureVisible(retry);
        await t.pumpAndSettle();
        await t.tap(retry);
        await t.tap(retry);
        await t.pump();
        expect(social.queries, 2);
        social.wait!.complete();
        await t.pumpAndSettle();
        expect(social.queries, 2);
        expect(find.byKey(const Key('auth-google')), findsOneWidget);
        expect(find.byKey(const Key('auth-facebook')), findsOneWidget);
        expect(retry, findsNothing);
        expect(find.text('qa@example.invalid'), findsOneWidget);
        expect(social.calls, isEmpty);
      },
    );
  }

  testWidgets('disabled providers do not show a network failure', (t) async {
    social.enabled = {};
    await showPage(t);
    await resume(t);
    expect(social.queries, 1);
    expect(retry, findsNothing);
    expect(find.byKey(const Key('auth-google')), findsNothing);
  });
  testWidgets('settings timeout stays idle until manual retry', (t) async {
    social.wait = Completer<void>();
    await showPage(t);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 10));
    expect(social.queries, 1);
    expect(retry, findsOneWidget);
    social.wait!.complete();
    await t.pumpAndSettle();
    expect(retry, findsOneWidget);
    expect(social.calls, isEmpty);
  });
  testWidgets('late success does not trigger an additional request', (t) async {
    social.wait = Completer<void>();
    await showPage(t);
    await resume(t);
    social.wait!.complete();
    await t.pumpAndSettle();
    expect(social.queries, 1);
    expect(find.byKey(const Key('auth-google')), findsOneWidget);
    expect(retry, findsNothing);
  });
}
