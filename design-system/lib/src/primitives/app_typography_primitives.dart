import 'package:flutter/painting.dart';

/// Raw typography values shared by semantic text styles.
///
/// The package does not force a custom font family. Flutter's platform theme
/// supplies the system sans-serif baseline unless a project deliberately
/// configures another family.
abstract final class FixbackTypographyPrimitives {
  static const double sizeDisplay = 28;
  static const double sizeHeadingMedium = 24;
  static const double sizeHeadingSmall = 20;
  static const double sizeTitleLarge = 18;
  static const double sizeTitleMedium = 16;
  static const double sizeBodyLarge = 16;
  static const double sizeBodyMedium = 14;
  static const double sizeBodySmall = 12;
  static const double sizeLabelLarge = 14;
  static const double sizeLabelMedium = 12;
  static const double sizeLabelSmall = 12;

  static const FontWeight weightRegular = FontWeight.w400;
  static const FontWeight weightMedium = FontWeight.w500;
  static const FontWeight weightSemibold = FontWeight.w600;
  static const FontWeight weightBold = FontWeight.w700;

  static const double lineHeightCompact = 1.2;
  static const double lineHeightTight = 1.25;
  static const double lineHeightLabel = 1.3;
  static const double lineHeightTitle = 1.35;
  static const double lineHeightBody = 1.5;

  static const double headingLargeLetterSpacing = -0.4;
}
