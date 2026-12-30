import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/dev/workout_runtime_binding.dart';

void main() {
  const run = '11111111-1111-4111-8111-111111111111';
  const a = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const b = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

  WorkoutRuntimeBinding binding({
    String url = WorkoutRuntimeBinding.projectUrl,
    String key = 'sb_publishable_synthetic',
    String ownerA = a,
    String ownerB = b,
    String runId = run,
    String zone = 'Asia/Ho_Chi_Minh',
    bool confirmed = true,
  }) => WorkoutRuntimeBinding(
    config: SupabaseConfig(url: url, publishableKey: key),
    runId: runId,
    ownerA: ownerA,
    ownerB: ownerB,
    timezoneIana: zone,
    testUseConfirmed: confirmed,
  );

  test(
    'exports only noncredential scope for the explicitly bound test pair',
    () {
      expect(binding().toJson(), {
        'binding_version': 2,
        'target_project': WorkoutRuntimeBinding.projectId,
        'run_id': run,
        'purpose': 'm2-d2-d3-runtime',
        'owners': {'A': a, 'B': b},
        'timezone_iana': 'Asia/Ho_Chi_Minh',
        'explicit_test_use_confirmed': true,
      });
    },
  );

  for (final url in [
    'https://another-project.supabase.co',
    '${WorkoutRuntimeBinding.projectUrl}/',
    '${WorkoutRuntimeBinding.projectUrl}:443',
    '${WorkoutRuntimeBinding.projectUrl}?override=true',
    'http://wuhxwgbhioooibquvbrt.supabase.co',
  ]) {
    test('rejects a target outside the exact approved endpoint: $url', () {
      expect(() => binding(url: url), throwsFormatException);
    });
  }
  test('rejects a server secret key', () {
    expect(() => binding(key: 'sb_secret_bad'), throwsFormatException);
  });
  test('requires distinct, canonical UUID identities', () {
    expect(() => binding(ownerB: a), throwsFormatException);
    expect(() => binding(ownerA: 'A'), throwsFormatException);
    expect(() => binding(ownerB: b.toUpperCase()), throwsFormatException);
    expect(() => binding(runId: ''), throwsFormatException);
  });
  test(
    'requires explicit dedicated-account confirmation and chosen timezone',
    () {
      expect(() => binding(confirmed: false), throwsFormatException);
      expect(() => binding(zone: ''), throwsFormatException);
      expect(() => binding(zone: 'UTC'), throwsFormatException);
    },
  );
}
