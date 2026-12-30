import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noura/core/config/configuration_required_page.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_android_photo_providers.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_photo_entry_providers.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/main_progress_candidate.dart';
import 'package:noura/main.dart' show nouraProgressBootstrapOverrides;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'candidate suppresses background refresh/deep-link exchange, retains existing session persistence',
    () {
      expect(progressCandidateAuthOptions.autoRefreshToken, isFalse);
      expect(progressCandidateAuthOptions.detectSessionInUri, isFalse);
      expect(progressCandidateAuthOptions.persistSession, isTrue);
      expect(progressCandidateAuthOptions.localStorage, isNull);
    },
  );
  testWidgets('valid Android closed candidate never initializes Auth SDK', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      expect(progressCandidateAccountStartupApproved, isFalse);
      await startProgressAndroidCandidate(
        config: const SupabaseConfig(
          url: progressMediaOrigin,
          publishableKey: 'sb_publishable_SYNTHETIC',
        ),
      );
      await tester.pump();
      expect(find.byType(ConfigurationRequiredPage), findsOneWidget);
      expect(() => Supabase.instance, throwsAssertionError);
      expect(progressWritesEnabled, isFalse);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });
  for (final candidate in [false, true]) {
    test(
      'actual app bootstrap uses one owned SDK, candidate=$candidate',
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
          overrides: nouraProgressBootstrapOverrides(
            config: config,
            client: client,
            bindings: candidate ? progressAndroidCandidateOverrides : null,
          ),
        );
        try {
          expect(
            identical(container.read(supabaseClientProvider), client),
            isTrue,
          );
          expect(container.read(progressReadEnabledProvider), isFalse);
          expect(container.read(progressReadGatewayProvider), isNull);
          expect(container.read(progressPhotoUploadRuntimeProvider), isNull);
          expect(progressWritesEnabled, isFalse);
        } finally {
          container.dispose();
          await client.dispose();
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }
  for (final config in [
    const SupabaseConfig(url: progressMediaOrigin, publishableKey: ''),
    const SupabaseConfig(
      url: 'https://unapproved.invalid',
      publishableKey: 'sb_publishable_SYNTHETIC',
    ),
    const SupabaseConfig(
      url: progressMediaOrigin,
      publishableKey: 'sb_secret_SYNTHETIC',
    ),
  ]) {
    testWidgets('candidate rejects unapproved config before SDK startup', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await startProgressAndroidCandidate(config: config);
        await tester.pump();
        expect(find.byType(ConfigurationRequiredPage), findsOneWidget);
        expect(progressWritesEnabled, isFalse);
        // SDK startup would assign the singleton; rejected config must not.
        expect(() => Supabase.instance, throwsAssertionError);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
  testWidgets('valid DEV config cannot start SDK on another platform', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await startProgressAndroidCandidate(
        config: const SupabaseConfig(
          url: progressMediaOrigin,
          publishableKey: 'sb_publishable_SYNTHETIC',
        ),
      );
      await tester.pump();
      expect(find.byType(ConfigurationRequiredPage), findsOneWidget);
      expect(() => Supabase.instance, throwsAssertionError);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
