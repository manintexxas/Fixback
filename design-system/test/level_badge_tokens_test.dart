import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

void main() {
  group('FixbackLevelBadgeTokens', () {
    test('produces a distinct tier-derived Level border in both appearances', () {
      for (var level = 1; level <= 100; level++) {
        final light = FixbackLevelBadgeTokens.borderColor(level, Brightness.light);
        final dark = FixbackLevelBadgeTokens.borderColor(level, Brightness.dark);
        expect(light, isNot(FixbackLevelBadgeTokens.backgroundColor(level, Brightness.light)));
        expect(dark, isNot(FixbackLevelBadgeTokens.backgroundColor(level, Brightness.dark)));
      }
      expect(
        FixbackLevelBadgeTokens.borderColor(1, Brightness.light),
        isNot(FixbackLevelBadgeTokens.borderColor(100, Brightness.light)),
      );
    });

    test('contains exactly 100 approved light palette colors', () {
      expect(FixbackLevelBadgeTokens.lightPalette, hasLength(100));
      expect(
        FixbackLevelBadgeTokens.backgroundColor(1, Brightness.light),
        const Color(0xFFE9EFF6),
      );
      expect(
        FixbackLevelBadgeTokens.backgroundColor(100, Brightness.light),
        const Color(0xFFDBC8EF),
      );
    });

    test('preserves ten color-family tiers', () {
      for (var level = 1; level <= 100; level++) {
        expect(
          FixbackLevelBadgeTokens.tierForLevel(level),
          ((level - 1) ~/ 10) + 1,
        );
      }
      expect(FixbackLevelBadgeTokens.tierForLevel(1000), 10);
    });

    test('clamps values outside the supported level range', () {
      expect(
        FixbackLevelBadgeTokens.backgroundColor(0, Brightness.light),
        FixbackLevelBadgeTokens.backgroundColor(1, Brightness.light),
      );
      expect(
        FixbackLevelBadgeTokens.backgroundColor(101, Brightness.light),
        FixbackLevelBadgeTokens.backgroundColor(100, Brightness.light),
      );
    });

    test('all light palette colors meet AA contrast with the label color', () {
      final foreground = FixbackLevelBadgeTokens.foregroundColor(
        Brightness.light,
      );
      for (var level = 1; level <= 100; level++) {
        expect(
          _contrastRatio(
            foreground,
            FixbackLevelBadgeTokens.backgroundColor(level, Brightness.light),
          ),
          greaterThanOrEqualTo(4.5),
          reason: 'Level $level light badge contrast',
        );
      }
    });

    test('dark palette keeps all 100 Level fills visually distinct', () {
      final colors = List<Color>.generate(
        100,
        (level) => FixbackLevelBadgeTokens.backgroundColor(
          level + 1,
          Brightness.dark,
        ),
      );
      expect(colors.toSet(), hasLength(100));
    });

    test('all dark palette colors meet AA contrast with the label color', () {
      final foreground = FixbackLevelBadgeTokens.foregroundColor(
        Brightness.dark,
      );
      for (var level = 1; level <= 100; level++) {
        expect(
          _contrastRatio(
            foreground,
            FixbackLevelBadgeTokens.backgroundColor(level, Brightness.dark),
          ),
          greaterThanOrEqualTo(4.5),
          reason: 'Level $level dark badge contrast',
        );
      }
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