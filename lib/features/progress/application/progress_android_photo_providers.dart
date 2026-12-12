import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../../auth/application/auth_controller.dart';
import '../data/progress_private_media_runtime.dart';
import '../data/progress_direct_photo_gateway.dart';
import '../data/supabase_direct_photo_io.dart';
import 'progress_controller.dart';
import 'progress_host_providers.dart';
import 'progress_media_providers.dart';
import 'progress_runtime_policy.dart';

/// Prepared Android SDK composition, installed only by an explicit host override.
/// Grant creation writes backend metadata, so read opt-in alone cannot enable it.
/// The existing upload/delete providers already enforce the same write gate.
final progressAndroidPrivateMediaRuntimeProvider =
    Provider.autoDispose<ProgressPrivateMediaRuntime?>((ref) {
      if (!progressWritesEnabled ||
          kIsWeb ||
          defaultTargetPlatform != TargetPlatform.android ||
          !ref.watch(progressReadEnabledProvider)) {
        return null;
      }
      final config = ref.watch(progressRuntimeConfigProvider);
      if (config == null) return null;
      final source = ref.watch(progressSdkSessionSourceProvider);
      if (source == null) return null;
      final runtime = ProgressPrivateMediaRuntime.fromSdk(
        config: config,
        client: ref.watch(supabaseClientProvider),
        source: source,
      );
      ref.onDispose(runtime.dispose);
      return runtime;
    });

/// Future reviewed Android host installs this override in its ProviderScope.
/// No automatic app mount, config, SDK initialization, Auth or gate opt-in.
/// Runtime ownership stays with the provider; the existing controller borrows it.
Override progressAndroidPrivateMediaOverride() =>
    progressPrivateMediaGatewayProvider.overrideWith((ref) {
      if (!ref.watch(progressRuntimePolicyProvider).writes ||
          kIsWeb ||
          defaultTargetPlatform != TargetPlatform.android ||
          !ref.watch(progressReadEnabledProvider)) {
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
      final gateway = ProgressDirectPhotoGateway(
        policy: ref.watch(progressRuntimePolicyProvider),
        backend: config.normalizedUrl,
        io: SupabaseDirectPhotoIo(
          policy: ref.watch(progressRuntimePolicyProvider),
          config: config,
          client: ref.watch(supabaseClientProvider),
          source: source,
        ),
        currentScope: () => source.scope,
      );
      ref.onDispose(gateway.dispose);
      return gateway;
    });

/// Prepared host bindings use ONE already-owned SDK for Auth/session and all
/// Progress ports. No initialization, login, journal access or gate opt-in.
/// Installing a launcher/live candidate needs its own reviewed scope.
List<Override> progressAndroidCandidateOverrides({
  required SupabaseConfig config,
  required SupabaseClient client,
  ProgressRuntimePolicy? policy,
}) {
  if (!kDebugMode ||
      kIsWeb ||
      defaultTargetPlatform != TargetPlatform.android ||
      !config.isValid ||
      config.normalizedUrl != progressMediaOrigin ||
      client.rest.url != '$progressMediaOrigin/rest/v1') {
    throw StateError('Progress Android candidate unavailable.');
  }
  final selected = policy ?? ProgressRuntimePolicy.forAndroidCandidate(config);
  if (selected.backend != progressMediaOrigin) {
    throw StateError('Candidate policy origin mismatch.');
  }
  return [
    progressRuntimePolicyProvider.overrideWith((ref) {
      if (!selected.actorBindingRequired) return selected;
      final owner = ref.watch(
        authControllerProvider.select(
          (state) =>
              state.session.onboardingComplete ? state.session.userId : null,
        ),
      );
      return selected.bindCandidateOwner(owner);
    }),
    supabaseClientProvider.overrideWithValue(client),
    progressRuntimeConfigProvider.overrideWithValue(config),
    progressReadEnabledProvider.overrideWithValue(selected.reads),
    progressAndroidPrivateMediaOverride(),
  ];
}
