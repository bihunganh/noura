import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/sqlite_progress_pending_store.dart';
import '../data/supabase_progress_gateway.dart';
import 'progress_draft_submission.dart';
import 'progress_host_providers.dart';
import 'progress_pending.dart';
import 'progress_runtime_policy.dart';

/// Set only by a dedicated DEV host with a verified SDK session. Read-only
/// and candidate hosts retain their original submission behavior.
final assistantWeightOwnerProvider = Provider<String?>((ref) => null);

final assistantWeightSubmissionProvider =
    Provider.autoDispose<ProgressDraftSubmission>((ref) {
      final owner = ref.watch(assistantWeightOwnerProvider);
      if (owner == null) return ref.watch(progressDraftSubmissionProvider);
      final config = ref.watch(progressRuntimeConfigProvider);
      final source = ref.watch(progressSdkSessionSourceProvider);
      // The SDK source waits for its own matching auth event. It can be
      // unbound on the first frame even when the host already knows A.
      if (source != null) {
        void changed() => ref.invalidateSelf();
        source.addListener(changed);
        ref.onDispose(() => source.removeListener(changed));
      }
      if (config == null || source == null || source.scope?.ownerId != owner) {
        return ref.watch(progressDraftSubmissionProvider);
      }
      final policy = ProgressRuntimePolicy.forAssistantWeight(config, owner);
      final gateway = SupabaseProgressGateway(
        config: config,
        source: source,
        policy: policy,
      );
      ref.onDispose(gateway.dispose);
      final pending = ProgressPendingCoordinator(
        gateway: gateway,
        store: ref.watch(progressDurablePendingStoreProvider),
      );
      final service = ProgressDraftSubmission(
        policy: policy,
        controller: ref.watch(progressControllerProvider),
        gateway: gateway,
        pending: pending,
        currentScope: () => source.scope,
        calendarFor: gateway.context,
        commandKey: newProgressUuid,
      );
      ref.onDispose(service.dispose);
      return service;
    });

/// Separate from the media and assistant opt-ins.
final progressManualPolicyProvider = Provider<ProgressRuntimePolicy>(
  (ref) => ref.watch(progressRuntimePolicyProvider),
);

/// No SDK, context or SQLite initialization while the production gate is closed.
final progressMutationGatewayProvider =
    Provider.autoDispose<SupabaseProgressGateway?>((ref) {
      if (!ref.watch(progressManualPolicyProvider).writes ||
          kIsWeb ||
          defaultTargetPlatform != TargetPlatform.android) {
        return null;
      }
      final config = ref.watch(progressRuntimeConfigProvider);
      if (config == null ||
          !ref
              .watch(progressManualPolicyProvider)
              .allowsWritesTo(config.normalizedUrl)) {
        return null;
      }
      final source = ref.watch(progressSdkSessionSourceProvider);
      if (source == null) return null;
      final gateway = SupabaseProgressGateway(
        config: config,
        source: source,
        policy: ref.watch(progressManualPolicyProvider),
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
        policy: ref.watch(progressManualPolicyProvider),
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
