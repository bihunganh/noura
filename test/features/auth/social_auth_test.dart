import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/data/social_auth.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';
import 'package:noura/features/profile/application/nickname_draft_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthException,
        AuthFlowType,
        AuthClientOptions,
        GotrueAsyncStorage,
        SupabaseClient;

import '../../helpers/auth_fakes.dart';
import '../../helpers/m6_capture.dart';

class _VolatileStorage extends GotrueAsyncStorage {
  final items = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => items[key];
  @override
  Future<void> removeItem({required String key}) async {
    items.remove(key);
  }

  @override
  Future<void> setItem({required String key, required String value}) async {
    items[key] = value;
  }
}

class _Social implements SocialAuth {
  final calls = <SocialAccount>[];
  Set<SocialAccount> enabled = SocialAccount.values.toSet();
  bool failed = false;
  Completer<bool>? pending;
  @override
  Future<Set<SocialAccount>> available() async {
    if (failed) throw StateError('offline');
    return enabled;
  }

  @override
  Future<bool> open(SocialAccount account) async {
    calls.add(account);
    return pending?.future ?? Future.value(true);
  }
}

void main() {
  test('Facebook callback marker keeps a single PKCE code intact', () async {
    const base = M6SocialAuth.redirect;
    final callback = Uri.parse('$base?code=demo-code#_=_');
    expect(M6SocialAuth.isCodeCallback(callback), isTrue);
    for (final invalid in [
      '$base#_=_',
      '$base?code=#_=_',
      '$base?code=a&code=b#_=_',
      '$base?code=a&state=b#_=_',
      '$base?code=a#_=_&access_token=b',
      '$base?code=a#_=_&code=b',
      '$base?code=a#other',
      '$base/extra?code=a#_=_',
      'https://auth/callback?code=a#_=_',
    ]) {
      expect(
        M6SocialAuth.isCodeCallback(Uri.parse(invalid)),
        isFalse,
        reason: invalid,
      );
    }
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://unit.invalid',
      'dummy',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          '{"error":"invalid_grant","msg":"test only"}',
          400,
          headers: {'content-type': 'application/json'},
        );
      }),
      authOptions: AuthClientOptions(
        authFlowType: M6SocialAuth.options.authFlowType,
        pkceAsyncStorage: _VolatileStorage(),
        autoRefreshToken: false,
      ),
    );
    addTearDown(client.dispose);
    await client.auth.getOAuthSignInUrl(
      provider: SocialAccount.facebook.provider,
      redirectTo: base,
      scopes: 'email',
    );
    // A rejected test exchange must not create a session.
    await expectLater(
      client.auth.getSessionFromUrl(callback),
      throwsA(isA<AuthException>()),
    );
    final req = requests.single;
    expect(req.method, 'POST');
    expect(req.url.path, '/auth/v1/token');
    expect(req.url.queryParameters['grant_type'], 'pkce');
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    expect(body['auth_code'], 'demo-code');
    expect(body['code_verifier'], isNotEmpty);
    expect(client.auth.currentSession, isNull);
  });

  test('M6 only accepts its own single PKCE code', () {
    const link = M6SocialAuth.redirect;
    expect(M6SocialAuth.options.authFlowType, AuthFlowType.pkce);
    expect(M6SocialAuth.isCodeCallback(Uri.parse('$link?code=a-b_1')), isTrue);
    for (final url in [
      '$link?code=',
      '$link?code=a&code=b',
      '$link?code=a#access_token=b',
      '$link?access_token=b',
      '$link?error=access_denied',
      '$link?code=a&error=b',
      '$link/other?code=a',
      'com.example.noura.assistantm6dev://auth:123/callback?code=a',
      'com.example.noura.assistantm6dev://other/callback?code=a',
      'https://auth/callback?code=a',
    ]) {
      expect(M6SocialAuth.isCodeCallback(Uri.parse(url)), isFalse, reason: url);
    }
    final xml = File(
      'android/app/src/recordsDev/AndroidManifest.xml',
    ).readAsStringSync();
    for (final item in [Uri.parse(link).scheme, 'auth', '/callback']) {
      expect(xml, contains('"$item"'));
    }
    expect(xml, contains('flutter_deeplinking_enabled'));
  });

  test(
    'settings use a public request, strict booleans and no bearer',
    () async {
      const config = SupabaseConfig(
        url: 'https://unit.invalid',
        publishableKey: 'sb_publishable_dummy',
      );
      final httpClient = MockClient((request) async {
        expect(request.url.toString(), 'https://unit.invalid/auth/v1/settings');
        expect(request.method, 'GET');
        expect(request.headers['apikey'], config.publishableKey);
        expect(request.headers.containsKey('authorization'), isFalse);
        expect(request.followRedirects, isFalse);
        return http.Response(
          '{"external":{"google":true,"facebook":"true","github":true}}',
          200,
        );
      });
      expect(await M6SocialAuth.readSettings(config, httpClient), {
        SocialAccount.google,
      });
      expect(
        await M6SocialAuth.readSettings(
          config,
          MockClient((_) async => http.Response('unavailable', 503)),
        ),
        isEmpty,
      );
    },
  );
  test(
    'SDK generates S256 proof and correct external redirects offline',
    () async {
      final storage = _VolatileStorage();
      final client = SupabaseClient(
        'https://unit.invalid',
        'dummy',
        authOptions: AuthClientOptions(
          authFlowType: M6SocialAuth.options.authFlowType,
          pkceAsyncStorage: storage,
          autoRefreshToken: false,
        ),
      );
      addTearDown(client.dispose);
      for (final account in SocialAccount.values) {
        final response = await client.auth.getOAuthSignInUrl(
          provider: account.provider,
          redirectTo: M6SocialAuth.redirect,
          scopes: account == SocialAccount.facebook ? 'email' : null,
        );
        final uri = Uri.parse(response.url);
        expect(uri.path, '/auth/v1/authorize');
        expect(uri.queryParameters['provider'], account.name);
        expect(uri.queryParameters['redirect_to'], M6SocialAuth.redirect);
        expect(uri.queryParameters['code_challenge_method'], 's256');
        expect(uri.queryParameters['code_challenge'], isNotEmpty);
        if (account == SocialAccount.facebook) {
          expect(uri.queryParameters['scopes'], 'email');
        }
        expect(storage.items, isNotEmpty);
        expect(client.auth.currentSession, isNull);
      }
    },
  );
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

  for (final account in SocialAccount.values) {
    testWidgets(
      '${account.name} waits for the SDK session and existing profile',
      (tester) async {
        social.enabled = {account};
        auth.onboardingComplete = true;
        final router = await showPage(tester);
        final button = find.byKey(Key('auth-${account.name}'));
        expect(find.textContaining('Tiếp tục với'), findsOneWidget);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(social.calls, [account]);
        expect(auth.signInCalls, 0);
        expect(auth.signUpCalls, 0);
        expect(
          router.routeInformationProvider.value.uri.path,
          AppRoutes.signInPath,
        );
        auth.emit(const AuthUserSession(userId: 'returning'));
        await tester.pumpAndSettle();
        expect(
          router.routeInformationProvider.value.uri.path,
          AppRoutes.todayPath,
        );
        expect(persistence.calls, 0);
      },
    );
  }
  for (final account in SocialAccount.values) {
    for (final complete in [false, true]) {
      testWidgets(
        'pushed plan signup returns from ${account.name}, complete=$complete',
        (tester) async {
          auth.onboardingComplete = complete;
          auth.nickname = complete ? 'Existing' : null;
          final router = await showPage(tester, signup: true);
          router.go(AppRoutes.welcomePath);
          await tester.pumpAndSettle();
          unawaited(router.pushNamed<void>(AppRoutes.planName));
          await tester.pumpAndSettle();
          final start = find.text('Tạo tài khoản và lưu kế hoạch');
          await tester.ensureVisible(start);
          await tester.tap(start);
          await tester.pumpAndSettle();
          final button = find.byKey(Key('auth-${account.name}'));
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(social.calls, [account]);
          auth.emit(const AuthUserSession(userId: 'oauth'));
          await tester.pumpAndSettle();
          expect(button, findsNothing);
          expect(
            router.routerDelegate.currentConfiguration.last.matchedLocation,
            complete ? AppRoutes.todayPath : AppRoutes.planPath,
          );
          if (!complete) {
            expect(find.text('Lưu kế hoạch'), findsOneWidget);
            expect(container.read(nicknameDraftControllerProvider), 'Alex');
          }
          expect(persistence.calls, 0);
          if (!complete) {
            final save = find.text('Lưu kế hoạch');
            await tester.ensureVisible(save);
            await tester.tap(save);
            await tester.pumpAndSettle();
            expect(persistence.calls, 1);
            expect(
              router.routerDelegate.currentConfiguration.last.matchedLocation,
              AppRoutes.todayPath,
            );
          }
        },
      );
    }
    testWidgets(
      'pushed welcome login can retry ${account.name} after browser dismissal',
      (tester) async {
        auth.nickname = null;
        final router = await showPage(tester);
        router.go(AppRoutes.welcomePath);
        await tester.pumpAndSettle();
        final start = find.byKey(const Key('welcome-sign-in'));
        await tester.ensureVisible(start);
        await tester.tap(start);
        await tester.pumpAndSettle();
        final button = find.byKey(Key('auth-${account.name}'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(social.calls, [account, account]);
        auth.emit(const AuthUserSession(userId: 'new'));
        await tester.pumpAndSettle();
        expect(button, findsNothing);
        expect(find.byKey(const Key('nickname-input')), findsOneWidget);
        expect(persistence.calls, 0);
      },
    );
  }
  testWidgets('new account with a plan returns for explicit confirmation', (
    tester,
  ) async {
    final router = await showPage(tester, signup: true);
    final button = find.byKey(const Key('auth-facebook'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    auth.emit(const AuthUserSession(userId: 'new'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.planPath);
    expect(find.text('Lưu kế hoạch'), findsOneWidget);
    expect(persistence.calls, 0);
  });
  for (final androidBack in [false, true]) {
    testWidgets('nickname back after Facebook sign-in, system=$androidBack', (
      tester,
    ) async {
      if (androidBack) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.8;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      auth.nickname = null;
      final router = await showPage(tester);
      await tester.tap(find.byKey(const Key('auth-facebook')));
      await tester.pumpAndSettle();
      auth.emit(const AuthUserSession(userId: 'new-facebook'));
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('nickname-input'));
      Future<void> back() async {
        if (androidBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byKey(const Key('nickname-back')));
        }
        await tester.pumpAndSettle();
      }

      await back();
      expect(find.text('Quay lại đăng nhập?'), findsOneWidget);
      await tester.tap(find.text('Ở lại'));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 0);
      expect(field, findsOneWidget);
      await tester.enterText(field, 'An');
      await tester.pumpAndSettle();
      await back();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('An'), findsOneWidget);
      expect(auth.signOutCalls, 0);
      await back();
      await tester.tap(find.byKey(const Key('nickname-confirm-sign-out')));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 1);
      expect(auth.currentSession, isNull);
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.signInPath,
      );
      expect(find.byKey(const Key('auth-google')), findsOneWidget);
      expect(container.read(nicknameDraftControllerProvider), isEmpty);
      expect(persistence.calls, 0);
    });
  }

  testWidgets('nickname back retains the current account on sign-out error', (
    tester,
  ) async {
    auth.nickname = null;
    final router = await showPage(tester);
    auth.emit(const AuthUserSession(userId: 'new-google'));
    await tester.pumpAndSettle();
    auth.nextError = const AuthFailure('PRIVATE_DETAIL');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nickname-confirm-sign-out')));
    await tester.pumpAndSettle();
    expect(auth.currentSession?.userId, 'new-google');
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.onboardingNicknamePath,
    );
    expect(find.textContaining('Chưa đăng xuất được'), findsOneWidget);
    expect(find.textContaining('PRIVATE_DETAIL'), findsNothing);
    expect(find.byKey(const Key('nickname-input')), findsOneWidget);
    expect(persistence.calls, 0);
  });

  testWidgets('Android Back can leave required nickname on a legacy account', (
    tester,
  ) async {
    auth.profileStatus = OnboardingProfileStatus.nicknameRequired;
    final router = await showPage(tester);
    auth.emit(const AuthUserSession(userId: 'legacy'));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.nicknamePath,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Quay lại đăng nhập?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('nickname-confirm-sign-out')));
    await tester.pumpAndSettle();
    expect(auth.signOutCalls, 1);
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.signInPath,
    );
    expect(persistence.calls, 0);
  });

  testWidgets('first social sign-in without draft needs onboarding', (
    tester,
  ) async {
    await loadM6Fonts();
    auth.nickname = null;
    final router = await showPage(tester);
    auth.emit(const AuthUserSession(userId: 'new'));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.onboardingNicknamePath,
    );
    await captureM6(tester, 'nickname-320-8034');
    tester.view.physicalSize = const Size(412, 892);
    await tester.pumpAndSettle();
    await captureM6(tester, 'nickname-412-8034');
    expect(persistence.calls, 0);
  });
  testWidgets(
    'failed browser launch unlocks email, blocks double tap and protects errors',
    (tester) async {
      social.pending = Completer<bool>();
      await showPage(tester);
      final button = find.byKey(const Key('auth-google'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.tap(button);
      expect(social.calls, [SocialAccount.google]);
      social.pending!.completeError(StateError('PRIVATE_DETAIL'));
      await tester.pumpAndSettle();
      expect(find.textContaining('PRIVATE_DETAIL'), findsNothing);
      expect(find.textContaining('Chưa mở được Google'), findsOneWidget);
      expect(container.read(authControllerProvider).isSubmitting, isFalse);
      expect(auth.currentSession, isNull);
    },
  );
  void expectEmailCentered(WidgetTester tester) {
    final divider = find.byKey(const Key('auth-email-divider'));
    final label = find.byKey(const Key('auth-email-divider-label'));
    final rules = find.descendant(of: divider, matching: find.byType(Divider));
    expect(rules, findsNWidgets(2));
    final mid = tester.getCenter(label);
    final field = tester.getCenter(find.byKey(const Key('auth-email')));
    expect(mid.dx, closeTo(field.dx, .5));
    expect(mid.dx, closeTo(tester.getCenter(divider).dx, .5));
    for (final rule in [rules.first, rules.last]) {
      expect(tester.getCenter(rule).dy, closeTo(mid.dy, .5));
    }
    expect(
      tester.getSize(rules.first).width,
      closeTo(tester.getSize(rules.last).width, .5),
    );
  }

  for (final signup in [false, true]) {
    testWidgets(
      'email and both social actions fit small and large text (signup=$signup)',
      (tester) async {
        await loadM6Fonts();
        await showPage(tester, signup: signup);
        tester.view.physicalSize = const Size(390, 844);
        tester.platformDispatcher.platformBrightnessTestValue = signup
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await tester.pumpAndSettle();
        expectEmailCentered(tester);
        await captureM6(
          tester,
          signup ? 'social-signup-8034' : 'social-signin-8034',
        );
        tester.view.physicalSize = const Size(320, 740);
        tester.platformDispatcher.textScaleFactorTestValue = 1.8;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        expectEmailCentered(tester);
        for (final id in [
          'auth-google',
          'auth-facebook',
          'auth-email',
          'auth-password',
        ]) {
          final item = find.byKey(Key(id));
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          expect(item.hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'resume recovers social buttons without losing email or submitting',
    (tester) async {
      social.failed = true;
      await showPage(tester);
      expect(find.byKey(const Key('auth-google')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('auth-email')),
        'qa@example.invalid',
      );
      await tester.enterText(
        find.byKey(const Key('auth-password')),
        'fake-fixture',
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      social.failed = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('auth-google')), findsOneWidget);
      expect(find.byKey(const Key('auth-facebook')), findsOneWidget);
      expect(find.text('qa@example.invalid'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).last)
            .controller
            .text,
        'fake-fixture',
      );
      expect(social.calls, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('settings unavailable keeps email usable', (tester) async {
    social.failed = true;
    await showPage(tester);
    expect(find.textContaining('Tiếp tục với'), findsNothing);
    expect(find.byKey(const Key('auth-email')), findsOneWidget);
    expect(find.byKey(const Key('auth-password')), findsOneWidget);
  });
}
