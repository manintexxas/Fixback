import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';

void main() {
  test('map preview entries have valid coordinates and distinct category icons', () {
    expect(homePreviewPosts, isNotEmpty);
    for (final post in homePreviewPosts) {
      expect(post.hasLocation, isTrue);
      expect(post.latitude, inInclusiveRange(-90, 90));
      expect(post.longitude, inInclusiveRange(-180, 180));
    }

    expect(
      homePreviewPosts.map((post) => post.markerIcon).toSet(),
      hasLength(homePreviewPosts.length),
    );
  });

  test('posts without a coordinate pair are not map eligible', () {
    const post = HomePreviewPostData(
      username: 'no-location',
      authorInitials: 'NL',
      freshnessLabel: 'now',
      locationLabel: 'Unknown location',
      title: 'Post without map location',
      description: 'This post should not create a marker.',
      contributionLevel: 'Level 1',
      contextColorRole: FixbackSemanticColorRole.primary,
      freshnessAge: Duration.zero,
      likeCount: 0,
      shareCount: 0,
      postCount: 0,
      locationCount: 0,
      markerIcon: Icons.report_outlined,
    );

    expect(post.hasLocation, isFalse);
  });

  testWidgets('map preview opens the existing Home post detail screen', (
    tester,
  ) async {
    final post = homePreviewPosts.first;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return Center(
                child: TextButton(
                  key: const ValueKey('open-map-preview-post'),
                  onPressed: () => openHomePreviewPostDetail(context, post),
                  child: const Text('View Post'),
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-map-preview-post')));
    await tester.pumpAndSettle();

    expect(find.text('POST DETAIL'), findsOneWidget);
    expect(find.text(post.title), findsOneWidget);
    expect(find.text(post.username), findsOneWidget);
  });
}
