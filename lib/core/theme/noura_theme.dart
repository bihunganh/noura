import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_tokens.dart';

abstract final class NouraTheme {
  static final light = _build(NouraPalette.day);
  static final dark = _build(NouraPalette.night);
  static ThemeData _build(NouraPalette c) {
    final brightness = c.isDark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.surfaceSelected,
      onPrimaryContainer: c.textPrimary,
      secondary: c.secondary,
      onSecondary: c.onPrimary,
      secondaryContainer: c.secondaryContainer,
      onSecondaryContainer: c.textPrimary,
      tertiary: c.fitnessSuccess,
      onTertiary: c.onPrimary,
      tertiaryContainer: c.paleMint,
      onTertiaryContainer: c.textPrimary,
      error: c.error,
      onError: c.onPrimary,
      errorContainer: c.isDark
          ? const Color(0xFF5C1C30)
          : const Color(0xFFFCE8E6),
      onErrorContainer: c.isDark
          ? const Color(0xFFFFDCE4)
          : const Color(0xFF7A1912),
      surface: c.surfacePrimary,
      surfaceContainer: c.surfacePrimary,
      surfaceContainerLow: c.surfaceElevated,
      surfaceContainerHigh: c.surfaceInteractive,
      surfaceContainerLowest: c.background,
      surfaceTint: Colors.transparent,
      onSurface: c.textPrimary,
      surfaceContainerHighest: c.surfaceInteractive,
      onSurfaceVariant: c.textSecondary,
      outline: c.borderStrong,
      outlineVariant: c.divider,
      shadow: Color(0x1A102A43),
      scrim: Color(0x66102A43),
      inverseSurface: c.textPrimary,
      onInverseSurface: c.surfacePrimary,
      inversePrimary: Color(0xFF9EC3E1),
    );

    return ThemeData(
      extensions: [c],
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.canvas,
      focusColor: c.focus.withValues(alpha: 0.14),
      hoverColor: c.surfaceInteractive,
      splashColor: c.primary.withValues(alpha: 0.10),
      highlightColor: c.primary.withValues(alpha: 0.06),
      disabledColor: c.textDisabled,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      textTheme: TextTheme(
        displayLarge: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 44,
          height: 1.08,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.2,
        ),
        displaySmall: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 34,
          height: 1.15,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.7,
        ),
        headlineSmall: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 26,
          height: 1.22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.55,
        ),
        titleLarge: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 20,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 16,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 16,
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          fontFamily: 'Roboto',
          color: c.textSecondary,
          fontSize: 14,
          height: 1.5,
        ),
        bodySmall: TextStyle(
          fontFamily: 'Roboto',
          color: c.textSecondary,
          fontSize: 13,
          height: 1.45,
        ),
        labelLarge: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
        labelMedium: TextStyle(
          fontFamily: 'Roboto',
          color: c.textSecondary,
          fontSize: 13,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
        labelSmall: TextStyle(
          fontFamily: 'Roboto',
          color: c.textSecondary,
          fontSize: 12,
          height: 1.4,
          fontWeight: FontWeight.w500,
        ),
      ),
      iconTheme: IconThemeData(
        color: c.textSecondary,
        size: AppSizes.iconStandard,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: AppSpacing.md,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 23,
          height: 1.3,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.55,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.card)),
          side: BorderSide(color: c.divider, width: 0.7),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.divider, thickness: 1, space: 1),
      navigationBarTheme: NavigationBarThemeData(
        height: AppSizes.navigationHeight,
        backgroundColor: c.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: c.secondaryContainer,
        indicatorShape: StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? c.primary : c.textSecondary,
            size: AppSizes.iconStandard,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Roboto',
            color: selected ? c.primary : c.textSecondary,
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          );
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surfaceElevated,
        modalBackgroundColor: c.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surfacePrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.dialog)),
        ),
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 20,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: c.textSecondary,
          fontSize: 14,
          height: 1.5,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfacePrimary,
        constraints: BoxConstraints(minHeight: AppSizes.controlHeight),
        contentPadding: EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
          borderSide: BorderSide(color: c.borderStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
          borderSide: BorderSide(color: c.borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
          borderSide: BorderSide(color: c.focus, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
          borderSide: BorderSide(color: c.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
          borderSide: BorderSide(color: c.error, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
          borderSide: BorderSide(color: c.divider),
        ),
        labelStyle: TextStyle(fontFamily: 'Roboto', color: c.textSecondary),
        floatingLabelStyle: TextStyle(fontFamily: 'Roboto', color: c.primary),
        hintStyle: TextStyle(fontFamily: 'Roboto', color: c.textSecondary),
        errorStyle: TextStyle(
          fontFamily: 'Roboto',
          color: c.error,
          fontSize: 12,
          height: 1.35,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: _filledButtonStyle(c)),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: _filledButtonStyle(c),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _outlinedButtonStyle(c),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(0, AppSizes.touchTarget)),
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? c.textDisabled
                : c.primary,
          ),
          overlayColor: WidgetStatePropertyAll(
            c.primary.withValues(alpha: 0.08),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(AppRadii.small)),
            ),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(
            Size.square(AppSizes.touchTarget),
          ),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return c.textDisabled;
            }
            return states.contains(WidgetState.hovered)
                ? c.primary
                : c.textPrimary;
          }),
          overlayColor: WidgetStatePropertyAll(
            c.primary.withValues(alpha: 0.08),
          ),
          shape: WidgetStatePropertyAll(CircleBorder()),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceInteractive,
        selectedColor: c.surfaceSelected,
        disabledColor: c.background,
        side: BorderSide(color: c.divider),
        shape: StadiumBorder(),
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        labelStyle: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: 'Roboto',
          color: c.textPrimary,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.textPrimary,
        contentTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: c.surfacePrimary,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.primary,
        linearTrackColor: c.progressTrack,
        circularTrackColor: c.progressTrack,
        linearMinHeight: AppSpacing.xxs,
      ),
    );
  }

  static ButtonStyle _filledButtonStyle(NouraPalette c) => ButtonStyle(
    minimumSize: WidgetStatePropertyAll(
      Size.fromHeight(AppSizes.controlHeight),
    ),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppSpacing.md),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
      ),
    ),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return c.primaryDisabled;
      }
      if (states.contains(WidgetState.pressed)) {
        return c.primaryPressed;
      }
      return c.primary;
    }),
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: c.secondary, width: 2)
          : BorderSide.none,
    ),
    elevation: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.pressed) ? 0 : 1,
    ),
    shadowColor: WidgetStatePropertyAll(Color(0x33082B4C)),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.disabled) ? c.textDisabled : c.onPrimary,
    ),
    overlayColor: WidgetStatePropertyAll(c.onPrimary.withValues(alpha: 0.10)),
    textStyle: WidgetStatePropertyAll(
      TextStyle(
        fontFamily: 'Roboto',
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  static ButtonStyle _outlinedButtonStyle(NouraPalette c) => ButtonStyle(
    minimumSize: WidgetStatePropertyAll(
      Size.fromHeight(AppSizes.controlHeight),
    ),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppSpacing.md),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppRadii.control)),
      ),
    ),
    side: WidgetStateProperty.resolveWith(
      (states) => BorderSide(
        color: states.contains(WidgetState.disabled)
            ? c.divider
            : states.contains(WidgetState.focused)
            ? c.focus
            : c.borderStrong,
        width: states.contains(WidgetState.focused) ? 2 : 1,
      ),
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.disabled) ? c.textDisabled : c.primary,
    ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.pressed)
          ? c.surfaceSelected
          : c.surfacePrimary,
    ),
    overlayColor: WidgetStatePropertyAll(c.primary.withValues(alpha: 0.07)),
    textStyle: WidgetStatePropertyAll(
      TextStyle(
        fontFamily: 'Roboto',
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
