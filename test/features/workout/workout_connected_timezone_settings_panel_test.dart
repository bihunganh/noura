import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/application/workout_timezone_settings_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/presentation/widgets/workout_connected_timezone_settings_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_timezone_settings_panel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;
import 'workout_workspace_controller_test.dart' as harness;

class _Auth extends AuthController {
  @override
  AuthViewState build() => AuthViewState(session: harness.auth('A'));
  void invalidate() {
    state = AuthViewState(
      session: harness.auth('A', status: AuthStatus.signedInIncomplete),
    );
  }
}

class _Gateway implements WorkoutTimezoneGateway {
  int reads = 0, writes = 0;
  @override
  Future<WorkoutTimezonePreference> read(WorkoutSessionLease lease) async {
    reads++;
    return WorkoutTimezonePreference(
      identity: lease.identity,
      timezoneIana: null,
      version: 0,
      updatedAt: null,
    );
  }

  @override
  Future<WorkoutTimezoneBinding> readBinding(WorkoutSessionLease lease) async =>
      throw StateError('Not used in settings');
  @override
  Future<WorkoutTimezonePreference> save(
    WorkoutSessionLease lease, {
    required WorkoutTimezonePreference previous,
    required String timezoneIana,
  }) async {
    writes++;
    return WorkoutTimezonePreference(
      identity: lease.identity,
      timezoneIana: timezoneIana,
      version: previous.version + 1,
      updatedAt: DateTime.utc(2026, 12, 4),
    );
  }
}

void main() {
  testWidgets(
    'unconfigured entry stays unavailable without initializing SDK/auth',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: WorkoutConnectedTimezoneSettingsPanel(timezoneOptions: {}),
            ),
          ),
        ),
      );
      expect(
        find.byKey(WorkoutConnectedTimezoneSettingsPanel.unavailableKey),
        findsOneWidget,
      );
      expect(find.byType(WorkoutTimezoneSettingsPanel), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'configured provider entry enables first choice before host readiness and preserves draft',
    (tester) async {
      late SupabaseClient client;
      late SupabaseWorkoutSessionSource source;
      late ProviderContainer container;
      late harness.Rig rig;
      final gateway = _Gateway();
      await tester.runAsync(() async {
        client = SupabaseClient(
          'http://127.0.0.1:9',
          'synthetic',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
        await client.auth.setInitialSession(
          jsonEncode({
            'access_token': sdk.jwt(
              'A',
              sdk.sidA,
              DateTime.now().toUtc().add(const Duration(hours: 1)),
            ),
            'token_type': 'bearer',
            'refresh_token': 'synthetic',
            'user': {'id': 'A'},
          }),
        );
        source = SupabaseWorkoutSessionSource(client);
        await sdk.drain();
        rig = harness.Rig();
        await rig.workspace.bindAuth(harness.auth('A'), source.identity);
        await rig.workspace.begin(harness.draft());
        container = ProviderContainer(
          overrides: [
            workoutTimezoneGatewayProvider.overrideWithValue(gateway),
            workoutSdkSessionSourceProvider.overrideWithValue(source),
            authControllerProvider.overrideWith(_Auth.new),
          ],
        );
      });
      late ProviderSubscription<WorkoutTimezoneSettingsController?> keep;
      await tester.runAsync(() async {
        keep = container.listen(
          workoutTimezoneSettingsControllerProvider,
          (_, _) {},
        );
        await sdk.drain();
      });
      final draft = rig.workspace.state.editor.draft;
      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: NouraTheme.light,
              home: const Scaffold(
                body: WorkoutConnectedTimezoneSettingsPanel(
                  timezoneOptions: {'Asia/Tokyo': 'Nhật Bản'},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(gateway.writes, 0);
        await tester.ensureVisible(
          find.byKey(WorkoutTimezoneSettingsPanel.optionKey('Asia/Tokyo')),
        );
        await tester.tap(
          find.byKey(WorkoutTimezoneSettingsPanel.optionKey('Asia/Tokyo')),
        );
        await tester.pumpAndSettle();
        final save = find.byKey(WorkoutTimezoneSettingsPanel.saveButtonKey);
        await tester.ensureVisible(save);
        await tester.runAsync(() async {
          await tester.tap(save);
          await sdk.drain();
        });
        await tester.pumpAndSettle();
        expect(gateway.writes, 1);
        expect(keep.read()!.state.preference!.timezoneIana, 'Asia/Tokyo');
        expect(identical(draft, rig.workspace.state.editor.draft), isTrue);
        (container.read(authControllerProvider.notifier) as _Auth).invalidate();
        await tester.pumpAndSettle();
        expect(
          find.byKey(WorkoutTimezoneSettingsPanel.lockedKey),
          findsOneWidget,
        );
        expect(find.textContaining('Asia/Tokyo'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        expect(source.identity, isNotNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        keep.close();
        container.dispose();
        expect(source.identity, isNotNull);
        rig.workspace.dispose();
        await tester.runAsync(() async {
          source.dispose();
          await client.dispose();
        });
      }
    },
  );
}
