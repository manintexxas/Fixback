import '../app_colors.dart';
import '../app_sizes.dart';

abstract final class FixbackStatusBadgeTokens {
  // Dimensions
  static const double minimumHeight = 28;
  static const double horizontalPadding = FixbackSizes.space3;
  static const double verticalPadding = FixbackSizes.space2;
  static const double radius = FixbackSizes.radiusPill;

  // Icon
  static const double iconSize = 14;
  static const double iconGap = FixbackSizes.space2;

  // Processing
  static const processingForeground = FixbackColors.info;
  static const processingBackground = FixbackColors.infoSurface;

  // Under repair
  static const repairForeground = FixbackColors.warning;
  static const repairBackground = FixbackColors.warningSurface;

  // Resolved
  static const resolvedForeground = FixbackColors.success;
  static const resolvedBackground = FixbackColors.successSurface;
}
