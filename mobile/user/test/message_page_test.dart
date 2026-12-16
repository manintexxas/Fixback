import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/message/presentation/pages/message_page.dart';

void main() {
  for (final appearance in [
    (name: 'light', theme: FixbackTheme.light),
    (name: 'dark', theme: FixbackTheme.dark),
  ]) {
    testWidgets('Message uses FIXBACK semantic colors in ${appearance.name} mode', (
      tester,
    ) async {
      await tester.view.setPhysicalSize(const Size(390, 844));
      await tester.view.setDevicePixelRatio(1);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: appearance.theme,
          home: const Scaffold(body: MessagePage()),
        ),
      );
      await tester.pumpAndSettle();

      final context = tester.element(
        find.byKey(const ValueKey('message-page-background')),
      );
      final fixback = FixbackColors.of(context);
      final theme = Theme.of(context);

      final pageBackground = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('message-page-background')),
      );
      expect(pageBackground.color, fixback.canvas);

      final header = tester.widget<Container>(
        find.byKey(const ValueKey('message-header')),
      );
      expect((header.decoration as BoxDecoration).color, fixback.canvas);

      final search = tester.widget<Container>(
        find.byKey(const ValueKey('message-search-field')),
      );
      expect(
        (search.decoration as BoxDecoration).color,
        fixback.surfaceContainer,
      );

      final conversationList = tester.widget<Container>(
        find.byKey(const ValueKey('message-conversation-list')),
      );
      expect(
        (conversationList.decoration as BoxDecoration).color,
        fixback.surfaceContainer,
      );

      final unreadRow = tester.widget<Material>(
        find.byKey(const ValueKey('message-conversation-KS')),
      );
      expect(
        unreadRow.color,
        fixback.accentLilac.withValues(alpha: 0.12),
      );

      final readRow = tester.widget<Material>(
        find.byKey(const ValueKey('message-conversation-RK')),
      );
      expect(readRow.color, theme.colorScheme.surface);

      final unreadBadge = tester.widget<Container>(
        find.byKey(const ValueKey('message-unread-total')),
      );
      expect(
        (unreadBadge.decoration as BoxDecoration).color,
        fixback.accentLilac,
      );

      final composeButton = tester.widget<IconButton>(
        find.byKey(const ValueKey('message-compose-action')),
      );
      expect(
        composeButton.style?.foregroundColor?.resolve({}),
        fixback.accentLilac,
      );
    });
  }
}
