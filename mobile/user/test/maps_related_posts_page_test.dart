import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';
import 'package:user/features/maps/presentation/data/map_issue_cluster_previews.dart';
import 'package:user/features/maps/presentation/pages/maps_related_posts_page.dart';

void main() {
  testWidgets('related posts use expandable report cards, not feed cards',
      (tester) async {
    final posts = mapIssueClusterPreviews.first.relatedPosts;

    await tester.pumpWidget(
      MaterialApp(
        home: MapRelatedPostsPage(posts: posts),
      ),
    );

    expect(find.text('RELATED POSTS'), findsOneWidget);
    expect(find.byType(MapRelatedPostCard), findsNWidgets(posts.length));
    expect(find.byType(HomePreviewPostCard), findsNothing);
    expect(find.text(posts.first.username), findsOneWidget);
    expect(find.text(posts.first.description), findsNothing);

    await tester.tap(
      find.byKey(
        ValueKey<String>(
          'maps-related-post-expand-' + posts.first.username,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(posts.first.description), findsOneWidget);
    expect(find.text('Photo preview unavailable'), findsOneWidget);
  });

  testWidgets('related posts close action pops the page', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => MapRelatedPostsPage(
                      posts: homePreviewPosts,
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('RELATED POSTS'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('maps-related-posts-close')));
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsOneWidget);
    expect(find.text('RELATED POSTS'), findsNothing);
  });
}
