import '../primitives/app_size_primitives.dart';

/// Layout tokens for location selection experiences.
abstract final class FixbackLocationSelectorTokens {
  // Sheet.
  static const double sheetRadius = FixbackSizePrimitives.radiusXLarge;
  static const double sheetPadding = FixbackSizePrimitives.space4;

  // Location actions.
  static const double actionTileMinimumHeight = 72;
  static const double actionTileRadius = FixbackSizePrimitives.radiusMedium;
  static const double actionTileGap = FixbackSizePrimitives.space3;

  // Recent locations.
  static const double recentItemHeight = 56;
  static const double recentItemGap = FixbackSizePrimitives.space2;

  // Status filters.
  static const int statusGridColumns = 2;
  static const double statusGridGap = FixbackSizePrimitives.space3;
  static const double optionMinimumHeight = 40;
  static const double optionHorizontalPadding = FixbackSizePrimitives.space3;

  // Sorting.
  static const double sortOptionHeight = 40;
  static const double sortOptionGap = FixbackSizePrimitives.space2;

  // Sections.
  static const double sectionGap = FixbackSizePrimitives.space5;
  static const double itemGap = FixbackSizePrimitives.space2;

  // Apply action.
  static const double applyButtonHeight =
      FixbackSizePrimitives.minimumTouchTarget;
}
