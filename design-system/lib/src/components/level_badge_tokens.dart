import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Level badge palette. Each ten-level tier has its own approved color family.
/// The light palette is kept exactly as approved; dark fills are derived from
/// those same colors to preserve tier identity without compromising contrast.
abstract final class FixbackLevelBadgeTokens {
  static const int minimumLevel = 1;
  static const int maximumLevel = 100;

  static const Color _lightForeground = Color(0xFF29313F);
  static const Color _darkForeground = Color(0xFFF1F3F8);
  static const Color _darkBase = Color(0xFF20232A);
  static const double _darkBlend = 0.64;

  static const List<Color> _lightBackgrounds = [
    // Tier I: Slate Blue, Levels 1-10.
    Color(0xFFE9EFF6), Color(0xFFE6ECF5), Color(0xFFE2EAF4),
    Color(0xFFDFE7F3), Color(0xFFDBE5F2), Color(0xFFD7E2F1),
    Color(0xFFD4E0F1), Color(0xFFD0DDF0), Color(0xFFCCDBEF),
    Color(0xFFC8D8EF),

    // Tier II: Ice Blue, Levels 11-20.
    Color(0xFFE9F1F6), Color(0xFFE6EFF5), Color(0xFFE2EDF4),
    Color(0xFFDFEBF3), Color(0xFFDBE9F2), Color(0xFFD7E7F1),
    Color(0xFFD4E5F1), Color(0xFFD0E2F0), Color(0xFFCCE1EF),
    Color(0xFFC8DFEF),

    // Tier III: Cyan, Levels 21-30.
    Color(0xFFE9F4F6), Color(0xFFE6F3F5), Color(0xFFE2F1F4),
    Color(0xFFDFF0F3), Color(0xFFDBEEF2), Color(0xFFD7EDF1),
    Color(0xFFD4ECF1), Color(0xFFD0EAF0), Color(0xFFCCE9EF),
    Color(0xFFC8E8EF),

    // Tier IV: Teal, Levels 31-40.
    Color(0xFFE9F6F5), Color(0xFFE6F5F4), Color(0xFFE2F4F3),
    Color(0xFFDFF3F1), Color(0xFFDBF2F0), Color(0xFFD7F1EF),
    Color(0xFFD4F1EE), Color(0xFFD0F0ED), Color(0xFFCCEFEC),
    Color(0xFFC8EFEB),

    // Tier V: Jade, Levels 41-50.
    Color(0xFFE9F6F0), Color(0xFFE6F5ED), Color(0xFFE2F4EB),
    Color(0xFFDFF3E9), Color(0xFFDBF2E7), Color(0xFFD7F1E4),
    Color(0xFFD4F1E2), Color(0xFFD0F0E0), Color(0xFFCCEFDE),
    Color(0xFFC8EFDB),

    // Tier VI: Leaf Green, Levels 51-60.
    Color(0xFFECF6E9), Color(0xFFEAF5E6), Color(0xFFE7F4E2),
    Color(0xFFE4F3DF), Color(0xFFE1F2DB), Color(0xFFDEF1D7),
    Color(0xFFDBF1D4), Color(0xFFD8F0D0), Color(0xFFD5EFCC),
    Color(0xFFD2EFC8),

    // Tier VII: Soft Olive, Levels 61-70.
    Color(0xFFF5F6E9), Color(0xFFF4F5E6), Color(0xFFF3F4E2),
    Color(0xFFF1F3DF), Color(0xFFF0F2DB), Color(0xFFEFF1D7),
    Color(0xFFEEF1D4), Color(0xFFEDF0D0), Color(0xFFECEFCC),
    Color(0xFFEBEFC8),

    // Tier VIII: Warm Coral, Levels 71-80.
    Color(0xFFF6EFE9), Color(0xFFF5ECE6), Color(0xFFF4EAE2),
    Color(0xFFF3E7DF), Color(0xFFF2E5DB), Color(0xFFF1E2D7),
    Color(0xFFF1E0D4), Color(0xFFF0DDD0), Color(0xFFEFDBCC),
    Color(0xFFEFD8C8),

    // Tier IX: Rose, Levels 81-90.
    Color(0xFFF6E9EC), Color(0xFFF5E6EA), Color(0xFFF4E2E7),
    Color(0xFFF3DFE4), Color(0xFFF2DBE1), Color(0xFFF1D7DE),
    Color(0xFFF1D4DB), Color(0xFFF0D0D8), Color(0xFFEFCCD5),
    Color(0xFFEFC8D2),

    // Tier X: Violet, Levels 91-100.
    Color(0xFFF0E9F6), Color(0xFFEDE6F5), Color(0xFFEBE2F4),
    Color(0xFFE9DFF3), Color(0xFFE7DBF2), Color(0xFFE4D7F1),
    Color(0xFFE2D4F1), Color(0xFFE0D0F0), Color(0xFFDECCEF),
    Color(0xFFDBC8EF),
  ];

  static int normalizeLevel(int level) {
    return level.clamp(minimumLevel, maximumLevel).toInt();
  }

  static int tierForLevel(int level) {
    return ((normalizeLevel(level) - 1) ~/ 10) + 1;
  }

  static Color backgroundColor(int level, Brightness brightness) {
    final lightColor = _lightBackgrounds[normalizeLevel(level) - 1];
    if (brightness == Brightness.light) return lightColor;
    return Color.lerp(lightColor, _darkBase, _darkBlend)!;
  }

  static Color foregroundColor(Brightness brightness) {
    return brightness == Brightness.light
        ? _lightForeground
        : _darkForeground;
  }

  /// A more saturated tier accent. Light mode darkens it for contrast on
  /// pale surfaces; dark mode lightens it for contrast on dark surfaces.
  /// The same accent is used for the panel outline and its inner content.
  static Color accentColor(int level, Brightness brightness) {
    final base = _lightBackgrounds[normalizeLevel(level) - 1];
    final hsl = HSLColor.fromColor(base);
    final saturation = math.max(0.52, hsl.saturation * 1.35)
        .clamp(0.0, 0.68)
        .toDouble();
    return hsl
        .withSaturation(saturation)
        .withLightness(brightness == Brightness.light ? 0.34 : 0.72)
        .toColor();
  }

  /// Retained for callers that describe the tier accent as a border color.
  static Color borderColor(int level, Brightness brightness) {
    return accentColor(level, brightness);
  }

  /// Exposes the approved light colors for palette inspection and tests.
  static List<Color> get lightPalette => _lightBackgrounds;
}