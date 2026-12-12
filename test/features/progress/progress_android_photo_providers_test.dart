import 'package:noura/features/progress/application/progress_runtime_policy.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/progress/application/progress_android_photo_providers.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_media_providers.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_providers.dart';
import 'package:noura/features/progress/application/progress_photo_entry_providers.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'origin-mismatched synthetic policy cannot create DEV runtime or touch SDK/source',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final container = ProviderContainer(
        overrides: [
          progressAndroidPrivateMediaOverride(),
          progressReadEnabledProvider.overrideWithValue(true),
          progressRuntimePolicyProvider.overrideWithValue(
            ProgressRuntimePolicy.forSyntheticTests('http://127.0.0.1:19999'),
          ),
          progressRuntimeConfigProvider.overrideWithValue(
            const SupabaseConfig(
              url: progressMediaOrigin,
              publishableKey: 'sb_publishable_SYNTHETIC',
            ),
          ),
          progressSdkSessionSourceProvider.overrideWith(
            (ref) => throw StateError('SOURCE_MUST_NOT_BE_READ'),
          ),
          supabaseClientProvider.overrideWith(
            (ref) => throw StateError('SDK_MUST_NOT_BE_READ'),
          ),
        ],
      );
      try {
        expect(container.read(progressMutationGatewayProvider), isNull);
        expect(container.read(progressPhotoUploadRuntimeProvider), isNull);
        expect(container.read(progressPhotoDeleteRuntimeProvider), isNull);
        expect(container.read(progressPrivateMediaGatewayProvider), isNull);
      } finally {
        container.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  for (final platform in TargetPlatform.values) {
    test('prepared host stays inert before SDK/config on $platform', () {
      debugDefaultTargetPlatformOverride = platform;
      final container = ProviderContainer(
        overrides: [
          progressAndroidPrivateMediaOverride(),
          progressReadEnabledProvider.overrideWithValue(true),
          progressRuntimeConfigProvider.overrideWith(
            (ref) => throw StateError('CONFIG_MUST_NOT_BE_READ'),
          ),
          progressSdkSessionSourceProvider.overrideWith(
            (ref) => throw StateError('SOURCE_MUST_NOT_BE_READ'),
          ),
          supabaseClientProvider.overrideWith(
            (ref) => throw StateError('SDK_MUST_NOT_BE_READ'),
          ),
        ],
      );
      try {
        expect(progressWritesEnabled, isFalse);
        expect(
          container.read(progressAndroidPrivateMediaRuntimeProvider),
          isNull,
        );
        expect(container.read(progressPrivateMediaGatewayProvider), isNull);
        expect(container.read(progressPhotoUploadRuntimeProvider), isNull);
        expect(container.read(progressPhotoDeleteRuntimeProvider), isNull);
        expect(container.read(progressMutationGatewayProvider), isNull);
      } finally {
        container.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  test(
    'ordinary app provider remains disconnected without explicit override',
    () {
      final container = ProviderContainer(
        overrides: [
          progressAndroidPrivateMediaRuntimeProvider.overrideWith(
            (ref) => throw StateError('PREPARED_HOST_NOT_INSTALLED'),
          ),
        ],
      );
      try {
        expect(container.read(progressPrivateMediaGatewayProvider), isNull);
      } finally {
        container.dispose();
      }
    },
  );
  test(
    'candidate uses one caller-owned SDK at fixed origin, all gates shut',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const config = SupabaseConfig(
        url: progressMediaOrigin,
        publishableKey: 'sb_publishable_SYNTHETIC',
      );
      final client = SupabaseClient(
        config.normalizedUrl,
        config.normalizedPublishableKey,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final container = ProviderContainer(
        overrides: progressAndroidCandidateOverrides(
          config: config,
          client: client,
        ),
      );
      try {
        expect(
          identical(container.read(supabaseClientProvider), client),
          isTrue,
        );
        expect(
          identical(container.read(progressRuntimeConfigProvider), config),
          isTrue,
        );
        expect(container.read(progressReadEnabledProvider), isFalse);
        expect(container.read(progressSdkSessionSourceProvider), isNull);
        expect(container.read(progressReadGatewayProvider), isNull);
        expect(container.read(progressPrivateMediaGatewayProvider), isNull);
        expect(container.read(progressMutationGatewayProvider), isNull);
        expect(container.read(progressPhotoUploadRuntimeProvider), isNull);
        expect(container.read(progressPhotoDeleteRuntimeProvider), isNull);
      } finally {
        container.dispose();
        await client.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  test(
    'candidate rejects mismatched SDK origin instead of borrowing session',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final client = SupabaseClient(
        'https://synthetic.invalid',
        'sb_publishable_SYNTHETIC',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      try {
        expect(
          () => progressAndroidCandidateOverrides(
            config: const SupabaseConfig(
              url: progressMediaOrigin,
              publishableKey: 'sb_publishable_SYNTHETIC',
            ),
            client: client,
          ),
          throwsStateError,
        );
      } finally {
        await client.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
