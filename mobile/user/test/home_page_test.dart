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

Future<void> _pumpHome(
  WidgetTester tester, {
  ValueNotifier<bool>? postDetailExpanded,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: FixbackTheme.light,
      home: Scaffold(
        body: HomePage(postDetailExpanded: postDetailExpanded),
      ),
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
      tester.getSize(find.byKey(const ValueKey('home-header')).first).height,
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
    final commentAction = find
        .byKey(_postKey('home-post-comment-button'))
        .last;
    final shareAction = find
        .byKey(_postKey('home-post-share-button'))
        .last;
    expect(
      find.descendant(of: commentAction, matching: find.text('24')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shareAction, matching: find.text('6')),
      findsOneWidget,
    );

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

  testWidgets('Post context field mirrors the Maps category icon and status', (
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
        matching: find.byIcon(Icons.directions_walk_outlined),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: field, matching: find.byType(InkWell)),
      findsNothing,
    );
    expect(
      find.byTooltip('Pedestrian access · In progress'),
      findsOneWidget,
    );
    expect(find.textContaining('2h ago'), findsOneWidget);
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
    final profileSheet = find.byKey(
      const ValueKey('home-profile-modal-mayaputri'),
    );
    expect(
      find.descendant(of: profileSheet, matching: find.text('Connect')),
      findsOneWidget,
    );
    expect(find.text('Level 1'), findsOneWidget);
    expect(find.text('Posts'), findsOneWidget);
    expect(find.text('Contrib.'), findsOneWidget);
    expect(find.text('Connections'), findsOneWidget);
    expect(find.text('Impact'), findsOneWidget);
    expect(find.text('See Profile'), findsOneWidget);
  });

  testWidgets('Profile modal expands to half-full without placeholder identity data', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    await _pumpHome(tester);

    final username = find.text('mayaputri').first;
    await tester.ensureVisible(username);
    await tester.tap(username);
    await tester.pumpAndSettle();

    final profileSheet = find.byKey(
      const ValueKey('home-profile-modal-mayaputri'),
    );
    final profileSurface = find.byKey(
      const ValueKey('home-profile-sheet-surface'),
    );
    expect(profileSheet, findsOneWidget);
    expect(profileSurface, findsOneWidget);
    final compactHeight = tester.getSize(profileSurface).height;
    expect(compactHeight, inInclusiveRange(330, 390));
    expect(find.text('Bio'), findsNothing);
    expect(find.text('Member'), findsNothing);
    expect(find.text('Maya Putri'), findsNothing);
    expect(find.text('See Profile'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('home-profile-see-profile')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Post History'), findsOneWidget);
    expect(find.text('PREVIEW DATA'), findsNothing);
    expect(find.text('Preview profile data'), findsNothing);
    expect(find.text('Maya Putri'), findsNothing);
    expect(find.text('Show less'), findsOneWidget);
    final halfFullHeight = tester.getSize(profileSurface).height;
    expect(halfFullHeight, greaterThan(compactHeight));
    expect(halfFullHeight, inInclusiveRange(560, 640));

    await tester.tap(
      find.byKey(const ValueKey('home-profile-collapse')),
    );
    await tester.pumpAndSettle();

    expect(find.text('See Profile'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('home-profile-close')),
    );
    await tester.pumpAndSettle();

    expect(profileSheet, findsNothing);
  });

  testWidgets('Comment author opens the profile modal over the post detail', (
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

    final commentUsername = find.descendant(
      of: find.byKey(const ValueKey('home-comments-list')),
      matching: find.byKey(
        const ValueKey('home-comment-username-dimaspratama'),
      ),
    ).first;
    await tester.ensureVisible(commentUsername);
    await tester.tap(commentUsername);
    await tester.pump(const Duration(milliseconds: 360));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('home-comments-list')),
      findsNothing,
    );
    final commenterProfile = find.byKey(
      const ValueKey('home-profile-modal-dimaspratama'),
    );
    expect(commenterProfile, findsOneWidget);
    expect(
      find.descendant(
        of: commenterProfile,
        matching: find.text('dimaspratama'),
      ),
      findsOneWidget,
    );
    expect(find.text('Post History'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('home-profile-close')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(_postKey('home-post-detail-screen')),
      findsOneWidget,
    );
  });

  testWidgets('Profile post history opens its post and Back restores profile', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final postDetailExpanded = ValueNotifier<bool>(false);
    await _pumpHome(tester, postDetailExpanded: postDetailExpanded);

    final username = find.text('mayaputri').first;
    await tester.ensureVisible(username);
    await tester.tap(username);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('home-profile-see-profile')),
    );
    await tester.pumpAndSettle();

    final historyPost = find.text(
      'Damaged pedestrian walkway near the market',
    ).last;
    await tester.ensureVisible(historyPost);
    await tester.tap(historyPost);
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsOneWidget);
    expect(postDetailExpanded.value, isTrue);
    expect(
      find.byKey(_postKey('home-post-detail-screen')),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Post History'), findsOneWidget);
    expect(find.text('See Profile'), findsNothing);
    expect(postDetailExpanded.value, isTrue);

    await tester.tap(
      find.byKey(const ValueKey('home-profile-close')),
    );
    await tester.pumpAndSettle();
    expect(postDetailExpanded.value, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    postDetailExpanded.dispose();
  });

  testWidgets(
    'Profile opened from a history post preserves Post Detail and comments',
    (tester) async {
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

      final historyPost = find.text(
        'Damaged pedestrian walkway near the market',
      ).last;
      await tester.ensureVisible(historyPost);
      await tester.tap(historyPost);
      await tester.pumpAndSettle();

      expect(find.text('POST DETAIL'), findsOneWidget);

      final historyAuthor = find.text('mayaputri').last;
      await tester.tap(historyAuthor);
      await tester.pumpAndSettle();

      final authorProfile = find.byKey(
        const ValueKey('home-profile-modal-mayaputri'),
      );
      expect(authorProfile, findsOneWidget);
      expect(find.text('POST DETAIL'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: authorProfile,
          matching: find.byKey(const ValueKey('home-profile-close')),
        ),
      );
      await tester.pumpAndSettle();

      expect(authorProfile, findsNothing);
      expect(find.text('POST DETAIL'), findsOneWidget);

      final commentAuthor = find.byKey(
        const ValueKey('home-comment-username-rinasari'),
      );
      await tester.ensureVisible(commentAuthor);
      await tester.tap(commentAuthor);
      await tester.pumpAndSettle();

      final commenterProfile = find.byKey(
        const ValueKey('home-profile-modal-rinasari'),
      );
      expect(commenterProfile, findsOneWidget);
      expect(find.text('POST DETAIL'), findsOneWidget);
      expect(find.text('Comments'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: commenterProfile,
          matching: find.byKey(const ValueKey('home-profile-close')),
        ),
      );
      await tester.pumpAndSettle();

      expect(commenterProfile, findsNothing);
      expect(find.text('POST DETAIL'), findsOneWidget);
      expect(find.text('Comments'), findsOneWidget);

      final commentInput = find.byKey(_postKey('home-post-comment-input'));
      await tester.ensureVisible(commentInput);
      await tester.enterText(commentInput, 'Comment layer remains interactive');
      await tester.tap(find.byKey(_postKey('home-post-send-comment')));
      await tester.pumpAndSettle();

      expect(find.text('Comment layer remains interactive'), findsOneWidget);
      expect(find.text('POST DETAIL'), findsOneWidget);

      await tester.tap(
        find.byKey(
          const ValueKey('home-post-detail-close-mayaputri'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('POST DETAIL'), findsNothing);
    },
  );

  testWidgets('Close from a history post exits exploration directly to Home', (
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

    final historyPost = find.text(
      'Damaged pedestrian walkway near the market',
    ).last;
    await tester.ensureVisible(historyPost);
    await tester.tap(historyPost);
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsOneWidget);
    await tester.tap(
      find.byKey(
        const ValueKey('home-post-detail-close-mayaputri'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(
        const ValueKey('home-profile-modal-mayaputri'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(_postKey('home-post-card')),
      findsOneWidget,
    );
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('Expanded profile X closes the modal instead of collapsing it', (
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

    final profileSheet = find.byKey(
      const ValueKey('home-profile-modal-mayaputri'),
    );
    expect(find.text('Post History'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('home-profile-close')),
    );
    await tester.pumpAndSettle();

    expect(profileSheet, findsNothing);
  });

  testWidgets('Drag down collapses expanded profile without dismissing it', (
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

    final dragHandle = find.byKey(
      const ValueKey('home-profile-drag-handle'),
    );
    expect(dragHandle, findsOneWidget);
    await tester.drag(dragHandle, const Offset(0, 180));
    await tester.pumpAndSettle();

    expect(find.text('See Profile'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-profile-modal-mayaputri')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('home-profile-close')),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('Commenter history post opens and Back restores the origin post', (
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

    final commentUsername = find.descendant(
      of: find.byKey(const ValueKey('home-comments-list')),
      matching: find.byKey(
        const ValueKey('home-comment-username-dimaspratama'),
      ),
    ).first;
    await tester.ensureVisible(commentUsername);
    await tester.tap(commentUsername);
    await tester.pump(const Duration(milliseconds: 360));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('home-profile-see-profile')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Post History'), findsOneWidget);

    final historyPost = find.text('Streetlight outage near the school').last;
    await tester.ensureVisible(historyPost);
    await tester.tap(historyPost);
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('home-post-detail-screen-dimaspratama'),
      ),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Post History'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('home-post-detail-screen-mayaputri'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('home-profile-close')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(
        const ValueKey('home-post-detail-screen-mayaputri'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Close from commenter history post returns to Home', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final postDetailExpanded = ValueNotifier<bool>(false);
    await _pumpHome(tester, postDetailExpanded: postDetailExpanded);

    final expandButton = find.byKey(_postKey('home-post-expand-button'));
    await tester.ensureVisible(expandButton);
    await tester.tap(expandButton);
    await tester.pumpAndSettle();
    expect(postDetailExpanded.value, isTrue);

    final seeAll = find.byKey(_postKey('home-see-all-comments'));
    await tester.ensureVisible(seeAll);
    await tester.tap(seeAll);
    await tester.pumpAndSettle();

    final commentUsername = find.descendant(
      of: find.byKey(const ValueKey('home-comments-list')),
      matching: find.byKey(
        const ValueKey('home-comment-username-dimaspratama'),
      ),
    ).first;
    await tester.ensureVisible(commentUsername);
    await tester.tap(commentUsername);
    await tester.pump(const Duration(milliseconds: 360));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('home-profile-see-profile')),
    );
    await tester.pumpAndSettle();

    final historyPost = find.text('Streetlight outage near the school').last;
    await tester.ensureVisible(historyPost);
    await tester.tap(historyPost);
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsOneWidget);
    expect(postDetailExpanded.value, isTrue);

    await tester.tap(
      find.byKey(
        const ValueKey('home-post-detail-close-dimaspratama'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(
        const ValueKey('home-profile-modal-dimaspratama'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey('home-post-detail-screen-dimaspratama'),
      ),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey('home-post-detail-screen-mayaputri'),
      ),
      findsNothing,
    );
    expect(find.byKey(_postKey('home-post-card')), findsOneWidget);
    expect(postDetailExpanded.value, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    postDetailExpanded.dispose();
  });

  testWidgets('Root profile overlay blocks taps on the navigation dock', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    var dockTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const HomePage(),
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                height: 52,
                child: Material(
                  color: const Color(0xFF2463A6),
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    key: const ValueKey('test-navigation-dock'),
                    onTap: () => dockTapCount++,
                    child: const Center(child: Text('DOCK')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final username = find.text('mayaputri').first;
    await tester.ensureVisible(username);
    await tester.tap(username);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('test-navigation-dock')));
    await tester.pumpAndSettle();

    expect(dockTapCount, 0);
    expect(
      find.byKey(const ValueKey('home-profile-modal-mayaputri')),
      findsOneWidget,
    );
  });

}
