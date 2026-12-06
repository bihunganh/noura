import '../core/config/supabase_config.dart';

/// Local test-run scope, never a substitute for server JWT/RLS authorization.
/// This file does not enable the product's Workout write provider.
final class WorkoutRuntimeBinding {
  WorkoutRuntimeBinding({
    required SupabaseConfig config,
    required this.runId,
    required this.ownerA,
    required this.ownerB,
    required this.timezoneIana,
    required bool testUseConfirmed,
  }) {
    if (!config.isValid ||
        config.normalizedUrl != projectUrl ||
        !_uuid.hasMatch(runId) ||
        !_uuid.hasMatch(ownerA) ||
        !_uuid.hasMatch(ownerB) ||
        ownerA == ownerB ||
        timezoneIana != 'Asia/Ho_Chi_Minh' ||
        !testUseConfirmed) {
      throw const FormatException('Unbound Workout runtime scope');
    }
  }

  static const projectId = 'wuhxwgbhioooibquvbrt';
  static const projectUrl = 'https://wuhxwgbhioooibquvbrt.supabase.co';
  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
  final String runId, ownerA, ownerB, timezoneIana;

  Map<String, Object> toJson() => {
    'binding_version': 2,
    'target_project': projectId,
    'run_id': runId,
    'purpose': 'm2-d2-d3-runtime',
    'owners': {'A': ownerA, 'B': ownerB},
    'timezone_iana': timezoneIana,
    'explicit_test_use_confirmed': true,
  };
}
