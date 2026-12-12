import 'package:flutter/material.dart';

import '../primitives/app_typography_primitives.dart';

/// Semantic typography styles for FIXBACK applications.
///
/// Font family is intentionally inherited from the active platform theme.
abstract final class FixbackTypography {
  // Display and headings. Display currently aliases the existing large
  // heading scale; no new font-size value is introduced.
  static const TextStyle displayStyle = headingLargeStyle;

  static const TextStyle headingLargeStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeDisplay,
    fontWeight: FixbackTypographyPrimitives.weightBold,
    height: FixbackTypographyPrimitives.lineHeightCompact,
    letterSpacing: FixbackTypographyPrimitives.headingLargeLetterSpacing,
  );

  static const TextStyle headingMediumStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeHeadingMedium,
    fontWeight: FixbackTypographyPrimitives.weightBold,
    height: FixbackTypographyPrimitives.lineHeightTight,
  );

  static const TextStyle headingSmallStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeHeadingSmall,
    fontWeight: FixbackTypographyPrimitives.weightSemibold,
    height: 1.3,
  );

  // Titles.
  static const TextStyle titleLargeStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeTitleLarge,
    fontWeight: FixbackTypographyPrimitives.weightSemibold,
    height: FixbackTypographyPrimitives.lineHeightTitle,
  );

  static const TextStyle titleMediumStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeTitleMedium,
    fontWeight: FixbackTypographyPrimitives.weightSemibold,
    height: 1.4,
  );

  // Body.
  static const TextStyle bodyLargeStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeBodyLarge,
    fontWeight: FixbackTypographyPrimitives.weightRegular,
    height: FixbackTypographyPrimitives.lineHeightBody,
  );

  static const TextStyle bodyMediumStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeBodyMedium,
    fontWeight: FixbackTypographyPrimitives.weightRegular,
    height: FixbackTypographyPrimitives.lineHeightBody,
  );

  static const TextStyle bodySmallStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeBodySmall,
    fontWeight: FixbackTypographyPrimitives.weightRegular,
    height: 1.4,
  );

  // Labels, captions, metadata, and technical data.
  static const TextStyle labelLargeStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeLabelLarge,
    fontWeight: FixbackTypographyPrimitives.weightSemibold,
    height: FixbackTypographyPrimitives.lineHeightLabel,
  );

  static const TextStyle labelMediumStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeLabelMedium,
    fontWeight: FixbackTypographyPrimitives.weightMedium,
    height: FixbackTypographyPrimitives.lineHeightLabel,
  );

  static const TextStyle labelSmallStyle = TextStyle(
    fontSize: FixbackTypographyPrimitives.sizeLabelSmall,
    fontWeight: FixbackTypographyPrimitives.weightRegular,
    height: FixbackTypographyPrimitives.lineHeightLabel,
  );

  static const TextStyle captionStyle = bodySmallStyle;
  static const TextStyle metadataStyle = labelSmallStyle;

  static const TextStyle technicalDataStyle = TextStyle(
    fontFamily: 'monospace',
    fontSize: FixbackTypographyPrimitives.sizeBodySmall,
    fontWeight: FixbackTypographyPrimitives.weightRegular,
    height: FixbackTypographyPrimitives.lineHeightBody,
  );

  /// Maps FIXBACK typography into Flutter's Material [TextTheme].
  static const TextTheme materialTextTheme = TextTheme(
    displayLarge: displayStyle,
    displayMedium: headingLargeStyle,
    displaySmall: headingMediumStyle,
    headlineLarge: headingLargeStyle,
    headlineMedium: headingMediumStyle,
    headlineSmall: headingSmallStyle,
    titleLarge: titleLargeStyle,
    titleMedium: titleMediumStyle,
    titleSmall: labelLargeStyle,
    bodyLarge: bodyLargeStyle,
    bodyMedium: bodyMediumStyle,
    bodySmall: bodySmallStyle,
    labelLarge: labelLargeStyle,
    labelMedium: labelMediumStyle,
    labelSmall: labelSmallStyle,
  );
}
