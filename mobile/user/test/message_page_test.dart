import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/message/presentation/pages/message_page.dart';
import 'test_support/message_fixtures.dart';

void main() {
  for (final appearance in [
    (name: 'light', theme: FixbackTheme.light),
    (name: 'dark', theme: FixbackTheme.dark),
  ]) {
    testWidgets('Message uses FIXBACK semantic colors in ${appearance.name} mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: appearance.theme,
          home: const Scaffold(body: MessagePage(conversations: messageTestConversations)),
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
      expect(pageBackground.color, theme.colorScheme.surface);

      final header = tester.widget<Container>(
        find.byKey(const ValueKey('message-header')),
      );
      expect((header.decoration as BoxDecoration).color, theme.colorScheme.surface);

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
        theme.colorScheme.surface,
      );

      final unreadRow = tester.widget<Material>(
        find.byKey(const ValueKey('message-conversation-KS')),
      );
      expect(
        unreadRow.color,
        theme.colorScheme.primaryContainer,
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
        theme.colorScheme.primaryContainer,
      );

      final composeButton = tester.widget<IconButton>(
        find.byKey(const ValueKey('message-compose-action')),
      );
      expect(
        composeButton.style?.foregroundColor?.resolve({}),
        theme.colorScheme.primary,
      );
    });
  }
}
