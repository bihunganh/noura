import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';

import '../../helpers/auth_fakes.dart';

void main() {
  Future<void> pumpRoute(
    WidgetTester tester, {
    required String location,
    required AuthViewState authState,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final gateway = FakeAuthenticationGateway();
    addTearDown(gateway.dispose);
    final router = createAppRouter(
      initialLocation: location,
      readAuth: () => authState,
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

  testWidgets('bootstrap shows loading without flashing Welcome', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/welcome',
      authState: const AuthViewState(),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Fuel your progress.'), findsNothing);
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
    expect(find.text('Today foundation ready'), findsOneWidget);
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

  testWidgets('OTP route without pending email redirects to Sign Up', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/auth/verify',
      authState: const AuthViewState(
        session: AuthSessionState(status: AuthStatus.signedOut),
      ),
    );
    expect(find.text('Save your plan'), findsOneWidget);
    expect(find.text('Check your email'), findsNothing);
  });
}
