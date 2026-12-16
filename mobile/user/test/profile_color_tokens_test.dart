import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/profile/presentation/pages/profile_page.dart';

void main() {
  for (final appearance in [
    (name: 'light', theme: FixbackTheme.light),
    (name: 'dark', theme: FixbackTheme.dark),
  ]) {
    testWidgets('Profile Level inner border follows Level tokens in ${appearance.name} mode', (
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

      final panelFinder = find.byKey(
        const ValueKey('profile-level-inner-border'),
      );
      expect(panelFinder, findsOneWidget);
      final panel = tester.widget<Container>(panelFinder);
      final brightness = appearance.theme.brightness;
      final border = (panel.decoration as BoxDecoration).border! as Border;

      expect(
        border.top.color,
        FixbackLevelBadgeTokens.borderColor(3, brightness),
      );
      expect(find.text('LEVEL'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });
  }
}
