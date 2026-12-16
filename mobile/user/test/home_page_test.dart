import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/presentation/pages/home_page.dart';

void main() {
  testWidgets('Home composer opens a floating menu with two photo actions', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(body: HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search accounts...'), findsOneWidget);
    expect(find.text('What do you want to share?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-composer-add-button')));
    await tester.pumpAndSettle();

    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Upload Photo'), findsOneWidget);
  });

  testWidgets('Preview post expands in place and closes back to its card', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(body: HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    final expandButton = find.byKey(
      const ValueKey('home-post-expand-button'),
    );
    await tester.ensureVisible(expandButton);
    await tester.tap(expandButton);
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsOneWidget);
    expect(find.text('Comments (1)'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-post-comment-input')),
      findsOneWidget,
    );

    final closeButton = find.byKey(
      const ValueKey('home-post-close-button'),
    );
    await tester.ensureVisible(closeButton);
    await tester.tap(closeButton);
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsNothing);
    expect(
      find.byKey(const ValueKey('home-post-expand-button')),
      findsOneWidget,
    );
  });

  testWidgets('Preview post Like toggles on and off', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(body: HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    final likeButton = find.byKey(
      const ValueKey('home-post-like-button'),
    );
    await tester.ensureVisible(likeButton);
    await tester.tap(likeButton);
    await tester.pump();

    expect(find.text('Unlike'), findsOneWidget);
    await tester.tap(likeButton);
    await tester.pump();

    expect(find.text('Like'), findsOneWidget);
  });
}
