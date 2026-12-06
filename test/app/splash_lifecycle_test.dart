import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/core/widgets/noura_mascot_stage.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';

import '../helpers/auth_fakes.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester,
    FakeAuthenticationGateway gateway,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(gateway.dispose);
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
  }

  testWidgets('splash appears immediately with the approved main mascot', (
    tester,
  ) async {
    final gateway = FakeAuthenticationGateway();
    await pumpApp(tester, gateway);

    expect(find.byKey(const Key('splash-brand')), findsOneWidget);
    expect(
      find.byKey(const ValueKey(NouraMascotAssets.mainHero)),
      findsOneWidget,
    );
    expect(find.text('Welcome to NOURA'), findsNothing);
  });

  testWidgets('early readiness cannot bypass the 800 ms minimum', (
    tester,
  ) async {
    final gateway = FakeAuthenticationGateway();
    await pumpApp(tester, gateway);

    await tester.pump(const Duration(milliseconds: 799));
    expect(find.byKey(const Key('splash-brand')), findsOneWidget);
    expect(find.text('Welcome to NOURA'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to NOURA'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Welcome to NOURA'), findsOneWidget);
  });

  testWidgets(
    'late readiness leaves splash immediately without another delay',
    (tester) async {
      final gateway = FakeAuthenticationGateway(
        session: const AuthUserSession(userId: 'complete-user'),
        onboardingComplete: true,
      );
      final lookup = gateway.delayNextOnboardingLookup();
      await pumpApp(tester, gateway);

      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.byKey(const Key('splash-brand')), findsOneWidget);
      expect(find.byKey(const Key('nutrition-today-page')), findsNothing);

      final readinessCompletedAt = tester.binding.clock.now();
      lookup.complete(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nutrition-today-page')), findsOneWidget);
      expect(find.byKey(const Key('splash-brand')), findsNothing);
      expect(
        tester.binding.clock.now().difference(readinessCompletedAt),
        lessThan(const Duration(milliseconds: 800)),
      );
    },
  );

  testWidgets('incomplete signed-in destination waits for the same gate', (
    tester,
  ) async {
    final gateway = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'incomplete-user'),
      onboardingComplete: false,
    );
    await pumpApp(tester, gateway);

    await tester.pump(const Duration(milliseconds: 799));
    expect(find.text('What should your nutrition plan support?'), findsNothing);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(
      find.text('What should your nutrition plan support?'),
      findsOneWidget,
    );
  });

  testWidgets('disposing before the minimum cancels the splash timer', (
    tester,
  ) async {
    final gateway = FakeAuthenticationGateway();
    await pumpApp(tester, gateway);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
