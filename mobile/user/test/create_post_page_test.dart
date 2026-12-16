import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/profile/presentation/pages/create_post_page.dart';

void main() {
  testWidgets('Create Post shows a draft composer without fake publishing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const CreatePostPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Create Post'), findsOneWidget);
    expect(find.byKey(const ValueKey('create-post-caption-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('create-post-add-photo-button')), findsOneWidget);
    expect(find.textContaining('Post publishing is not connected yet.'), findsOneWidget);

    final publishButton = find.byKey(
      const ValueKey('create-post-publish-button'),
    );
    expect(publishButton, findsOneWidget);
    expect(tester.widget<TextButton>(publishButton).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('create-post-caption-input')),
      'A sample caption',
    );
    await tester.pump();

    expect(tester.widget<TextButton>(publishButton).onPressed, isNull);
  });
}
