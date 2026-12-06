import 'package:flutter/painting.dart';

abstract final class FixbackColors {
  // Brand
  static const Color primary = Color(0xFF2563EB);
  static const Color secondary = Color(0xFFDBEAFE);
  static const Color onPrimary = Color(0xFFFFFFFF);

  // Background and surfaces
  static const Color background = Color(0xFFF8F5EC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color neutralSurface = Color(0xFFF3F4F6);

  // Text
  static const Color textPrimary = Color(0xFF292720);
  static const Color textSecondary = Color(0xFF6B7280);
  static const Color disabled = Color(0xFF9CA3AF);
  static const Color onSurface = textPrimary;

  // Borders
  static const Color border = Color(0xFFD1D5DB);
  static const Color borderSubtle = Color(0xFFE5E7EB);

  // Semantic colors
  static const Color success = Color(0xFF15803D);
  static const Color warning = Color(0xFFB45309);
  static const Color error = Color(0xFFB91C1C);
  static const Color info = Color(0xFF2563EB);

  // Semantic surfaces
  static const Color successSurface = Color(0xFFDCFCE7);
  static const Color warningSurface = Color(0xFFFEF3C7);
  static const Color errorSurface = Color(0xFFFEE2E2);
  static const Color infoSurface = Color(0xFFEFF6FF);

  // Effects
  static const Color shadow = Color(0x14000000);
  static const Color shadowStrong = Color(0x24000000);
}
