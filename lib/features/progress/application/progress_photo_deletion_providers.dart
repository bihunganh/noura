import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../data/progress_photo_delete_runtime.dart';
import 'progress_host_providers.dart';
import 'progress_media_providers.dart';
import 'progress_photo_deletion_controller.dart';
import 'progress_runtime_policy.dart';

/// Gate precedes config, SDK/source, journal and transport construction.
final progressPhotoDeleteRuntimeProvider =
    Provider.autoDispose<ProgressPhotoDeleteRuntime?>((ref) {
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
      final runtime = ProgressPhotoDeleteRuntime.fromDirectSdk(
        policy: ref.watch(progressRuntimePolicyProvider),
        config: config,
        client: ref.watch(supabaseClientProvider),
        source: source,
      );
      ref.onDispose(() => unawaited(runtime.close().catchError((_) {})));
      return runtime;
    });

/// The Page retains this binding whenever private media is mounted. Merely
/// creating/listening performs no journal, SDK/Auth, network or image read.
final progressPhotoDeletionControllerProvider =
    Provider.autoDispose<ProgressPhotoDeletionController>((ref) {
      ref.watch(progressMediaHostBindingProvider);
      final runtime = ref.watch(progressPhotoDeleteRuntimeProvider);
      final source = runtime == null
          ? null
          : ref.watch(progressSdkSessionSourceProvider);
      final controller = ProgressPhotoDeletionController(
        policy: ref.watch(progressRuntimePolicyProvider),
        progress: ref.watch(progressControllerProvider),
        media: ref.watch(progressPrivateMediaControllerProvider),
        bindings: ref.watch(progressMediaSnapshotBindingsProvider),
        port: runtime == null
            ? null
            : SdkProgressPhotoDeletionPort(
                runtime: runtime,
                backend: ref
                    .watch(progressRuntimeConfigProvider)!
                    .normalizedUrl,
              ),
        currentScope: () => source?.scope,
      );
      source?.addListener(controller.refreshBinding);
      ref.onDispose(() {
        source?.removeListener(controller.refreshBinding);
        controller.dispose();
      });
      return controller;
    });
