import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/dev/workout_dev_activation.dart';
import 'package:noura/dev/workout_runtime_binding.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';

void main() {
  bool enabled({
    String url = WorkoutRuntimeBinding.projectUrl,
    String key = 'sb_publishable_synthetic',
    String? owner = '618d36e7-fbef-4ae2-91f4-48f05e3e9a1e',
    bool debug = true,
    bool web = false,
    TargetPlatform platform = TargetPlatform.android,
  }) => WorkoutDevActivation.allows(
    config: SupabaseConfig(url: url, publishableKey: key),
    owner: owner,
    debug: debug,
    web: web,
    platform: platform,
  );

  test('normal product composition keeps write gate closed', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(workoutWriteEnabledProvider), isFalse);
  });
  test('both approved owners can activate bounded Android debug host', () {
    for (final owner in WorkoutDevActivation.owners) {
      expect(enabled(owner: owner), isTrue);
    }
  });
  test('logout and unrelated users close the gate', () {
    expect(enabled(owner: null), isFalse);
    expect(enabled(owner: '8e0f03f1-eed0-4756-a13e-f658319dc9df'), isFalse);
  });
  test('release profile web and other native hosts cannot activate', () {
    expect(enabled(debug: false), isFalse);
    expect(enabled(web: true), isFalse);
    for (final platform in TargetPlatform.values) {
      if (platform != TargetPlatform.android) {
        expect(enabled(platform: platform), isFalse);
      }
    }
  });
  test('different project and unsafe key cannot activate', () {
    expect(enabled(url: 'https://other.supabase.co'), isFalse);
    expect(enabled(key: 'sb_secret_synthetic'), isFalse);
  });
}
