import 'package:flutter/material.dart';

import '../primitives/app_color_primitives.dart';
import '../semantic/app_colors.dart';
import '../semantic/app_typography.dart';

/// Theme factories for the FIXBACK Minimalist Slate & Soft Lilac identity.
///
/// Set [light] and [dark] on MaterialApp. Let the app choose the active mode
/// through ThemeMode.system, ThemeMode.light, or ThemeMode.dark.
abstract final class FixbackTheme {
  static final ThemeData light = _buildLightTheme();
  static final ThemeData dark = _buildDarkTheme();

  static ThemeData _buildLightTheme() {
    const colors = FixbackColors(
      canvas: FixbackLightColorPrimitives.canvas,
      surfaceContainer: FixbackLightColorPrimitives.surfaceContainer,
      textSecondary: FixbackLightColorPrimitives.textSecondary,
      borderSubtle: FixbackLightColorPrimitives.borderSubtle,
      accentLilac: FixbackLightColorPrimitives.accentLilac,
      success: FixbackLightColorPrimitives.success,
      successContainer: FixbackLightColorPrimitives.successContainer,
      warning: FixbackLightColorPrimitives.warning,
      warningContainer: FixbackLightColorPrimitives.warningContainer,
      errorContainer: FixbackLightColorPrimitives.errorContainer,
      info: FixbackLightColorPrimitives.info,
      infoContainer: FixbackLightColorPrimitives.infoContainer,
      shadow: FixbackLightColorPrimitives.shadow,
      shadowStrong: FixbackLightColorPrimitives.shadowStrong,
    );

    final scheme = ColorScheme.fromSeed(
      seedColor: FixbackLightColorPrimitives.primary,
      brightness: Brightness.light,
      surface: FixbackLightColorPrimitives.surface,
    ).copyWith(
      primary: FixbackLightColorPrimitives.primary,
      onPrimary: FixbackLightColorPrimitives.onPrimary,
      primaryContainer: FixbackLightColorPrimitives.secondary,
      onPrimaryContainer: FixbackLightColorPrimitives.onSecondary,
      secondary: FixbackLightColorPrimitives.secondary,
      onSecondary: FixbackLightColorPrimitives.onSecondary,
      secondaryContainer: FixbackLightColorPrimitives.surfaceContainer,
      onSecondaryContainer: FixbackLightColorPrimitives.textPrimary,
      tertiary: FixbackLightColorPrimitives.accentLilac,
      onTertiary: FixbackLightColorPrimitives.onPrimary,
      tertiaryContainer: FixbackLightColorPrimitives.surfaceContainer,
      onTertiaryContainer: FixbackLightColorPrimitives.textPrimary,
      error: FixbackLightColorPrimitives.error,
      onError: FixbackLightColorPrimitives.onPrimary,
      errorContainer: FixbackLightColorPrimitives.errorContainer,
      onErrorContainer: FixbackLightColorPrimitives.error,
      surface: FixbackLightColorPrimitives.surface,
      onSurface: FixbackLightColorPrimitives.textPrimary,
      onSurfaceVariant: FixbackLightColorPrimitives.textSecondary,
      outline: FixbackLightColorPrimitives.border,
      outlineVariant: FixbackLightColorPrimitives.borderSubtle,
      shadow: FixbackLightColorPrimitives.shadow,
      surfaceTint: FixbackLightColorPrimitives.primary,
      surfaceContainerLowest: FixbackLightColorPrimitives.surface,
      surfaceContainerLow: FixbackLightColorPrimitives.surface,
      surfaceContainer: FixbackLightColorPrimitives.surfaceContainer,
      surfaceContainerHigh: FixbackLightColorPrimitives.border,
      surfaceContainerHighest: FixbackLightColorPrimitives.border,
    );

    return _buildTheme(scheme, colors);
  }

  static ThemeData _buildDarkTheme() {
    const colors = FixbackColors(
      canvas: FixbackDarkColorPrimitives.canvas,
      surfaceContainer: FixbackDarkColorPrimitives.surfaceContainer,
      textSecondary: FixbackDarkColorPrimitives.textSecondary,
      borderSubtle: FixbackDarkColorPrimitives.borderSubtle,
      accentLilac: FixbackDarkColorPrimitives.accentLilac,
      success: FixbackDarkColorPrimitives.success,
      successContainer: FixbackDarkColorPrimitives.successContainer,
      warning: FixbackDarkColorPrimitives.warning,
      warningContainer: FixbackDarkColorPrimitives.warningContainer,
      errorContainer: FixbackDarkColorPrimitives.errorContainer,
      info: FixbackDarkColorPrimitives.info,
      infoContainer: FixbackDarkColorPrimitives.infoContainer,
      shadow: FixbackDarkColorPrimitives.shadow,
      shadowStrong: FixbackDarkColorPrimitives.shadowStrong,
    );

    final scheme = ColorScheme.fromSeed(
      seedColor: FixbackDarkColorPrimitives.primary,
      brightness: Brightness.dark,
      surface: FixbackDarkColorPrimitives.surface,
    ).copyWith(
      primary: FixbackDarkColorPrimitives.primary,
      onPrimary: FixbackDarkColorPrimitives.onPrimary,
      primaryContainer: FixbackDarkColorPrimitives.secondary,
      onPrimaryContainer: FixbackDarkColorPrimitives.onSecondary,
      secondary: FixbackDarkColorPrimitives.secondary,
      onSecondary: FixbackDarkColorPrimitives.onSecondary,
      secondaryContainer: FixbackDarkColorPrimitives.surfaceContainer,
      onSecondaryContainer: FixbackDarkColorPrimitives.textPrimary,
      tertiary: FixbackDarkColorPrimitives.accentLilac,
      onTertiary: FixbackDarkColorPrimitives.canvas,
      tertiaryContainer: FixbackDarkColorPrimitives.surfaceContainer,
      onTertiaryContainer: FixbackDarkColorPrimitives.textPrimary,
      error: FixbackDarkColorPrimitives.error,
      onError: FixbackDarkColorPrimitives.canvas,
      errorContainer: FixbackDarkColorPrimitives.errorContainer,
      onErrorContainer: FixbackDarkColorPrimitives.error,
      surface: FixbackDarkColorPrimitives.surface,
      onSurface: FixbackDarkColorPrimitives.textPrimary,
      onSurfaceVariant: FixbackDarkColorPrimitives.textSecondary,
      outline: FixbackDarkColorPrimitives.border,
      outlineVariant: FixbackDarkColorPrimitives.borderSubtle,
      shadow: FixbackDarkColorPrimitives.shadow,
      surfaceTint: FixbackDarkColorPrimitives.primary,
      surfaceContainerLowest: FixbackDarkColorPrimitives.surface,
      surfaceContainerLow: FixbackDarkColorPrimitives.surface,
      surfaceContainer: FixbackDarkColorPrimitives.surfaceContainer,
      surfaceContainerHigh: FixbackDarkColorPrimitives.border,
      surfaceContainerHighest: FixbackDarkColorPrimitives.border,
    );

    return _buildTheme(scheme, colors);
  }

  static ThemeData _buildTheme(ColorScheme scheme, FixbackColors colors) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      cardColor: scheme.surface,
      disabledColor: scheme.onSurface.withValues(alpha: 0.38),
      dividerColor: colors.borderSubtle,
      shadowColor: colors.shadow,
      textTheme: FixbackTypography.materialTextTheme,
      extensions: <ThemeExtension<dynamic>>[colors],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.canvas,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surface,
      ),
      dividerTheme: DividerThemeData(
        color: colors.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      iconTheme: IconThemeData(color: scheme.onSurface),
    );
  }
}
