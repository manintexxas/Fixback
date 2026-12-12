import 'package:flutter/painting.dart';

/// Primitive colors for the FIXBACK light appearance.
///
/// Values are intentionally limited to palette decisions approved for the
/// Minimalist Slate & Soft Lilac identity. Existing neutral status surfaces
/// and shadow values are retained where no replacement value was approved.
abstract final class FixbackLightColorPrimitives {
  // Canvas and surfaces.
  static const Color canvas = Color(0xFFF6F6FA);
  static const Color surface = Color(0xFFFCFCFE);
  static const Color surfaceContainer = Color(0xFFEEF0F5);

  // FIXBACK blue identity and supporting lilac.
  static const Color primary = Color(0xFF4968B1);
  static const Color onPrimary = surface;
  static const Color secondary = Color(0xFFE8EDF7);
  static const Color onSecondary = Color(0xFF292D3B);
  static const Color accentLilac = Color(0xFF76679F);

  // Text and boundaries.
  static const Color textPrimary = Color(0xFF292D3B);
  static const Color textSecondary = Color(0xFF626B7B);
  static const Color border = Color(0xFFDEE1E9);
  static const Color borderSubtle = Color(0xFFE5E7EB);

  // Functional foreground colors.
  static const Color success = Color(0xFF2F704F);
  static const Color warning = Color(0xFF94612A);
  static const Color error = Color(0xFFA34B56);
  static const Color info = primary;

  // Existing soft functional surfaces retained for Light Mode.
  static const Color successContainer = Color(0xFFDCFCE7);
  static const Color warningContainer = Color(0xFFFEF3C7);
  static const Color errorContainer = Color(0xFFFEE2E2);
  static const Color infoContainer = secondary;

  // Existing neutral shadow primitives retained.
  static const Color shadow = Color(0x14000000);
  static const Color shadowStrong = Color(0x24000000);
}

/// Primitive colors for the FIXBACK dark appearance.
abstract final class FixbackDarkColorPrimitives {
  // Canvas and surfaces. Avoid pure black.
  static const Color canvas = Color(0xFF20232A);
  static const Color surface = Color(0xFF292C35);
  static const Color surfaceContainer = Color(0xFF323540);

  // FIXBACK blue identity and supporting lilac.
  static const Color primary = Color(0xFFAAB9E8);
  static const Color onPrimary = canvas;
  static const Color secondary = Color(0xFF333D55);
  static const Color onSecondary = Color(0xFFF1F0F6);
  static const Color accentLilac = Color(0xFFB7A9E2);

  // Text and boundaries.
  static const Color textPrimary = Color(0xFFF1F0F6);
  static const Color textSecondary = Color(0xFFB5B8C5);
  static const Color border = Color(0xFF424550);
  static const Color borderSubtle = border;

  // Functional foreground colors.
  static const Color success = Color(0xFF8AC6A3);
  static const Color warning = Color(0xFFE5C080);
  static const Color error = Color(0xFFE7A0A7);
  static const Color info = primary;

  // Dark status containers remain neutral; state is carried by semantic
  // foreground color plus text/icon, rather than a saturated surface fill.
  static const Color successContainer = surfaceContainer;
  static const Color warningContainer = surfaceContainer;
  static const Color errorContainer = surfaceContainer;
  static const Color infoContainer = surfaceContainer;

  // Existing shadow primitives retained. Dark surface hierarchy carries most
  // of the elevation distinction; these shadows remain deliberately subtle.
  static const Color shadow = Color(0x14000000);
  static const Color shadowStrong = Color(0x24000000);
}
