import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/experience/data/experience_snapshot.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';

const _baselineStatistics = ProfileStatistics(
  posts: ProfileStatisticSnapshot(
    displayCount: 12,
    seasonActual: 12,
    seasonBaseline: 10,
  ),
  contributions: ProfileStatisticSnapshot(
    displayCount: 8,
    seasonActual: 8,
    seasonBaseline: 9,
  ),
  connections: ProfileStatisticSnapshot(
    displayCount: 17,
    seasonActual: 17,
    seasonBaseline: 17,
  ),
  impact: ProfileStatisticSnapshot(
    displayCount: 31,
    seasonActual: 31,
    seasonBaseline: 25,
  ),
);

void main() {
  testWidgets('Profile fits all four readable statistics without scrolling', (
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
            statistics: _baselineStatistics,
            locationLabel: 'Jakarta · Jakarta Timur',
            levelLabel: 'Level 3',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Profile'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-identity-username')), findsOneWidget);
    final handle = tester.widget<Text>(find.byKey(const ValueKey('profile-identity-username')));
    expect(handle.textSpan!.toPlainText(), '@endruw  ·  Newcomer');
    expect(find.text('Jakarta · Jakarta Timur'), findsOneWidget);
    expect(find.text('LEVEL'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Post History'), findsOneWidget);

    final header = tester.widget<Container>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.key == const ValueKey('profile-header'),
      ),
    );
    expect((header.decoration as BoxDecoration).border, isNotNull);

    final statisticsRow = find.byKey(
      const ValueKey('profile-statistics-list'),
    );
    expect(statisticsRow, findsOneWidget);
    expect(
      find.descendant(
        of: statisticsRow,
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );

    final cardKeys = [
      'profile-stat-posts',
      'profile-stat-contrib.',
      'profile-stat-connections',
      'profile-stat-impact',
    ];
    final cards = cardKeys.map(
      (key) => find.byKey(ValueKey<String>(key)),
    ).toList();

    for (final card in cards) {
      expect(card, findsOneWidget);
      expect(tester.getSize(card).width, greaterThan(70));
      expect(tester.getSize(card).width, lessThan(100));
      expect(tester.getSize(card).height, 112);
    }

    final firstRect = tester.getRect(cards[0]);
    for (var index = 1; index < cards.length; index++) {
      final previousRect = tester.getRect(cards[index - 1]);
      final currentRect = tester.getRect(cards[index]);
      expect(currentRect.top, firstRect.top);
      expect(
        currentRect.left - previousRect.right,
        FixbackSizes.space1,
      );
    }

    final postsLabel = tester.getTopLeft(find.text('Posts'));
    final postsCount = tester.getTopLeft(find.text('12'));
    final postsRect = tester.getRect(cards[0]);
    expect(postsLabel.dx, postsRect.left + FixbackSizes.space2 + 1);
    expect(postsCount.dx, postsLabel.dx);

    expect(find.text('20%'), findsOneWidget);
    expect(find.text('11%'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('24%'), findsOneWidget);
    expect(find.byIcon(Icons.trending_up_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.trending_down_rounded), findsOneWidget);
    expect(find.byIcon(Icons.trending_flat_rounded), findsOneWidget);
    expect(find.byIcon(Icons.groups_rounded), findsOneWidget);
  });

  testWidgets('Profile keeps cumulative counts visible while NET is hidden', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: ProfilePage(
            username: 'endruw',
            statistics: ProfileStatistics(
              posts: ProfileStatisticSnapshot(
                displayCount: 120,
                seasonActual: 15,
                seasonBaseline: 10,
              ),
              contributions: ProfileStatisticSnapshot(
                displayCount: 80,
                seasonActual: 8,
                seasonBaseline: 9,
              ),
              connections: ProfileStatisticSnapshot(
                displayCount: 30,
                seasonActual: 17,
                seasonBaseline: 17,
              ),
              impact: ProfileStatisticSnapshot(
                displayCount: 200,
                seasonActual: 31,
                seasonBaseline: 25,
              ),
              isSeasonComparisonVisible: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('120'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    expect(find.text('50%'), findsNothing);
    expect(find.text('11%'), findsNothing);
    expect(find.text('0%'), findsNothing);
    expect(find.text('24%'), findsNothing);
  });

  testWidgets('Profile hides trend when the Season baseline is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: ProfilePage(
            username: 'endruw',
            statistics: ProfileStatistics(
              posts: ProfileStatisticSnapshot(
                displayCount: 9,
                seasonActual: 2,
                seasonBaseline: null,
              ),
              contributions: ProfileStatisticSnapshot(
                displayCount: 8,
                seasonActual: 0,
                seasonBaseline: null,
              ),
              connections: ProfileStatisticSnapshot(
                displayCount: 7,
                seasonActual: 1,
                seasonBaseline: null,
              ),
              impact: ProfileStatisticSnapshot(
                displayCount: 6,
                seasonActual: 1,
                seasonBaseline: null,
              ),
              isSeasonComparisonVisible: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('9'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.text('—'), findsNothing);
    expect(find.text('NEW +2'), findsNothing);
  });

  testWidgets('Profile location defaults to Unset', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: ProfilePage(username: 'endruw'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unset'), findsOneWidget);
  });

  testWidgets('Profile empty history explains that there are no posts yet', (
    tester,
  ) async {
    var createPostTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: ProfilePage(
            username: 'test_account',
            onCreatePostTap: () => createPostTapCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('profile-empty-post-history')),
      findsOneWidget,
    );
    expect(find.text('No posts yet'), findsOneWidget);
    expect(
      find.text('Your posts will appear here once you share your first update.'),
      findsOneWidget,
    );
    expect(find.text('Share your first post'), findsOneWidget);
    expect(find.text('What do you want to share?'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('profile-create-post-button')),
    );
    await tester.pump();

    expect(createPostTapCount, 1);
  });

  testWidgets('Profile shows total EXP and progress without a separate reward label', (
    tester,
  ) async {
    final now = DateTime.now();

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: ProfilePage(
            username: 'endruw',
            experience: ExperienceSnapshot(
              level: 5,
              totalExp: 120,
              progressExp: 20,
              requiredExp: 50,
              nextLevelTotalExp: 150,
              recentReward: RecentExperienceReward(
                activity: 'PHOTO_POST',
                rewardExp: 5,
                createdAt: now.subtract(const Duration(minutes: 2)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('LEVEL'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('120 EXP / 150'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-level-inner-border')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-recent-exp-indicator')), findsNothing);
    expect(find.textContaining('+5 EXP'), findsNothing);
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
            username: 'test_account',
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
