import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/presentation/pages/home_page.dart';

const _firstPostUsername = 'mayaputri';

ValueKey<String> _postKey(String name) =>
    ValueKey<String>('$name-$_firstPostUsername');

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpHome(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FixbackTheme.light,
      home: const Scaffold(body: HomePage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Home header stays aligned and photo menu opens as popover', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('home-header'))).height,
      64,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('home-account-search'))).height,
      36,
    );

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Open camera'), findsOneWidget);
    expect(find.text('Upload Photo'), findsOneWidget);
    expect(find.text('Choose from photos'), findsOneWidget);
  });

  testWidgets('Profile request opens the existing Take Photo and Upload Photo menu', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final composerRequest = ValueNotifier<int>(0);
    addTearDown(composerRequest.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: HomePage(composerRequest: composerRequest),
        ),
      ),
    );
    await tester.pumpAndSettle();

    composerRequest.value += 1;
    await tester.pumpAndSettle();

    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Open camera'), findsOneWidget);
    expect(find.text('Upload Photo'), findsOneWidget);
    expect(find.text('Choose from photos'), findsOneWidget);
  });

  testWidgets('Tapping post content does not open detail; Expand opens full-screen detail', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final postCard = find.byKey(_postKey('home-post-card'));
    await tester.ensureVisible(postCard);
    await tester.tap(postCard);
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsNothing);

    final expandButton = find.byKey(_postKey('home-post-expand-button'));
    await tester.ensureVisible(expandButton);
    await tester.tap(expandButton);
    await tester.pumpAndSettle();

    final detailScreen = find.byKey(_postKey('home-post-detail-screen'));
    final detailScroll = find.byKey(_postKey('home-post-detail-scroll'));
    expect(detailScreen, findsOneWidget);
    expect(find.text('POST DETAIL'), findsOneWidget);
    final detailClose = find.byKey(_postKey('home-post-detail-close'));
    expect(detailClose, findsOneWidget);
    expect(
      find.descendant(
        of: detailClose,
        matching: find.byIcon(Icons.close_rounded),
      ),
      findsOneWidget,
    );
    expect(find.text('Comments'), findsOneWidget);
    expect(
      find.byKey(_postKey('home-post-comment-input')),
      findsOneWidget,
    );

    final expandedImage = find.descendant(
      of: detailScroll,
      matching: find.byType(AspectRatio),
    );
    expect(tester.widget<AspectRatio>(expandedImage).aspectRatio, 16 / 10);

    expect(
      find.descendant(of: detailScroll, matching: find.byTooltip('Like')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailScroll, matching: find.byTooltip('Comment')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: detailScroll, matching: find.byTooltip('Share')),
      findsOneWidget,
    );
    final commentAction = find.byKey(_postKey('home-post-comment-button'));
    final shareAction = find.byKey(_postKey('home-post-share-button'));
    expect(
      find.descendant(of: commentAction, matching: find.text('24')),
      findsOneWidget,
    );
    expect(find.descendant(of: shareAction, matching: find.text('6')), findsOneWidget);

    final closeButton = find.byKey(_postKey('home-post-detail-close'));
    await tester.ensureVisible(closeButton);
    await tester.tap(closeButton);
    await tester.pumpAndSettle();

    expect(detailScreen, findsNothing);
    expect(
      find.byKey(_postKey('home-post-expand-button')),
      findsOneWidget,
    );
  });

  testWidgets('Post detail opens full screen and returns to the Home feed', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final expandButton = find.byKey(_postKey('home-post-expand-button'));
    await tester.ensureVisible(expandButton);
    await tester.tap(expandButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(_postKey('home-post-detail-screen')),
      findsOneWidget,
    );
    expect(find.text('POST DETAIL'), findsOneWidget);

    await tester.tap(
      find.byKey(_postKey('home-post-detail-close')),
    );
    await tester.pumpAndSettle();

    final nextPostCard = find.byKey(
      const ValueKey('home-post-card-dimaspratama'),
    );
    await tester.ensureVisible(nextPostCard);
    await tester.pumpAndSettle();

    expect(nextPostCard, findsOneWidget);
    expect(find.text('dimaspratama'), findsOneWidget);
    expect(find.text('alyanabila'), findsOneWidget);
  });

  testWidgets('Comment action expands and focuses the comment input', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final commentButton = find.byKey(_postKey('home-post-comment-button'));
    await tester.ensureVisible(commentButton);
    await tester.tap(commentButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(_postKey('home-post-detail-screen')),
      findsOneWidget,
    );
    expect(
      find.byKey(_postKey('home-post-comment-input')),
      findsOneWidget,
    );
    expect(
      tester.getSize(
        find.byKey(_postKey('home-post-comment-input')),
      ).height,
      48,
    );
    expect(
      tester.getSize(find.byKey(_postKey('home-post-send-comment'))).height,
      48,
    );
  });

  testWidgets('See all comments opens a paginated comments viewer', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final expandButton = find.byKey(_postKey('home-post-expand-button'));
    await tester.ensureVisible(expandButton);
    await tester.tap(expandButton);
    await tester.pumpAndSettle();

    final seeAll = find.byKey(_postKey('home-see-all-comments'));
    await tester.ensureVisible(seeAll);
    await tester.tap(seeAll);
    await tester.pumpAndSettle();

    expect(find.text('Comments'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('home-comments-list')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-comments-input')), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('home-comments-list')),
      const Offset(0, -1600),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('home-comments-list')),
      const Offset(0, -1200),
    );
    await tester.pumpAndSettle();

    expect(find.text('24m ago'), findsOneWidget);
  });

  testWidgets('Like toggles on and off with an icon-only action', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final likeButton = find.byKey(_postKey('home-post-like-hit-target'));
    await tester.ensureVisible(likeButton);
    await tester.tap(likeButton);
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(_postKey('home-post-card')),
        matching: find.byTooltip('Unlike'),
      ),
      findsOneWidget,
    );
    expect(find.text('19'), findsOneWidget);

    await tester.tap(likeButton);
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(_postKey('home-post-card')),
        matching: find.byTooltip('Like'),
      ),
      findsOneWidget,
    );
    expect(find.text('18'), findsOneWidget);
  });

  testWidgets('Post context field is blank and freshness remains metadata', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final field = find.byKey(
      _postKey('home-post-context-indicator'),
    );
    expect(field, findsOneWidget);
    expect(
      find.descendant(
        of: field,
        matching: find.byType(Text),
      ),
      findsNothing,
    );
    expect(find.text('2h ago'), findsOneWidget);
    expect(
      find.byKey(_postKey('home-post-connect')),
      findsOneWidget,
    );

    final image = find.byKey(_postKey('home-post-image'));
    expect(image, findsOneWidget);
    expect(
      tester.widget<AspectRatio>(
        find.descendant(of: image, matching: find.byType(AspectRatio)),
      ).aspectRatio,
      16 / 10,
    );
    expect(
      find.descendant(
        of: image,
        matching: find.byType(Text),
      ),
      findsNothing,
    );

    final fieldContainer = tester.widget<Container>(field);
    final decoration = fieldContainer.decoration as BoxDecoration;
    expect(decoration.color, isNotNull);
  });

  testWidgets('Profile viewer shows username, Connect and contribution level', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final username = find.text('mayaputri').first;
    await tester.ensureVisible(username);
    await tester.tap(username);
    await tester.pumpAndSettle();

    expect(find.text('mayaputri'), findsNWidgets(2));
    expect(find.text('Maya Putri'), findsNothing);
    expect(find.text('@mayaputri'), findsNothing);
    expect(find.text('Connect'), findsNWidgets(2));
    expect(find.text('Level 1'), findsOneWidget);
    expect(find.text('Posts'), findsOneWidget);
    expect(find.text('Contrib.'), findsOneWidget);
    expect(find.text('Connections'), findsOneWidget);
    expect(find.text('Impact'), findsOneWidget);
    expect(find.text('See Profile'), findsOneWidget);
  });

  testWidgets('View Profile expands the profile sheet to full dummy profile', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final username = find.text('mayaputri').first;
    await tester.ensureVisible(username);
    await tester.tap(username);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('home-profile-see-profile')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Maya Putri'), findsOneWidget);
    expect(find.text('PREVIEW DATA'), findsOneWidget);
    expect(find.text('Post History'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-profile-back-to-preview')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('home-profile-back-to-preview')),
    );
    await tester.pumpAndSettle();

    expect(find.text('See Profile'), findsOneWidget);
    expect(find.text('Preview profile data'), findsOneWidget);
  });
}
