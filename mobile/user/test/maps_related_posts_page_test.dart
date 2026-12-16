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
    expect(find.text('No photo attached to this report'), findsOneWidget);
    expect(find.text('Hide preview'), findsOneWidget);
  });

  testWidgets('only one related post preview can be open at a time', (tester) async {
    final posts = mapIssueClusterPreviews.first.relatedPosts;
    expect(posts.length, greaterThan(1));

    await tester.pumpWidget(
      MaterialApp(
        home: MapRelatedPostsPage(posts: posts),
      ),
    );

    final firstCard = find.byKey(
      ValueKey<String>('maps-related-post-expand-${posts[0].username}'),
    );
    final secondCard = find.byKey(
      ValueKey<String>('maps-related-post-expand-${posts[1].username}'),
    );

    await tester.tap(firstCard);
    await tester.pumpAndSettle();
    expect(find.text(posts[0].description), findsOneWidget);
    expect(find.text(posts[1].description), findsNothing);

    await tester.ensureVisible(secondCard);
    await tester.pumpAndSettle();
    await tester.tap(secondCard);
    await tester.pumpAndSettle();
    expect(find.text(posts[0].description), findsNothing);
    expect(find.text(posts[1].description), findsOneWidget);

    await tester.tap(secondCard);
    await tester.pumpAndSettle();
    expect(find.text(posts[1].description), findsNothing);
    expect(
      find.descendant(
        of: secondCard,
        matching: find.text('See preview'),
      ),
      findsOneWidget,
    );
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
