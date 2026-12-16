import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/profile/presentation/pages/profile_page.dart';

void main() {
  for (final appearance in [
    (name: 'light', theme: FixbackTheme.light),
    (name: 'dark', theme: FixbackTheme.dark),
  ]) {
    testWidgets('Profile level badge uses Level tokens in ${appearance.name} mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: appearance.theme,
          home: const Scaffold(
            body: ProfilePage(username: 'test_account', levelLabel: 'Level 3'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final badgeFinder = find.byKey(
        const ValueKey('profile-level-badge'),
      );
      final badge = tester.widget<Container>(badgeFinder);
      final brightness = appearance.theme.brightness;

      expect(
        (badge.decoration as BoxDecoration).color,
        FixbackLevelBadgeTokens.backgroundColor(3, brightness),
      );

      final label = tester.widget<Text>(find.text('Level 3'));
      expect(
        label.style?.color,
        FixbackLevelBadgeTokens.foregroundColor(brightness),
      );
    });
  }
}
