import 'package:flutter/material.dart';

/// Static day values remain available to renderers without a widget tree.
/// Inside widgets resolve semantic colors against the closest Material theme.
abstract final class AppColors {
  static NouraPalette of(BuildContext context) =>
      Theme.of(context).extension<NouraPalette>() ??
      (Theme.of(context).brightness == Brightness.dark
          ? NouraPalette.night
          : NouraPalette.day);

  static const background = Color(0xFFF3F6FC);
  static const canvas = Color(0xFFE4EAF4);
  static const surfacePrimary = Color(0xFFFFFFFF);
  static const surfaceElevated = Color(0xFFFFFFFF);
  static const surfaceInteractive = Color(0xFFEAF0FA);
  static const surfaceSelected = Color(0xFFE1ECFF);
  static const primary = Color(0xFF1648D8);
  static const primaryPressed = Color(0xFF103BAD);
  static const primaryDisabled = Color(0xFFE0E7F0);
  static const secondary = Color(0xFF006B59);
  static const secondaryContainer = Color(0xFFD9E7FF);
  static const paleMint = Color(0xFFDAF8ED);
  static const lime = Color(0xFFCEFA75);
  static const energeticYellow = Color(0xFFFFDF77);
  static const energeticCoral = Color(0xFFFFAD85);
  static const fitnessSuccess = Color(0xFF006349);
  static const restrainedLime = Color(0xFF486910);
  static const warning = Color(0xFF824100);
  static const error = Color(0xFFAC1738);
  static const information = Color(0xFF1648D8);
  static const textPrimary = Color(0xFF10243B);
  static const textSecondary = Color(0xFF485C73);
  static const textDisabled = Color(0xFF495C70);
  static const onPrimary = Color(0xFFFFFFFF);
  static const divider = Color(0xFFDAE3F0);
  static const borderStrong = Color(0xFF748599);
  static const progressTrack = Color(0xFFDFE8F6);
  static const focus = Color(0xFF1648D8);
  static const metricCalories = Color(0xFF1648D8);
  static const metricProtein = Color(0xFFCF394D);
  static const metricCarbohydrate = Color(0xFF008159);
  static const metricFat = Color(0xFFAE6900);
  static const destructive = Color(0xFFAC1738);
  static const secondaryCyan = Color(0xFF006883);
  static const accentCoral = Color(0xFFB32D48);
  static const accentOrange = Color(0xFFA54600);
  static const accentViolet = Color(0xFF6727A6);
  static const kg = Color(0xFF1648D8);
  static const reps = Color(0xFFC34A00);
  static const hero = Color(0xFF1648D8);
  static const onHero = Color(0xFFFFFFFF);
  static const onAccent = Color(0xFF102438);
  static const mint = Color(0xFFA2ECCC);
  static const peach = Color(0xFFFFAD85);
  static const lilac = Color(0xFFD7BEFF);
  static const yellow = Color(0xFFFFDF77);
}

/// Immutable semantic roles. Switch the complete palette at once so that
/// labels never interpolate through the same brightness as their surfaces.
@immutable
final class NouraPalette extends ThemeExtension<NouraPalette> {
  const NouraPalette._(this.isDark);
  final bool isDark;
  static const day = NouraPalette._(false);
  static const night = NouraPalette._(true);
  @override
  NouraPalette copyWith({bool? isDark}) =>
      (isDark ?? this.isDark) ? night : day;
  @override
  NouraPalette lerp(NouraPalette? other, double t) =>
      t < .5 ? this : other ?? this;
  Color get background =>
      isDark ? const Color(0xFF0C1422) : AppColors.background;
  Color get canvas => isDark ? const Color(0xFF080F19) : AppColors.canvas;
  Color get surfacePrimary =>
      isDark ? const Color(0xFF192639) : AppColors.surfacePrimary;
  Color get surfaceElevated =>
      isDark ? const Color(0xFF213047) : AppColors.surfaceElevated;
  Color get surfaceInteractive =>
      isDark ? const Color(0xFF22344C) : AppColors.surfaceInteractive;
  Color get surfaceSelected =>
      isDark ? const Color(0xFF233962) : AppColors.surfaceSelected;
  Color get primary => isDark ? const Color(0xFF91B8FF) : AppColors.primary;
  Color get primaryPressed =>
      isDark ? const Color(0xFF77A9F8) : AppColors.primaryPressed;
  Color get primaryDisabled =>
      isDark ? const Color(0xFF303D50) : AppColors.primaryDisabled;
  Color get secondary => isDark ? const Color(0xFF70E4C0) : AppColors.secondary;
  Color get secondaryContainer =>
      isDark ? const Color(0xFF254271) : AppColors.secondaryContainer;
  Color get paleMint => isDark ? const Color(0xFF14473F) : AppColors.paleMint;
  Color get lime => AppColors.lime;
  Color get energeticYellow => AppColors.energeticYellow;
  Color get energeticCoral => AppColors.energeticCoral;
  Color get fitnessSuccess =>
      isDark ? const Color(0xFF74EDBB) : AppColors.fitnessSuccess;
  Color get restrainedLime =>
      isDark ? const Color(0xFFBADA67) : AppColors.restrainedLime;
  Color get warning => isDark ? const Color(0xFFFFCB78) : AppColors.warning;
  Color get error => isDark ? const Color(0xFFFFA9AB) : AppColors.error;
  Color get information =>
      isDark ? const Color(0xFF91B8FF) : AppColors.information;
  Color get textPrimary =>
      isDark ? const Color(0xFFF3F7FF) : AppColors.textPrimary;
  Color get textSecondary =>
      isDark ? const Color(0xFFBFCBDD) : AppColors.textSecondary;
  Color get textDisabled =>
      isDark ? const Color(0xFFC3CBDA) : AppColors.textDisabled;
  Color get onPrimary => isDark ? const Color(0xFF081E3B) : AppColors.onPrimary;
  Color get divider => isDark ? const Color(0xFF394A62) : AppColors.divider;
  Color get borderStrong =>
      isDark ? const Color(0xFF8D9FB9) : AppColors.borderStrong;
  Color get progressTrack =>
      isDark ? const Color(0xFF344964) : AppColors.progressTrack;
  Color get focus => isDark ? const Color(0xFF91B8FF) : AppColors.focus;
  Color get metricCalories =>
      isDark ? const Color(0xFF91B8FF) : AppColors.metricCalories;
  Color get metricProtein =>
      isDark ? const Color(0xFFFF8492) : AppColors.metricProtein;
  Color get metricCarbohydrate =>
      isDark ? const Color(0xFF53E2AA) : AppColors.metricCarbohydrate;
  Color get metricFat => isDark ? const Color(0xFFFFC149) : AppColors.metricFat;
  Color get destructive =>
      isDark ? const Color(0xFFFFA9AB) : AppColors.destructive;
  Color get secondaryCyan =>
      isDark ? const Color(0xFF70DEF8) : AppColors.secondaryCyan;
  Color get accentCoral =>
      isDark ? const Color(0xFFFF93A3) : AppColors.accentCoral;
  Color get accentOrange =>
      isDark ? const Color(0xFFFFAD85) : AppColors.accentOrange;
  Color get accentViolet =>
      isDark ? const Color(0xFFD7BEFF) : AppColors.accentViolet;
  Color get kg => isDark ? const Color(0xFF91B8FF) : AppColors.kg;
  Color get reps => isDark ? const Color(0xFFFF9E60) : AppColors.reps;
  Color get hero => isDark ? const Color(0xFF1B3886) : AppColors.hero;
  Color get onHero => AppColors.onHero;
  Color get onAccent => AppColors.onAccent;
  Color get mint => AppColors.mint;
  Color get peach => AppColors.peach;
  Color get lilac => AppColors.lilac;
  Color get yellow => AppColors.yellow;
}
