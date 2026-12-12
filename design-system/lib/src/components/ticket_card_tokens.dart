import '../primitives/app_size_primitives.dart';

/// Layout tokens for ticket cards.
abstract final class FixbackTicketCardTokens {
  // Card.
  static const double padding = FixbackSizePrimitives.space3;
  static const double radius = FixbackSizePrimitives.radiusLarge;
  static const double borderWidth = 1;

  // Media. Existing source says 4:3; the previous test expected 16:9.
  // This discrepancy is intentionally left unresolved pending product approval.
  static const double imageAspectRatio = 4 / 3;

  // Content.
  static const double sectionGap = FixbackSizePrimitives.space3;
  static const double contentGap = FixbackSizePrimitives.space2;
  static const int descriptionMaxLines = 2;
  static const double descriptionAccentWidth = 3;

  // Actions.
  static const double actionGap = FixbackSizePrimitives.space2;
  static const double actionIconSize = FixbackSizePrimitives.iconMedium;
  static const double actionMinimumHeight =
      FixbackSizePrimitives.minimumTouchTarget;
}
