import '../app_colors.dart';
import '../app_sizes.dart';

abstract final class FixbackButtonTokens {
  // Dimensions
  static const double minimumHeight = FixbackSizes.minimumTouchTarget;
  static const double horizontalPadding = FixbackSizes.space4;
  static const double verticalPadding = FixbackSizes.space3;
  static const double iconGap = FixbackSizes.space2;
  static const double radius = FixbackSizes.radiusMedium;
  static const double borderWidth = 1;

  // Primary
  static const background = FixbackColors.primary;
  static const foreground = FixbackColors.onPrimary;

  // Secondary
  static const secondaryBackground = FixbackColors.secondary;
  static const secondaryForeground = FixbackColors.primary;

  // Outlined
  static const outlinedBackground = FixbackColors.surface;
  static const outlinedForeground = FixbackColors.textPrimary;
  static const outlinedBorder = FixbackColors.border;

  // Disabled
  static const disabledBackground = FixbackColors.neutralSurface;
  static const disabledForeground = FixbackColors.disabled;
}
