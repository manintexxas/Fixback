
import '../app_sizes.dart';

abstract final class FixbackTicketCardTokens {
  // Card
  static const double padding = FixbackSizes.space3;
  static const double radius = FixbackSizes.radiusLarge;
  static const double borderWidth = 1;

  // Media
  static const double imageAspectRatio = 4 / 3;

  // Content
  static const double sectionGap = FixbackSizes.space3;
  static const double contentGap = FixbackSizes.space2;
  static const int descriptionMaxLines = 2;
  static const double descriptionAccentWidth = 3;

  // Actions
  static const double actionGap = FixbackSizes.space2;
  static const double actionIconSize = FixbackSizes.iconMedium;
  static const double actionMinimumHeight = FixbackSizes.minimumTouchTarget;
}
