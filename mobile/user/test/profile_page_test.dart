import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/profile/presentation/models/profile_statistics.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';

void main() {
  const statistics = ProfileStatistics(
    posts: ProfileStatisticSnapshot(
      totalCount: 25,
      currentMonthCount: 15,
      previousMonthCount: 10,
    ),
    contributions: ProfileStatisticSnapshot(
      totalCount: 12,
      currentMonthCount: 8,
      previousMonthCount: 8,
    ),
    connections: ProfileStatisticSnapshot(
      totalCount: 30,
      currentMonthCount: 5,
      previousMonthCount: 10,
    ),
    impact: ProfileStatisticSnapshot(
      totalCount: 4,
      currentMonthCount: 2,
      previousMonthCount: 0,
    ),
  );

  testWidgets('Profile shows username, level and spaced horizontal statistics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: ProfilePage(
            username: '@endruw',
            levelLabel: 'Level 3',
            statistics: statistics,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('@endruw'), findsOneWidget);
    expect(find.text('Level 3'), findsOneWidget);
    expect(find.text('Nama Pengguna'), findsNothing);
    expect(find.text('Post History'), findsOneWidget);

    final statisticsList = tester.widget<ListView>(
      find.byKey(const ValueKey('profile-statistics-list')),
    );
    expect(statisticsList.scrollDirection, Axis.horizontal);

    final postsCard = find.byKey(const ValueKey('profile-stat-posts'));
    final contributionsCard = find.byKey(
      const ValueKey('profile-stat-contributions'),
    );

    expect(postsCard, findsOneWidget);
    expect(contributionsCard, findsOneWidget);
    expect(tester.getSize(postsCard).width, 148);

    final postsRect = tester.getRect(postsCard);
    final contributionsRect = tester.getRect(contributionsCard);
    expect(
      contributionsRect.left - postsRect.right,
      FixbackSizes.space3,
    );

    expect(find.text('50%'), findsNWidgets(2));
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('Profile empty state opens the Create Post flow', (tester) async {
    var createPostTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: ProfilePage(
            onCreatePostTap: () => createPostTapCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile-empty-post-history')), findsOneWidget);
    expect(find.text('Share your first post'), findsOneWidget);
    expect(find.byIcon(Icons.photo_library_outlined), findsOneWidget);
    expect(find.text('Create Post'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('profile-create-post-button')));
    await tester.pump();

    expect(createPostTapCount, 1);
  });

  testWidgets('Profile Settings action invokes navigation callback', (
    tester,
  ) async {
    var settingsTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: ProfilePage(
            onSettingsTap: () => settingsTapCount++,
          ),
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey('profile-settings-button')),
    );
    await tester.pump();

    expect(settingsTapCount, 1);
  });
}
