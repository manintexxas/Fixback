import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

void main() {
  group('Global color tokens', () {
    test('exposes brand colors', () {
      expect(FixbackColors.primary, const Color(0xFF2563EB));
      expect(FixbackColors.secondary, const Color(0xFFDBEAFE));
    });

    test('exposes semantic colors', () {
      expect(FixbackColors.success, const Color(0xFF15803D));
      expect(FixbackColors.warning, const Color(0xFFB45309));
      expect(FixbackColors.error, const Color(0xFFB91C1C));
      expect(FixbackColors.info, const Color(0xFF2563EB));
    });

    test('exposes shadow tokens', () {
      expect(FixbackColors.shadow, const Color(0x14000000));
      expect(FixbackColors.shadowStrong, const Color(0x24000000));
    });
  });

  group('Global size tokens', () {
    test('maintains spacing scale', () {
      expect(FixbackSizes.space1, 4);
      expect(FixbackSizes.space2, 8);
      expect(FixbackSizes.space3, 12);
      expect(FixbackSizes.space4, 16);
    });

    test('maintains minimum touch target', () {
      expect(FixbackSizes.minimumTouchTarget, 48);
    });

    test('maintains content maximum width', () {
      expect(FixbackSizes.contentMaxWidth, 640);
    });
  });

  group('Typography tokens', () {
    test('uses Inter as the primary font family', () {
      expect(FixbackTypography.fontFamily, 'Inter');
    });

    test('exposes consistent heading styles', () {
      expect(FixbackTypography.headingLargeStyle.fontSize, 28);
      expect(
        FixbackTypography.headingLargeStyle.fontWeight,
        FontWeight.w700,
      );
    });

    test('exposes body styles', () {
      expect(FixbackTypography.bodyMediumStyle.fontSize, 14);
      expect(
        FixbackTypography.bodyMediumStyle.fontWeight,
        FontWeight.w400,
      );
    });
  });

  group('Button tokens', () {
    test('respects global touch target', () {
      expect(
        FixbackButtonTokens.minimumHeight,
        FixbackSizes.minimumTouchTarget,
      );
    });

    test('uses global brand colors', () {
      expect(FixbackButtonTokens.background, FixbackColors.primary);
      expect(FixbackButtonTokens.foreground, FixbackColors.onPrimary);
    });
  });

  group('Ticket card tokens', () {
    test('uses widescreen image ratio', () {
      expect(FixbackTicketCardTokens.imageAspectRatio, 16 / 9);
    });

    test('limits description length', () {
      expect(FixbackTicketCardTokens.descriptionMaxLines, 2);
    });

    test('respects global card radius', () {
      expect(
        FixbackTicketCardTokens.radius,
        FixbackSizes.cardRadius,
      );
    });
  });

  group('Status badge tokens', () {
    test('maps processing to informational colors', () {
      expect(
        FixbackStatusBadgeTokens.processingForeground,
        FixbackColors.info,
      );
      expect(
        FixbackStatusBadgeTokens.processingBackground,
        FixbackColors.infoSurface,
      );
    });

    test('maps repair to warning colors', () {
      expect(
        FixbackStatusBadgeTokens.repairForeground,
        FixbackColors.warning,
      );
      expect(
        FixbackStatusBadgeTokens.repairBackground,
        FixbackColors.warningSurface,
      );
    });

    test('maps resolved to success colors', () {
      expect(
        FixbackStatusBadgeTokens.resolvedForeground,
        FixbackColors.success,
      );
      expect(
        FixbackStatusBadgeTokens.resolvedBackground,
        FixbackColors.successSurface,
      );
    });
  });

  group('Location selector tokens', () {
    test('uses two-column status layout', () {
      expect(FixbackLocationSelectorTokens.statusGridColumns, 2);
    });

    test('respects global modal radius', () {
      expect(
        FixbackLocationSelectorTokens.sheetRadius,
        FixbackSizes.modalRadius,
      );
    });

    test('provides a minimum touch target for apply action', () {
      expect(
        FixbackLocationSelectorTokens.applyButtonHeight,
        FixbackSizes.minimumTouchTarget,
      );
    });
  });

  group('Bottom navigation tokens', () {
    test('uses global shadow color', () {
      expect(
        FixbackBottomNavigationTokens.shadowColor,
        FixbackColors.shadow,
      );
    });

    test('uses the global primary color for report action', () {
      expect(
        FixbackBottomNavigationTokens.reportButtonColor,
        FixbackColors.primary,
      );
    });

    test('maintains minimum navigation item height', () {
      expect(
        FixbackBottomNavigationTokens.itemMinimumHeight,
        FixbackSizes.minimumTouchTarget,
      );
    });
  });
}
