import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';

import '../../helpers/auth_fakes.dart';

void main() {
  Future<void> pumpRoute(
    WidgetTester tester, {
    required String location,
    required AuthViewState authState,
    String nicknameDraft = 'Noura user',
    bool progressCandidateLanding = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final gateway = FakeAuthenticationGateway();
    addTearDown(gateway.dispose);
    final router = createAppRouter(
      initialLocation: location,
      progressCandidateLanding: progressCandidateLanding,
      readAuth: () => authState,
      readNicknameDraft: () => nicknameDraft,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(gateway),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            FakeOnboardingPersistenceGateway(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    if (authState.session.status == AuthStatus.bootstrapping) {
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets('Review deep link requires a completed profile', (tester) async {
    await pumpRoute(
      tester,
      location: AppRoutes.reviewPath,
      authState: const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      ),
    );
    expect(find.text('Fuel your progress.'), findsOneWidget);
    expect(find.text('Tổng kết giai đoạn'), findsNothing);
  });

  testWidgets('C11 candidate stays confined to Progress on Review links', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: AppRoutes.reviewPath,
      progressCandidateLanding: true,
      authState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'user-1',
        ),
      ),
    );
    expect(find.byType(ProgressPage), findsOneWidget);
    expect(find.text('Xem tổng kết giai đoạn'), findsNothing);
  });

  Future<void> pumpBootstrapResolution(
    WidgetTester tester, {
    required String location,
    required AuthViewState resolvedState,
    required Finder expectedDestination,
    int? selectedIndex,
    String nicknameDraft = 'Noura user',
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var authState = const AuthViewState();
    final refresh = ValueNotifier<int>(0);
    addTearDown(refresh.dispose);
    final gateway = FakeAuthenticationGateway();
    addTearDown(gateway.dispose);
    final router = createAppRouter(
      initialLocation: location,
      readAuth: () => authState,
      readNicknameDraft: () => nicknameDraft,
      refreshListenable: refresh,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(gateway),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            FakeOnboardingPersistenceGateway(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('splash-brand')), findsOneWidget);
    expect(expectedDestination, findsNothing);

    authState = resolvedState;
    refresh.value++;
    await tester.pumpAndSettle();
    expect(expectedDestination, findsOneWidget);
    if (selectedIndex != null) {
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        selectedIndex,
      );
    }
  }

  for (final path in [AppRoutes.workoutPath, AppRoutes.workoutSettingsPath]) {
    testWidgets(
      'candidate can reach existing Profile logout and return to Welcome',
      (tester) async {
        final gateway = FakeAuthenticationGateway(
          session: const AuthUserSession(userId: 'user-1'),
          onboardingComplete: true,
        );
        addTearDown(gateway.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authenticationGatewayProvider.overrideWithValue(gateway),
              onboardingPersistenceGatewayProvider.overrideWithValue(
                FakeOnboardingPersistenceGateway(),
              ),
            ],
            child: const NouraApp(
              progressCandidateLanding: true,
              minimumSplashDuration: Duration.zero,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final router = GoRouter.of(tester.element(find.byType(ProgressPage)));
        router.go(AppRoutes.profilePath);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('profile-sign-out')), findsOneWidget);
        await tester.tap(find.byKey(const Key('profile-sign-out')));
        await tester.pumpAndSettle();
        expect(gateway.signOutCalls, 1);
        expect(
          router.routeInformationProvider.value.uri.path,
          AppRoutes.welcomePath,
        );
        expect(find.byType(ProgressPage), findsNothing);
      },
    );

    for (final status in [
      AuthStatus.signedOut,
      AuthStatus.signedInIncomplete,
      AuthStatus.signedInNeedsNickname,
    ]) {
      testWidgets(
        'candidate landing preserves Auth/profile guard for $status',
        (tester) async {
          await pumpRoute(
            tester,
            location: '/progress',
            progressCandidateLanding: true,
            authState: AuthViewState(
              session: AuthSessionState(
                status: status,
                userId: status == AuthStatus.signedOut ? null : 'user-1',
              ),
            ),
          );
          expect(find.byType(ProgressPage), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
    for (final location in ['/bootstrap', '/today', '/auth/sign-in']) {
      testWidgets(
        'candidate complete session lands only on Progress from $location',
        (tester) async {
          final gateway = FakeAuthenticationGateway();
          addTearDown(gateway.dispose);
          final router = createAppRouter(
            initialLocation: location,
            progressCandidateLanding: true,
            readAuth: () => const AuthViewState(
              session: AuthSessionState(
                status: AuthStatus.signedInComplete,
                userId: 'user-1',
              ),
            ),
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authenticationGatewayProvider.overrideWithValue(gateway),
                onboardingPersistenceGatewayProvider.overrideWithValue(
                  FakeOnboardingPersistenceGateway(),
                ),
              ],
              child: MaterialApp.router(routerConfig: router),
            ),
          );
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, '/progress');
          expect(find.byType(ProgressPage), findsOneWidget);
        },
      );
    }

    testWidgets('signed out cannot open $path', (tester) async {
      await pumpRoute(
        tester,
        location: path,
        authState: const AuthViewState(
          session: AuthSessionState(status: AuthStatus.signedOut),
        ),
      );
      expect(find.text('Fuel your progress.'), findsOneWidget);
    });
    testWidgets(
      'complete bootstrap restores $path safely without configured backend',
      (tester) async {
        await pumpBootstrapResolution(
          tester,
          location: path,
          resolvedState: const AuthViewState(
            session: AuthSessionState(
              status: AuthStatus.signedInComplete,
              userId: 'user-1',
              nickname: 'Noura user',
            ),
          ),
          expectedDestination: find.text(
            path == AppRoutes.workoutPath ? 'Tập luyện' : 'Múi giờ tập luyện',
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('incomplete bootstrap cannot open $path', (tester) async {
      await pumpBootstrapResolution(
        tester,
        location: path,
        resolvedState: const AuthViewState(
          session: AuthSessionState(
            status: AuthStatus.signedInIncomplete,
            userId: 'user-1',
          ),
        ),
        expectedDestination: find.text(
          'What should your nutrition plan support?',
        ),
      );
    });
  }
  testWidgets('bootstrap shows loading without flashing Welcome', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/welcome',
      authState: const AuthViewState(),
    );
    expect(find.byKey(const Key('splash-brand')), findsOneWidget);
    expect(find.text('Fuel your progress.'), findsNothing);
  });

  testWidgets('auth-stream failure shows safe retry UI without raw details', (
    tester,
  ) async {
    final gateway = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'restored'),
      onboardingComplete: true,
    );
    final delayed = gateway.delayNextOnboardingLookup();
    addTearDown(() async {
      if (!delayed.isCompleted) delayed.complete(false);
      await gateway.dispose();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(gateway),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            FakeOnboardingPersistenceGateway(),
          ),
        ],
        child: const NouraApp(),
      ),
    );
    await tester.pump();
    gateway.emitError(Exception('raw network detail'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('Retry'), findsOneWidget);
    expect(
      find.text(
        "We couldn't complete your request right now. Please try again later.",
      ),
      findsOneWidget,
    );
    expect(find.textContaining('raw network detail'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('completed bootstrap preserves Diary deep link and tab', (
    tester,
  ) async {
    await pumpBootstrapResolution(
      tester,
      location: '/diary',
      resolvedState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'user-1',
        ),
      ),
      expectedDestination: find.byKey(const Key('nutrition-diary-page')),
      selectedIndex: 1,
    );
  });

  testWidgets('completed bootstrap preserves Progress deep link and tab', (
    tester,
  ) async {
    await pumpBootstrapResolution(
      tester,
      location: '/progress',
      resolvedState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'user-1',
        ),
      ),
      expectedDestination: find.byType(ProgressPage),
      selectedIndex: 3,
    );
  });

  testWidgets('signed-out bootstrap discards protected deep link', (
    tester,
  ) async {
    await pumpBootstrapResolution(
      tester,
      location: '/diary',
      resolvedState: const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      ),
      expectedDestination: find.text('Fuel your progress.'),
    );
  });

  testWidgets('incomplete bootstrap cannot restore protected deep link', (
    tester,
  ) async {
    await pumpBootstrapResolution(
      tester,
      location: '/profile',
      resolvedState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInIncomplete,
          userId: 'user-1',
        ),
      ),
      expectedDestination: find.text(
        'What should your nutrition plan support?',
      ),
    );
  });

  testWidgets('unsafe bootstrap redirect parameter is not restored', (
    tester,
  ) async {
    await pumpBootstrapResolution(
      tester,
      location: '/bootstrap?redirect=https://evil.example',
      resolvedState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'user-1',
        ),
      ),
      expectedDestination: find.byKey(const Key('nutrition-today-page')),
      selectedIndex: 0,
    );
  });

  testWidgets('signed-out protected route redirects to Welcome', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/today',
      authState: const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      ),
    );
    expect(find.text('Fuel your progress.'), findsOneWidget);
  });

  testWidgets('signed-out session may enter the public intro route', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/intro',
      authState: const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      ),
    );
    expect(find.text('Welcome to NOURA'), findsOneWidget);
  });

  testWidgets('logged-out launch never redirects Intro to nickname', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: AppRoutes.introPath,
      authState: const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      ),
      nicknameDraft: '',
    );

    expect(find.text('Welcome to NOURA'), findsOneWidget);
    expect(find.text('What should we call you?'), findsNothing);
  });

  testWidgets('completed session skips the intro and opens Today', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/intro',
      authState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'user-1',
        ),
      ),
    );
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
  });

  testWidgets('intro launch intent does not survive a completed session', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var authState = const AuthViewState();
    final refresh = ValueNotifier<int>(0);
    final gateway = FakeAuthenticationGateway();
    addTearDown(refresh.dispose);
    addTearDown(gateway.dispose);
    final router = createAppRouter(
      readAuth: () => authState,
      refreshListenable: refresh,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(gateway),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            FakeOnboardingPersistenceGateway(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    authState = const AuthViewState(
      session: AuthSessionState(
        status: AuthStatus.signedInComplete,
        userId: 'user-1',
      ),
    );
    refresh.value++;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);

    authState = const AuthViewState(
      session: AuthSessionState(status: AuthStatus.signedOut),
    );
    refresh.value++;
    await tester.pumpAndSettle();
    expect(find.text('Fuel your progress.'), findsOneWidget);
    expect(find.text('Welcome to NOURA'), findsNothing);
  });

  testWidgets('completed session skips public flow and opens Today', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/welcome',
      authState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'user-1',
        ),
      ),
    );
    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
  });

  testWidgets('incomplete session cannot enter completed shell', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/profile',
      authState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInIncomplete,
          userId: 'user-1',
        ),
      ),
    );
    expect(
      find.text('What should your nutrition plan support?'),
      findsOneWidget,
    );
  });

  testWidgets('completed legacy profile is gated before Today', (tester) async {
    await pumpRoute(
      tester,
      location: AppRoutes.todayPath,
      authState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInNeedsNickname,
          userId: 'legacy-user',
        ),
      ),
      nicknameDraft: '',
    );

    expect(find.text('What should we call you?'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-today-page')), findsNothing);
  });

  testWidgets('saved nickname bypasses both nickname routes', (tester) async {
    await pumpRoute(
      tester,
      location: AppRoutes.onboardingNicknamePath,
      authState: const AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'user-1',
          nickname: 'Alex',
        ),
      ),
      nicknameDraft: '',
    );

    expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
    expect(find.text('What should we call you?'), findsNothing);
  });

  testWidgets('OTP route without pending email resumes onboarding safely', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/auth/verify',
      authState: const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      ),
    );
    expect(find.text('Save your plan'), findsNothing);
    expect(
      find.text('What should your nutrition plan support?'),
      findsOneWidget,
    );
    expect(find.text('Check your email'), findsNothing);
  });
}
