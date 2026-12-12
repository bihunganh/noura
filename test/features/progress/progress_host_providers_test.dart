import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';

class AppAuth extends AuthController {
  @override
  AuthViewState build() => const AuthViewState(
    session: AuthSessionState(status: AuthStatus.signedInComplete, userId: 'A'),
  );
  void session(AuthSessionState value) => state = AuthViewState(session: value);
}

void main() {
  testWidgets(
    'route works without SDK, defaults read/write closed, follows profile lifecycle',
    (tester) async {
      final auth = AppAuth();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(() => auth),
          supabaseClientProvider.overrideWith(
            (ref) => throw StateError('SDK must stay unused'),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ProgressPage()),
        ),
      );
      expect(container.read(progressReadEnabledProvider), isFalse);
      expect(container.read(progressSdkSessionSourceProvider), isNull);
      expect(container.read(progressReadGatewayProvider), isNull);
      expect(progressWritesEnabled, isFalse);
      expect(find.byKey(ProgressLocalPanel.unavailableKey), findsOneWidget);
      expect(find.byKey(ProgressLocalPanel.writeGateKey), findsOneWidget);
      final controller = container.read(progressControllerProvider);
      expect(controller.state.canCommit, isFalse);
      auth.session(const AuthSessionState(status: AuthStatus.signedOut));
      // Binding invalidates visible state before the next UI frame.
      expect(controller.state.phase, ProgressViewPhase.locked);
      await tester.pump();
      expect(find.byKey(ProgressLocalPanel.lockedKey), findsOneWidget);
      auth.session(
        const AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'B',
        ),
      );
      expect(
        identical(controller, container.read(progressControllerProvider)),
        isTrue,
      );
      await tester.pump();
      expect(find.byKey(ProgressLocalPanel.unavailableKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'read opt-in without config still cannot initialize SDK or transport',
    () {
      final container = ProviderContainer(
        overrides: [
          progressReadEnabledProvider.overrideWithValue(true),
          supabaseClientProvider.overrideWith(
            (ref) => throw StateError('SDK must stay unused'),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(progressSdkSessionSourceProvider), isNull);
      expect(container.read(progressReadGatewayProvider), isNull);
    },
  );
}
