import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

void main() {
  group('Light and dark theme configuration', () {
    test('exposes the approved light appearance palette', () {
      final theme = FixbackTheme.light;
      final colors = theme.extension<FixbackColors>()!;

      expect(theme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, const Color(0xFFF6F6FA));
      expect(theme.colorScheme.primary, const Color(0xFF4968B1));
      expect(theme.colorScheme.surface, const Color(0xFFFCFCFE));
      expect(colors.accentLilac, const Color(0xFF76679F));
    });

    test('exposes the approved dark appearance palette', () {
      final theme = FixbackTheme.dark;
      final colors = theme.extension<FixbackColors>()!;

      expect(theme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, const Color(0xFF20232A));
      expect(theme.colorScheme.primary, const Color(0xFFAAB9E8));
      expect(theme.colorScheme.surface, const Color(0xFF292C35));
      expect(colors.accentLilac, const Color(0xFFB7A9E2));
    });

    test('interpolates FIXBACK semantic colors between appearances', () {
      final light = FixbackTheme.light.extension<FixbackColors>()!;
      final dark = FixbackTheme.dark.extension<FixbackColors>()!;

      final midpoint = light.lerp(dark, 0.5);

      expect(midpoint, isA<FixbackColors>());
      expect(midpoint.canvas, isNot(light.canvas));
      expect(midpoint.canvas, isNot(dark.canvas));
    });
  });

  group('Semantic color roles', () {
    test('all roles resolve from the active light and dark palettes', () {
      for (final theme in [FixbackTheme.light, FixbackTheme.dark]) {
        final scheme = theme.colorScheme;
        final colors = theme.extension<FixbackColors>()!;

        expect(
          FixbackSemanticColorRole.primary.resolve(scheme, colors),
          scheme.primary,
        );
        expect(
          FixbackSemanticColorRole.secondary.resolve(scheme, colors),
          scheme.secondary,
        );
        expect(
          FixbackSemanticColorRole.info.resolve(scheme, colors),
          colors.info,
        );
        expect(
          FixbackSemanticColorRole.warning.resolve(scheme, colors),
          colors.warning,
        );
        expect(
          FixbackSemanticColorRole.success.resolve(scheme, colors),
          colors.success,
        );
        expect(
          FixbackSemanticColorRole.error.resolve(scheme, colors),
          scheme.error,
        );
      }
    });
  });

  group('Core color contrast', () {
    test('light primary content meets WCAG AA normal-text contrast', () {
      final scheme = FixbackTheme.light.colorScheme;
      expect(_contrastRatio(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5));
    });

    test('dark primary content meets WCAG AA normal-text contrast', () {
      final scheme = FixbackTheme.dark.colorScheme;
      expect(_contrastRatio(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5));
    });

    test('primary, secondary, tertiary, and error content meet WCAG AA', () {
      for (final theme in [FixbackTheme.light, FixbackTheme.dark]) {
        final scheme = theme.colorScheme;
        expect(_contrastRatio(scheme.onPrimary, scheme.primary),
            greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(scheme.onSecondary, scheme.secondary),
            greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(scheme.onTertiary, scheme.tertiary),
            greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(scheme.onError, scheme.error),
            greaterThanOrEqualTo(4.5));
      }
    });

    test('light primary and secondary text meet WCAG AA on their surfaces', () {
      final theme = FixbackTheme.light;
      final scheme = theme.colorScheme;
      final colors = theme.extension<FixbackColors>()!;

      expect(_contrastRatio(scheme.onSurface, scheme.surface),
          greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(colors.textSecondary, scheme.surface),
          greaterThanOrEqualTo(4.5));
    });

    test('dark primary and secondary text meet WCAG AA on their surfaces', () {
      final theme = FixbackTheme.dark;
      final scheme = theme.colorScheme;
      final colors = theme.extension<FixbackColors>()!;

      expect(_contrastRatio(scheme.onSurface, scheme.surface),
          greaterThanOrEqualTo(4.5));
      expect(_contrastRatio(colors.textSecondary, scheme.surface),
          greaterThanOrEqualTo(4.5));
    });

    test('functional foregrounds meet WCAG AA on their status containers', () {
      for (final theme in [FixbackTheme.light, FixbackTheme.dark]) {
        final colors = theme.extension<FixbackColors>()!;
        expect(_contrastRatio(colors.success, colors.successContainer),
            greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(colors.warning, colors.warningContainer),
            greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(theme.colorScheme.error, colors.errorContainer),
            greaterThanOrEqualTo(4.5));
        expect(_contrastRatio(colors.info, colors.infoContainer),
            greaterThanOrEqualTo(4.5));
      }
    });
  });

  group('Size tokens', () {
    test('preserves the approved spacing rhythm', () {
      expect(FixbackSizes.space1, 4);
      expect(FixbackSizes.space2, 8);
      expect(FixbackSizes.space3, 12);
      expect(FixbackSizes.space4, 16);
      expect(FixbackSizes.space5, 24);
      expect(FixbackSizes.space6, 32);
      expect(FixbackSizes.space7, 40);
      expect(FixbackSizes.space8, 48);
    });

    test('preserves shared dimensions', () {
      expect(FixbackSizes.minimumTouchTarget, 48);
      expect(FixbackSizes.contentMaxWidth, 640);
      expect(FixbackSizes.cardRadius, FixbackSizes.radiusLarge);
      expect(FixbackSizes.modalRadius, FixbackSizes.radiusXLarge);
    });
  });

  group('Typography tokens', () {
    test('maps semantic text styles to Material TextTheme', () {
      expect(FixbackTypography.materialTextTheme.headlineLarge,
          FixbackTypography.headingLargeStyle);
      expect(FixbackTypography.materialTextTheme.bodyMedium,
          FixbackTypography.bodyMediumStyle);
      expect(FixbackTypography.technicalDataStyle.fontFamily, 'monospace');
    });

    test('does not force a custom global font family', () {
      expect(FixbackTypography.bodyMediumStyle.fontFamily, isNull);
    });
  });

  group('Component tokens', () {
    test('button dimensions follow the shared touch target', () {
      expect(
          FixbackButtonTokens.minimumHeight, FixbackSizes.minimumTouchTarget);
    });

    test('button colors resolve from ColorScheme', () {
      final scheme = FixbackTheme.light.colorScheme;
      expect(FixbackButtonTokens.primaryBackground(scheme), scheme.primary);
      expect(FixbackButtonTokens.primaryForeground(scheme), scheme.onPrimary);
    });

    test('status badge colors resolve from active semantic colors', () {
      final colors = FixbackTheme.dark.extension<FixbackColors>()!;
      expect(
          FixbackStatusBadgeTokens.resolvedForeground(colors), colors.success);
      expect(FixbackStatusBadgeTokens.repairForeground(colors), colors.warning);
    });

    test('ticket card preserves its description limit', () {
      expect(FixbackTicketCardTokens.descriptionMaxLines, 2);
    });

    test('location selector retains its shared modal radius', () {
      expect(
          FixbackLocationSelectorTokens.sheetRadius, FixbackSizes.modalRadius);
      expect(FixbackLocationSelectorTokens.applyButtonHeight,
          FixbackSizes.minimumTouchTarget);
    });

    test('bottom navigation resolves active color from ColorScheme', () {
      final scheme = FixbackTheme.dark.colorScheme;
      expect(FixbackBottomNavigationTokens.activeColor(scheme), scheme.primary);
      expect(FixbackBottomNavigationTokens.reportButtonForeground(scheme),
          scheme.onPrimary);
    });
  });
}

double _contrastRatio(Color foreground, Color background) {
  final foregroundLuminance = foreground.computeLuminance();
  final backgroundLuminance = background.computeLuminance();
  final lighter = foregroundLuminance > backgroundLuminance
      ? foregroundLuminance
      : backgroundLuminance;
  final darker = foregroundLuminance > backgroundLuminance
      ? backgroundLuminance
      : foregroundLuminance;
  return (lighter + 0.05) / (darker + 0.05);
}
