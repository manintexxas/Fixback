import 'package:flutter/material.dart';

import '../primitives/app_size_primitives.dart';
import '../semantic/app_colors.dart';

/// Layout tokens and theme-aware colors for bottom navigation.
abstract final class FixbackBottomNavigationTokens {
  // Dock.
  static const double dockHeight = 68;
  static const double dockMargin = FixbackSizePrimitives.space4;
  static const double dockRadius = FixbackSizePrimitives.radiusPill;
  static const double dockPadding = FixbackSizePrimitives.space2;

  // Navigation items.
  static const double iconSize = FixbackSizePrimitives.iconMedium;
  static const double itemGap = FixbackSizePrimitives.space1;
  static const double itemMinimumHeight =
      FixbackSizePrimitives.minimumTouchTarget;

  // Report action.
  static const double reportButtonSize = 56;
  static const double reportButtonGap = FixbackSizePrimitives.space2;

  // Resolve colors from the active theme.
  static Color activeColor(ColorScheme scheme) => scheme.primary;
  static Color inactiveColor(ColorScheme scheme) => scheme.onSurfaceVariant;
  static Color reportButtonColor(ColorScheme scheme) => scheme.primary;
  static Color reportButtonForeground(ColorScheme scheme) => scheme.onPrimary;
  static Color shadowColor(FixbackColors colors) => colors.shadow;
}
