import 'package:flutter/foundation.dart';

import 'dev/workout_dev_activation.dart';
import 'main.dart' as product;

/// Build as Android debug only; Gradle isolates this app as .workoutdev.
/// Credentials are entered through the existing normal login UI.
Future<void> main() => product.startNouraApp(
  workoutWritePolicy: (config, owner) => WorkoutDevActivation.allows(
    config: config,
    owner: owner,
    debug: kDebugMode,
    web: kIsWeb,
    platform: defaultTargetPlatform,
  ),
);
