import 'package:flutter/material.dart';

/// Semantic colors for the NOURA light visual foundation.
abstract final class AppColors {
  static const background = Color(0xFFF4F8FB);
  static const canvas = Color(0xFFE7EEF4);
  static const surfacePrimary = Color(0xFFFFFFFF);
  static const surfaceElevated = Color(0xFFFAFCFC);
  static const surfaceInteractive = Color(0xFFEAF2F7);
  static const surfaceSelected = Color(0xFFDFF2EE);

  /// Canonical NOURA action navy. Green is reserved for positive accents.
  static const primary = Color(0xFF082B4C);
  static const primaryPressed = Color(0xFF061F38);
  static const primaryDisabled = Color(0xFFBCC9D3);
  static const secondary = Color(0xFF2563A6);
  static const secondaryContainer = Color(0xFFDDEBFA);
  static const paleMint = Color(0xFFDDF3E8);
  static const energeticYellow = Color(0xFFF4C95D);
  static const energeticCoral = Color(0xFFE56B5D);

  static const fitnessSuccess = Color(0xFF167A55);
  static const restrainedLime = Color(0xFF78952D);
  static const warning = Color(0xFFA65305);
  static const error = Color(0xFFB42318);
  static const information = Color(0xFF2563A6);

  static const textPrimary = Color(0xFF102A43);
  static const textSecondary = Color(0xFF526574);
  static const textDisabled = Color(0xFF8796A1);
  static const onPrimary = Color(0xFFFFFFFF);
  static const divider = Color(0xFFD5E0E4);
  static const borderStrong = Color(0xFF9DB0B8);
  static const progressTrack = Color(0xFFE1E9EC);
  static const focus = Color(0xFF195F91);

  static const metricCalories = Color(0xFF16847B);
  static const metricProtein = Color(0xFF167A55);
  static const metricCarbohydrate = Color(0xFF2563A6);
  static const metricFat = Color(0xFFA65305);

  // Compatibility aliases for existing presentation code.
  static const destructive = error;
  static const secondaryCyan = secondary;
  static const accentCoral = error;
  static const accentOrange = metricFat;
  static const accentViolet = metricProtein;
}
