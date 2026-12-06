import 'package:flutter/foundation.dart';

import '../core/config/supabase_config.dart';
import 'workout_runtime_binding.dart';

/// Bounded D3 UI activation, not a replacement for server authorization.
/// Only the separate Android debug entry point installs this policy.
abstract final class WorkoutDevActivation {
  static const d2RunId = 'c71a180a-2b23-41bb-8bd4-47150e11f4fc';
  static const owners = {
    '618d36e7-fbef-4ae2-91f4-48f05e3e9a1e',
    '5effae06-c2c7-4d3a-b9fe-bec8f25ee050',
  };

  static bool allows({
    required SupabaseConfig config,
    required String? owner,
    required bool debug,
    required bool web,
    required TargetPlatform platform,
  }) =>
      debug &&
      !web &&
      platform == TargetPlatform.android &&
      config.isValid &&
      config.normalizedUrl == WorkoutRuntimeBinding.projectUrl &&
      owners.contains(owner);
}
