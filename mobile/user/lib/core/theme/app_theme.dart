import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:material_ui/material_ui.dart';

abstract final class AppTheme {
  static final _inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
    borderSide: const BorderSide(color: FixbackColors.border),
  );

  static final _focusedInputBorder = _inputBorder.copyWith(
    borderSide: const BorderSide(color: FixbackColors.primary, width: 1.5),
  );

  static final _errorInputBorder = _inputBorder.copyWith(
    borderSide: const BorderSide(color: FixbackColors.error),
  );

  static final _primaryButtonStyle = FilledButton.styleFrom(
    minimumSize: Size(0, FixbackButtonTokens.minimumHeight),
    padding: const EdgeInsets.symmetric(
      horizontal: FixbackButtonTokens.horizontalPadding,
      vertical: FixbackButtonTokens.verticalPadding,
    ),
    backgroundColor: FixbackButtonTokens.background,
    foregroundColor: FixbackButtonTokens.foreground,
    disabledBackgroundColor: FixbackButtonTokens.disabledBackground,
    disabledForegroundColor: FixbackButtonTokens.disabledForeground,
    textStyle: FixbackTypography.labelLargeStyle,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(FixbackButtonTokens.radius),
    ),
    elevation: 0,
    shadowColor: FixbackColors.shadow,
  );

  static final ThemeData light = ThemeData(
    useMaterial3: true,
    colorScheme: const ColorScheme.light(
      primary: FixbackColors.primary,
      onPrimary: FixbackColors.onPrimary,
      secondary: FixbackColors.secondary,
      onSecondary: FixbackColors.textPrimary,
      surface: FixbackColors.surface,
      onSurface: FixbackColors.textPrimary,
      error: FixbackColors.error,
      onError: FixbackColors.onPrimary,
      outline: FixbackColors.border,
      outlineVariant: FixbackColors.borderSubtle,
      surfaceTint: FixbackColors.primary,
    ),
    scaffoldBackgroundColor: FixbackColors.background,
    fontFamily: FixbackTypography.fontFamily,
    textTheme: const TextTheme(
      headlineLarge: FixbackTypography.headingLargeStyle,
      headlineMedium: FixbackTypography.headingMediumStyle,
      headlineSmall: FixbackTypography.headingSmallStyle,
      titleLarge: FixbackTypography.titleLargeStyle,
      titleMedium: FixbackTypography.titleMediumStyle,
      bodyLarge: FixbackTypography.bodyLargeStyle,
      bodyMedium: FixbackTypography.bodyMediumStyle,
      bodySmall: FixbackTypography.bodySmallStyle,
      labelLarge: FixbackTypography.labelLargeStyle,
      labelMedium: FixbackTypography.labelMediumStyle,
      labelSmall: FixbackTypography.labelSmallStyle,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: FixbackColors.background,
      foregroundColor: FixbackColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Color(0x00000000),
      centerTitle: false,
    ),
    iconTheme: const IconThemeData(
      color: FixbackColors.textPrimary,
      size: FixbackSizes.iconLarge,
    ),
    dividerTheme: const DividerThemeData(
      color: FixbackColors.borderSubtle,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: FixbackColors.surface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space4,
        vertical: FixbackSizes.space3,
      ),
      hintStyle: FixbackTypography.bodyMediumStyle.copyWith(
        color: FixbackColors.textSecondary,
      ),
      border: _inputBorder,
      enabledBorder: _inputBorder,
      focusedBorder: _focusedInputBorder,
      errorBorder: _errorInputBorder,
      focusedErrorBorder: _errorInputBorder.copyWith(
        borderSide: const BorderSide(color: FixbackColors.error, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: _primaryButtonStyle),
    elevatedButtonTheme: ElevatedButtonThemeData(style: _primaryButtonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, FixbackButtonTokens.minimumHeight),
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackButtonTokens.horizontalPadding,
          vertical: FixbackButtonTokens.verticalPadding,
        ),
        foregroundColor: FixbackButtonTokens.outlinedForeground,
        textStyle: FixbackTypography.labelLargeStyle,
        side: const BorderSide(
          color: FixbackButtonTokens.outlinedBorder,
          width: FixbackButtonTokens.borderWidth,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FixbackButtonTokens.radius),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: Size(0, FixbackButtonTokens.minimumHeight),
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackButtonTokens.horizontalPadding,
          vertical: FixbackButtonTokens.verticalPadding,
        ),
        foregroundColor: FixbackColors.primary,
        textStyle: FixbackTypography.labelLargeStyle,
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: FixbackBottomNavigationTokens.reportButtonColor,
      foregroundColor: FixbackBottomNavigationTokens.reportButtonForeground,
      elevation: 1,
      highlightElevation: 2,
      shape: CircleBorder(),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: FixbackColors.textPrimary,
      contentTextStyle: FixbackTypography.bodyMediumStyle.copyWith(
        color: FixbackColors.onPrimary,
      ),
    ),
  );
}
