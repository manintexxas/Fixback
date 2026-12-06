import '../app_colors.dart';
import '../app_sizes.dart';

abstract final class FixbackBottomNavigationTokens {
  // Dock
  static const double dockHeight = 68;
  static const double dockMargin = FixbackSizes.space4;
  static const double dockRadius = FixbackSizes.radiusPill;
  static const double dockPadding = FixbackSizes.space2;

  // Navigation items
  static const double iconSize = FixbackSizes.iconMedium;
  static const double itemGap = FixbackSizes.space1;
  static const double itemMinimumHeight = FixbackSizes.minimumTouchTarget;

  // Active and inactive states
  static const activeColor = FixbackColors.primary;
  static const inactiveColor = FixbackColors.textSecondary;

  // Report action
  static const double reportButtonSize = 56;
  static const double reportButtonGap = FixbackSizes.space2;
  static const reportButtonColor = FixbackColors.primary;
  static const reportButtonForeground = FixbackColors.onPrimary;

  // Effects
  static const shadowColor = FixbackColors.shadow;
}
