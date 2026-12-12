import 'package:flutter/material.dart';

import '../primitives/app_size_primitives.dart';

/// Button dimensions and semantic color resolvers.
abstract final class FixbackButtonTokens {
  // Dimensions.
  static const double minimumHeight = FixbackSizePrimitives.minimumTouchTarget;
  static const double horizontalPadding = FixbackSizePrimitives.space4;
  static const double verticalPadding = FixbackSizePrimitives.space3;
  static const double iconGap = FixbackSizePrimitives.space2;
  static const double radius = FixbackSizePrimitives.radiusMedium;
  static const double borderWidth = 1;

  // Resolve colors from the active ColorScheme instead of static colors.
  static Color primaryBackground(ColorScheme scheme) => scheme.primary;
  static Color primaryForeground(ColorScheme scheme) => scheme.onPrimary;
  static Color secondaryBackground(ColorScheme scheme) =>
      scheme.secondaryContainer;
  static Color secondaryForeground(ColorScheme scheme) =>
      scheme.onSecondaryContainer;
  static Color outlinedBackground(ColorScheme scheme) => scheme.surface;
  static Color outlinedForeground(ColorScheme scheme) => scheme.onSurface;
  static Color outlinedBorder(ColorScheme scheme) => scheme.outline;
  static Color disabledBackground(ColorScheme scheme) =>
      scheme.surfaceContainerHighest;
  static Color disabledForeground(ColorScheme scheme) =>
      scheme.onSurface.withValues(alpha: 0.38);
}
