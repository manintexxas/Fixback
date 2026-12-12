import '../primitives/app_size_primitives.dart';

/// Semantic dimensions used across FIXBACK interfaces.
abstract final class FixbackSizes {
  // Spacing aliases.
  static const double space1 = FixbackSizePrimitives.space1;
  static const double space2 = FixbackSizePrimitives.space2;
  static const double space3 = FixbackSizePrimitives.space3;
  static const double space4 = FixbackSizePrimitives.space4;
  static const double space5 = FixbackSizePrimitives.space5;
  static const double space6 = FixbackSizePrimitives.space6;
  static const double space7 = FixbackSizePrimitives.space7;
  static const double space8 = FixbackSizePrimitives.space8;

  // Radius aliases.
  static const double radiusSmall = FixbackSizePrimitives.radiusSmall;
  static const double radiusMedium = FixbackSizePrimitives.radiusMedium;
  static const double radiusLarge = FixbackSizePrimitives.radiusLarge;
  static const double radiusXLarge = FixbackSizePrimitives.radiusXLarge;
  static const double radiusPill = FixbackSizePrimitives.radiusPill;

  // Icon dimensions.
  static const double iconSmall = FixbackSizePrimitives.iconSmall;
  static const double iconMedium = FixbackSizePrimitives.iconMedium;
  static const double iconLarge = FixbackSizePrimitives.iconLarge;

  // Shared semantic dimensions.
  static const double minimumTouchTarget =
      FixbackSizePrimitives.minimumTouchTarget;
  static const double pagePadding = space4;
  static const double cardPadding = space4;
  static const double cardRadius = radiusLarge;
  static const double modalRadius = radiusXLarge;
  static const double contentMaxWidth = FixbackSizePrimitives.contentMaxWidth;
}
