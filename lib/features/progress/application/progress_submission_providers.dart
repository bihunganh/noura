import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/sqlite_progress_pending_store.dart';
import '../data/supabase_progress_gateway.dart';
import 'progress_draft_submission.dart';
import 'progress_host_providers.dart';
import 'progress_pending.dart';
import 'progress_runtime_policy.dart';

/// No SDK, context or SQLite initialization while the production gate is closed.
final progressMutationGatewayProvider =
    Provider.autoDispose<SupabaseProgressGateway?>((ref) {
      if (!ref.watch(progressRuntimePolicyProvider).writes ||
          kIsWeb ||
          defaultTargetPlatform != TargetPlatform.android) {
        return null;
      }
      final config = ref.watch(progressRuntimeConfigProvider);
      if (config == null ||
          !ref
              .watch(progressRuntimePolicyProvider)
              .allowsWritesTo(config.normalizedUrl)) {
        return null;
      }
      final source = ref.watch(progressSdkSessionSourceProvider);
      if (source == null) return null;
      final gateway = SupabaseProgressGateway(
        config: config,
        source: source,
        policy: ref.watch(progressRuntimePolicyProvider),
      );
      ref.onDispose(gateway.dispose);
      return gateway;
    });

/// Lazy app-container lifetime; opening a route or signing out never deletes
/// pending. The host may close this store only when outstanding work is idle.
final progressDurablePendingStoreProvider =
    Provider<SqliteProgressPendingStore>((ref) => SqliteProgressPendingStore());

final progressPendingCoordinatorProvider =
    Provider.autoDispose<ProgressPendingCoordinator?>((ref) {
      final gateway = ref.watch(progressMutationGatewayProvider);
      if (gateway == null) return null;
      return ProgressPendingCoordinator(
        gateway: gateway,
        store: ref.watch(progressDurablePendingStoreProvider),
      );
    });

/// Additive app service; widgets must obtain a fresh server preview and explicit
/// confirmation. Providing this service does not enable writes or mount UI.
final progressDraftSubmissionProvider =
    Provider.autoDispose<ProgressDraftSubmission>((ref) {
      final gateway = ref.watch(progressMutationGatewayProvider);
      final flow = ProgressDraftSubmission(
        policy: ref.watch(progressRuntimePolicyProvider),
        controller: ref.watch(progressControllerProvider),
        gateway: gateway,
        pending: ref.watch(progressPendingCoordinatorProvider),
        currentScope: () => ref.read(progressSdkSessionSourceProvider)?.scope,
        calendarFor: (scope) async => gateway?.context(scope),
        commandKey: newProgressUuid,
      );
      ref.onDispose(flow.dispose);
      return flow;
    });
