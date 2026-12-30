import 'package:flutter/foundation.dart';

/// This switch never opens the separate diagnostic or candidate launchers.
/// Callers still validate the DEV endpoint, Android host and current owner.
const m6DevBuild =
    kDebugMode ||
    (kProfileMode &&
        !kReleaseMode &&
        !kIsWeb &&
        bool.fromEnvironment('NOURA_M6_PROFILE_DEV') &&
        bool.fromEnvironment('NOURA_M5_RECORDS') &&
        bool.fromEnvironment('NOURA_M6_MANUAL_LOG') &&
        bool.fromEnvironment('NOURA_M6_PRIVATE_PHOTOS') &&
        bool.fromEnvironment('NOURA_REVIEW_FULL_READ_V1'));
