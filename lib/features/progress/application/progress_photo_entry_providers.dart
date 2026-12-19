import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../data/progress_native_photo_picker.dart';
import '../data/progress_normalized_photo_picker.dart';
import '../data/progress_photo_upload_runtime.dart';
import 'progress_host_providers.dart';
import 'progress_photo_entry_controller.dart';
import 'progress_photo_deletion_providers.dart';
import 'progress_submission_providers.dart';
import 'progress_runtime_policy.dart';

final progressPhotoUploadRuntimeProvider =
    Provider.autoDispose<ProgressPhotoUploadRuntime?>((ref) {
      if (!ref.watch(progressPhotoPolicyProvider).writes ||
          kIsWeb ||
          defaultTargetPlatform != TargetPlatform.android) {
        return null;
      }
      final config = ref.watch(progressRuntimeConfigProvider);
      if (config == null ||
          !ref
              .watch(progressPhotoPolicyProvider)
              .allowsWritesTo(config.normalizedUrl)) {
        return null;
      }
      final source = ref.watch(progressSdkSessionSourceProvider);
      if (source == null) return null;
      final deletion = ref.watch(progressPhotoPolicyProvider).privatePhotosOnly
          ? ref.watch(progressPhotoDeleteRuntimeProvider)
          : null;
      final runtime = ProgressPhotoUploadRuntime.fromDirectSdk(
        noPendingDelete: deletion == null
            ? null
            : (scope) async => await deletion.pendingIntent(scope) == null,
        policy: ref.watch(progressPhotoPolicyProvider),
        config: config,
        client: ref.watch(supabaseClientProvider),
        source: source,
      );
      ref.onDispose(() => unawaited(runtime.close().catchError((_) {})));
      return runtime;
    });

/// Additive service only; no Page/widget mount and no opt-in while gate is shut.
final progressPhotoEntryControllerProvider =
    Provider.autoDispose<ProgressPhotoEntryController>((ref) {
      final runtime = ref.watch(progressPhotoUploadRuntimeProvider);
      final normalizer = NativeProgressJpegNormalizer(
        policy: ref.watch(progressPhotoPolicyProvider),
      );
      final picker = NormalizedProgressPhotoPicker(
        source: NativeProgressPhotoPicker(
          policy: ref.watch(progressPhotoPolicyProvider),
        ),
        normalize: normalizer.normalize,
        cancelNormalize: normalizer.cancel,
        disposeNormalize: normalizer.dispose,
      );
      final source = runtime == null
          ? null
          : ref.watch(progressSdkSessionSourceProvider);
      final controller = ProgressPhotoEntryController(
        policy: ref.watch(progressPhotoPolicyProvider),
        progress: ref.watch(progressControllerProvider),
        picker: picker,
        upload: runtime == null
            ? null
            : SdkProgressPhotoEntryUpload(
                runtime: runtime,
                backend: ref
                    .watch(progressRuntimeConfigProvider)!
                    .normalizedUrl,
              ),
        currentScope: () => source?.scope,
        calendarFor: (scope) async =>
            ref.read(progressMutationGatewayProvider)?.context(scope),
      );
      source?.addListener(controller.refreshBinding);
      ref.onDispose(() {
        source?.removeListener(controller.refreshBinding);
        controller.dispose();
        picker.dispose();
      });
      return controller;
    });
