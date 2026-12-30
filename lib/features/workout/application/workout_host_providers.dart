import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/supabase_config.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/auth_models.dart';
import '../data/supabase_workout_host_controller.dart';
import '../data/supabase_workout_session_source.dart';
import '../data/supabase_workout_timezone_gateway.dart';
import '../data/workout_calendar_resolver.dart';
import '../data/supabase_workout_read_gateway.dart';
import '../data/supabase_workout_write_gateway.dart';
import '../data/supabase_workout_host_context_loader.dart';
import '../data/sqlite_workout_command_store.dart';
import 'workout_history_controller.dart';
import 'workout_session_controller.dart';
import 'workout_calendar.dart';
import '../domain/workout.dart';
import 'workout_workspace_controller.dart';
import 'workout_timezone_settings_controller.dart';

final workoutRuntimeConfigProvider = Provider<SupabaseConfig?>((ref) => null);

/// Remains false until independent review and separately approved deployment.
final workoutWriteEnabledProvider = Provider<bool>((ref) => false);
// M6 manual entry can use the existing authenticated RPC independently of ACT.
final workoutManualWriteEnabledProvider = Provider<bool>(
  (ref) => ref.watch(workoutWriteEnabledProvider),
);
final workoutWriteGatewayProvider =
    Provider.autoDispose<SupabaseWorkoutWriteGateway?>((ref) {
      final config = ref.watch(workoutRuntimeConfigProvider);
      final reader = ref.watch(workoutReadGatewayProvider);
      if (config == null || reader == null) return null;
      final gateway = SupabaseWorkoutWriteGateway(
        config: config,
        source: ref.watch(workoutSdkSessionSourceProvider),
        reader: reader,
      );
      ref.onDispose(gateway.dispose);
      return gateway;
    });
// Allow slow initial network handshakes on Android. Calendar sample validity,
// mutation deadlines and retry rules are independent of this read budget.
const _contextReadTimeout = Duration(seconds: 10);
final workoutTimezoneGatewayProvider = Provider<WorkoutTimezoneGateway?>((ref) {
  final config = ref.watch(workoutRuntimeConfigProvider);
  return config == null
      ? null
      : SupabaseWorkoutTimezoneGateway(
          config: config,
          readTimeout: _contextReadTimeout,
        );
});
final workoutReadGatewayProvider =
    Provider.autoDispose<SupabaseWorkoutReadGateway?>((ref) {
      final config = ref.watch(workoutRuntimeConfigProvider);
      if (config == null) return null;
      final gateway = SupabaseWorkoutReadGateway(
        config: config,
        source: ref.watch(workoutSdkSessionSourceProvider),
      );
      ref.onDispose(gateway.dispose);
      return gateway;
    });
// App-scope durable queue survives route/settings transitions. A route never
// closes a queue while an ambiguous confirmed write is still being recorded.
final workoutCommandStoreProvider = Provider<WorkoutCommandStore>((ref) {
  final store = SqliteWorkoutCommandStore();
  ref.onDispose(() {
    store.close();
  });
  return store;
});
final workoutTimezoneOptionsProvider =
    FutureProvider.autoDispose<Map<String, String>>((ref) async {
      final gateway = ref.watch(workoutReadGatewayProvider);
      if (gateway == null) return const {};
      final auth = ref.watch(authControllerProvider).session;
      if (auth.status != AuthStatus.signedInComplete) return const {};
      final source = ref.watch(workoutSdkSessionSourceProvider);
      void changed() => ref.invalidateSelf();
      source.addListener(changed);
      ref.onDispose(() => source.removeListener(changed));
      final identity = source.identity;
      if (identity == null) return const {};
      return gateway.timezoneOptions(identity);
    });

final workoutCalendarGatewayProvider = Provider<WorkoutCalendarGateway?>((ref) {
  final gateway = ref.watch(workoutTimezoneGatewayProvider);
  return gateway is WorkoutCalendarGateway
      ? gateway as WorkoutCalendarGateway
      : null;
});
final workoutCalendarResolverProvider =
    Provider.autoDispose<WorkoutCalendarResolver?>((ref) {
      final gateway = ref.watch(workoutCalendarGatewayProvider);
      if (gateway == null) return null;
      final resolver = WorkoutCalendarResolver(
        source: ref.watch(workoutSdkSessionSourceProvider),
        gateway: gateway,
      );
      ref.onDispose(resolver.dispose);
      return resolver;
    });

final workoutTimezoneSettingsControllerProvider =
    Provider.autoDispose<WorkoutTimezoneSettingsController?>((ref) {
      final gateway = ref.watch(workoutTimezoneGatewayProvider);
      if (gateway == null) return null;
      final source = ref.watch(workoutSdkSessionSourceProvider);
      final auth = ValueNotifier<AuthSessionState>(
        ref.read(authControllerProvider).session,
      );
      ref.listen(authControllerProvider, (_, next) {
        auth.value = next.session;
      });
      final controller = WorkoutTimezoneSettingsController(
        source: source,
        auth: auth,
        gateway: gateway,
      );
      ref.onDispose(() {
        controller.dispose();
        auth.dispose();
      });
      return controller;
    });

/// Production startup must supply a real gateway/store-backed workspace and a
/// protected context loader. No fixture or device-time fallback is installed.
/// Provider creator owns workspace/store disposal; host only manages its binding.
final workoutWorkspaceProvider =
    Provider.autoDispose<WorkoutWorkspaceController?>((ref) {
      final gateway = ref.watch(workoutReadGatewayProvider);
      final calendar = ref.watch(workoutCalendarResolverProvider);
      if (gateway == null || calendar == null) return null;
      final workspace = WorkoutWorkspaceController(
        recentOnly: ref.watch(workoutManualWriteEnabledProvider),
        editor: WorkoutSessionController(
          gateway: ref.watch(workoutManualWriteEnabledProvider)
              ? ref.watch(workoutWriteGatewayProvider)
              : gateway,
          store: ref.watch(workoutCommandStoreProvider),
          newId: newWorkoutUuid,
          todayForTimezone: calendar.todayForTimezone,
        ),
        history: WorkoutHistoryController(gateway: gateway),
        refreshCalendar: calendar.refreshForIdentity,
      );
      ref.onDispose(workspace.dispose);
      return workspace;
    });
final workoutHostContextLoaderProvider =
    Provider.autoDispose<WorkoutHostContextLoader?>((ref) {
      final config = ref.watch(workoutRuntimeConfigProvider),
          calendar = ref.watch(workoutCalendarResolverProvider);
      final preferences = ref.watch(workoutTimezoneGatewayProvider);
      if (config == null || calendar == null || preferences == null) {
        return null;
      }
      return SupabaseWorkoutHostContextLoader(
        config: config,
        readTimeout: _contextReadTimeout,
        timezoneForLease: (lease) =>
            calendar.initialBinding(lease, preferences),
        todayForTimezone: calendar.todayForTimezone,
      );
    });
final workoutTodayResolverProvider =
    Provider.autoDispose<WorkoutDate Function(String)?>(
      (ref) => ref.watch(workoutCalendarResolverProvider)?.todayForTimezone,
    );

final workoutSdkSessionSourceProvider =
    Provider.autoDispose<SupabaseWorkoutSessionSource>((ref) {
      final source = SupabaseWorkoutSessionSource(
        ref.watch(supabaseClientProvider),
      );
      ref.onDispose(source.dispose);
      return source;
    });

/// Bridges the app's actual profile/auth notifier and installed SDK lifecycle.
/// Host is disposed before its watched SDK-source dependency. Do not replace
/// workspace/loader/resolver providers while editing without an explicit host
/// lifecycle reset; changes invalidate the binding and clear its visible buffer.
final workoutHostControllerProvider =
    Provider.autoDispose<SupabaseWorkoutHostController?>((ref) {
      final workspace = ref.watch(workoutWorkspaceProvider);
      if (workspace == null) return null;
      final source = ref.watch(workoutSdkSessionSourceProvider);
      final loader = ref.watch(workoutHostContextLoaderProvider);
      final today = ref.watch(workoutTodayResolverProvider);
      final auth = ValueNotifier<AuthSessionState>(
        ref.read(authControllerProvider).session,
      );
      ref.listen(authControllerProvider, (_, next) {
        auth.value = next.session;
      });
      final host = SupabaseWorkoutHostController(
        workspace: workspace,
        contextTimeout: const Duration(seconds: 25),
        restoreTimeout: const Duration(seconds: 20),
        source: source,
        auth: auth,
        loader: loader,
        todayForTimezone:
            today ??
            (_) => throw StateError('Workout date resolver unavailable.'),
      );
      ref.onDispose(() {
        host.dispose();
        auth.dispose();
      });
      return host;
    });
