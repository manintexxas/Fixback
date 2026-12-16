import 'package:flutter/material.dart';

/// FIXBACK semantic colors that extend Flutter's standard [ColorScheme].
///
/// Read the active values with [FixbackColors.of]. Standard roles such as
/// primary, surface, error, and outline remain in [ThemeData.colorScheme].
@immutable
class FixbackColors extends ThemeExtension<FixbackColors> {
  const FixbackColors({
    required this.canvas,
    required this.surfaceContainer,
    required this.textSecondary,
    required this.borderSubtle,
    required this.accentLilac,
    required this.success,
    required this.successContainer,
    required this.warning,
    required this.warningContainer,
    required this.errorContainer,
    required this.info,
    required this.infoContainer,
    required this.shadow,
    required this.shadowStrong,
  });

  final Color canvas;
  final Color surfaceContainer;
  final Color textSecondary;
  final Color borderSubtle;
  final Color accentLilac;

  final Color success;
  final Color successContainer;
  final Color warning;
  final Color warningContainer;
  final Color errorContainer;
  final Color info;
  final Color infoContainer;

  final Color shadow;
  final Color shadowStrong;

  /// Returns the semantic FIXBACK colors from the nearest active theme.
  static FixbackColors of(BuildContext context) {
    final colors = Theme.of(context).extension<FixbackColors>();
    assert(
      colors != null,
      'FixbackColors is missing. Add FixbackTheme.light or '
      'FixbackTheme.dark to MaterialApp.',
    );
    return colors!;
  }

  /// Uses the active primary color as the standard focus indicator color.
  static Color focusOf(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  /// Uses Flutter's active theme disabled color for disabled controls.
  static Color disabledOf(BuildContext context) =>
      Theme.of(context).disabledColor;

  @override
  FixbackColors copyWith({
    Color? canvas,
    Color? surfaceContainer,
    Color? textSecondary,
    Color? borderSubtle,
    Color? accentLilac,
    Color? success,
    Color? successContainer,
    Color? warning,
    Color? warningContainer,
    Color? errorContainer,
    Color? info,
    Color? infoContainer,
    Color? shadow,
    Color? shadowStrong,
  }) {
    return FixbackColors(
      canvas: canvas ?? this.canvas,
      surfaceContainer: surfaceContainer ?? this.surfaceContainer,
      textSecondary: textSecondary ?? this.textSecondary,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      accentLilac: accentLilac ?? this.accentLilac,
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      errorContainer: errorContainer ?? this.errorContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      shadow: shadow ?? this.shadow,
      shadowStrong: shadowStrong ?? this.shadowStrong,
    );
  }

  @override
  FixbackColors lerp(covariant ThemeExtension<FixbackColors>? other, double t) {
    if (other is! FixbackColors) return this;

    return FixbackColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surfaceContainer:
          Color.lerp(surfaceContainer, other.surfaceContainer, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      accentLilac: Color.lerp(accentLilac, other.accentLilac, t)!,
      success: Color.lerp(success, other.success, t)!,
      successContainer:
          Color.lerp(successContainer, other.successContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t)!,
      errorContainer: Color.lerp(errorContainer, other.errorContainer, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      shadowStrong: Color.lerp(shadowStrong, other.shadowStrong, t)!,
    );
  }
}

/// Semantic palette roles stored by preview and presentation data.
///
/// Resolve these only when building UI so data follows the active Light/Dark
/// theme instead of storing literal colors.
enum FixbackSemanticColorRole {
  primary,
  secondary,
  info,
  warning,
  success,
  error,
}

extension FixbackSemanticColorRoleResolver on FixbackSemanticColorRole {
  Color resolve(ColorScheme scheme, FixbackColors colors) {
    return switch (this) {
      FixbackSemanticColorRole.primary => scheme.primary,
      FixbackSemanticColorRole.secondary => scheme.secondary,
      FixbackSemanticColorRole.info => colors.info,
      FixbackSemanticColorRole.warning => colors.warning,
      FixbackSemanticColorRole.success => colors.success,
      FixbackSemanticColorRole.error => scheme.error,
    };
  }
}
