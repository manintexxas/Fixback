import '../app_sizes.dart';

abstract final class FixbackLocationSelectorTokens {
  // Sheet
  static const double sheetRadius = FixbackSizes.modalRadius;
  static const double sheetPadding = FixbackSizes.space4;

  // Location actions
  static const double actionTileMinimumHeight = 72;
  static const double actionTileRadius = FixbackSizes.radiusMedium;
  static const double actionTileGap = FixbackSizes.space3;

  // Recent locations
  static const double recentItemHeight = 56;
  static const double recentItemGap = FixbackSizes.space2;

  // Status filters
  static const int statusGridColumns = 2;
  static const double statusGridGap = FixbackSizes.space3;
  static const double optionMinimumHeight = 40;
  static const double optionHorizontalPadding = FixbackSizes.space3;

  // Sorting
  static const double sortOptionHeight = 40;
  static const double sortOptionGap = FixbackSizes.space2;

  // Sections
  static const double sectionGap = FixbackSizes.space5;
  static const double itemGap = FixbackSizes.space2;

  // Apply action
  static const double applyButtonHeight = FixbackSizes.minimumTouchTarget;
}
