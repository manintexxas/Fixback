import 'package:flutter/material.dart';

import '../primitives/app_size_primitives.dart';
import '../semantic/app_colors.dart';

/// Layout tokens and semantic color resolvers for status badges.
abstract final class FixbackStatusBadgeTokens {
  // Dimensions.
  static const double minimumHeight = 28;
  static const double horizontalPadding = FixbackSizePrimitives.space3;
  static const double verticalPadding = FixbackSizePrimitives.space2;
  static const double radius = FixbackSizePrimitives.radiusPill;

  // Icon.
  static const double iconSize = 14;
  static const double iconGap = FixbackSizePrimitives.space2;

  // Processing.
  static Color processingForeground(FixbackColors colors) => colors.info;
  static Color processingBackground(FixbackColors colors) =>
      colors.infoContainer;

  // Under repair.
  static Color repairForeground(FixbackColors colors) => colors.warning;
  static Color repairBackground(FixbackColors colors) =>
      colors.warningContainer;

  // Resolved.
  static Color resolvedForeground(FixbackColors colors) => colors.success;
  static Color resolvedBackground(FixbackColors colors) =>
      colors.successContainer;
}
