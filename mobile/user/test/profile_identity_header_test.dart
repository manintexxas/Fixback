import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/experience/data/experience_snapshot.dart';
import 'package:user/features/profile/presentation/widgets/profile_identity_header.dart';

Widget _panel({
  required int level,
  required bool showProgress,
  int totalEXP = 0,
  int progressEXP = 0,
  int requiredEXP = 10,
  int nextLevelTotalEXP = 10,
  RecentExperienceReward? recentReward,
}) {
  return MaterialApp(
    theme: FixbackTheme.light,
    home: Scaffold(
      body: Center(
        child: ProfileLevelPanel(
          key: const ValueKey('test-level-panel'),
          level: level,
          compact: !showProgress,
          showProgress: showProgress,
          totalEXP: totalEXP,
          progressEXP: progressEXP,
          requiredEXP: requiredEXP,
          nextLevelTotalEXP: nextLevelTotalEXP,
          recentReward: recentReward,
        ),
      ),
    ),
  );
}

Widget _identityHeader({
  required bool isOwner,
  int level = 1,
}) {
  return MaterialApp(
    theme: FixbackTheme.light,
    home: Scaffold(
      body: Center(
        child: ProfileIdentityHeader(
          avatar: const SizedBox(width: 84, height: 84),
          username: 'endruw',
          locationLabel: 'Jakarta Timur',
          isOwner: isOwner,
          level: level,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('username displays its level title in Profile and Profile Seen', (
    tester,
  ) async {
    for (final isOwner in [true, false]) {
      for (final level in [1, 11, 21, 31, 41, 51, 61, 71, 81, 91]) {
        await tester.pumpWidget(
          _identityHeader(isOwner: isOwner, level: level),
        );
        await tester.pumpAndSettle();

        final usernameFinder = find.byKey(
          const ValueKey('profile-identity-username'),
        );
        expect(usernameFinder, findsOneWidget);
        expect(
          find.byKey(
            const ValueKey('profile-identity-username-highlight'),
          ),
          findsNothing,
        );

        final username = tester.widget<Text>(usernameFinder);
        final spans = (username.textSpan! as TextSpan).children!;
        final handleSpan = spans[0] as TextSpan;
        final usernameSpan = spans[1] as TextSpan;
        final separatorSpan = spans[2] as TextSpan;
        final titleSpan = spans[3] as TextSpan;

        expect(handleSpan.text, '@');
        expect(usernameSpan.text, 'endruw');
        expect(separatorSpan.text, '  ·  ');
        expect(
          titleSpan.text,
          [
            'Newcomer',
            'The Rookie',
            'Explorer',
            'Pathfinder',
            'Contributor',
            'Advocate',
            'Guardian',
            'Vanguard',
            'Trailblazer',
            'Icon',
          ][((level - 1) ~/ 10)],
        );

        final context = tester.element(usernameFinder);
        final theme = Theme.of(context);
        expect(
          titleSpan.style?.color,
          FixbackLevelBadgeTokens.accentColor(level, theme.brightness),
        );
        expect(usernameSpan.style?.fontSize, isOwner ? 14 : 13);
        expect(usernameSpan.style?.fontWeight, FontWeight.w700);
        expect(titleSpan.style?.fontSize, isOwner ? 10 : 9);
      }
    }
  });

  testWidgets('Profile Seen Level panel hides EXP and progress', (
    tester,
  ) async {
    await tester.pumpWidget(
      _panel(level: 25, showProgress: false, totalEXP: 300, progressEXP: 50),
    );
    await tester.pumpAndSettle();

    final compactPanelFinder = find.byKey(
      const ValueKey('profile-level-inner-border'),
    );
    expect(compactPanelFinder, findsOneWidget);
    expect(tester.getSize(compactPanelFinder).height, 64);
    expect(find.text('LEVEL'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-level-exp-total')), findsNothing);
    expect(
      find.byKey(const ValueKey('profile-level-progress-base-segment')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('profile-level-progress-reward-segment')),
      findsNothing,
    );
  });

  testWidgets('Level 2 at 10 of 30 total EXP fills one third of the bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      _panel(
        level: 2,
        showProgress: true,
        totalEXP: 10,
        progressEXP: 0,
        requiredEXP: 20,
        nextLevelTotalEXP: 30,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('10 EXP / 30'), findsOneWidget);

    final barFinder = find.byKey(
      const ValueKey('profile-level-progress-bar'),
    );
    final baseSegmentFinder = find.byKey(
      const ValueKey('profile-level-progress-base-segment'),
    );
    expect(barFinder, findsOneWidget);
    expect(baseSegmentFinder, findsOneWidget);

    final barWidth = tester.getSize(barFinder).width;
    final filledWidth = tester.getSize(baseSegmentFinder).width;
    expect(filledWidth / barWidth, closeTo(1 / 3, 0.02));
  });

  testWidgets('Level 100 fixture progress renders a tier-coloured fill', (
    tester,
  ) async {
    await tester.pumpWidget(
      _panel(
        level: 100,
        showProgress: true,
        totalEXP: 50000,
        progressEXP: 500,
        requiredEXP: 1000,
        nextLevelTotalEXP: 50500,
      ),
    );
    await tester.pumpAndSettle();

    final accent = FixbackLevelBadgeTokens.accentColor(
      100,
      Brightness.light,
    );
    final tierFill = FixbackLevelBadgeTokens.backgroundColor(
      100,
      Brightness.light,
    );
    final panel = tester.widget<Container>(
      find.byKey(const ValueKey('profile-level-inner-border')),
    );
    final decoration = panel.decoration! as BoxDecoration;
    expect(decoration.color, isNot(accent));
    expect((decoration.border! as Border).top.color, accent);

    final levelLabel = tester.widget<Text>(find.text('LEVEL'));
    expect(levelLabel.style?.color, accent);
    final levelNumber = tester.widget<Text>(
      find.byKey(const ValueKey('profile-level-number')),
    );
    expect(levelNumber.style?.color, accent);

    final progressSegment = find.byKey(
      const ValueKey('profile-level-progress-base-segment'),
    );
    expect(progressSegment, findsOneWidget);
    final segment = tester.widget<ColoredBox>(progressSegment);
    expect(segment.color, tierFill);
    expect(tester.getSize(progressSegment).width, greaterThan(0));

    final panelContext = tester.element(
      find.byKey(const ValueKey('profile-level-inner-border')),
    );
    final colors = FixbackColors.of(panelContext);
    final track = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('profile-level-progress-track')),
    );
    expect(track.color, colors.borderSubtle.withValues(alpha: 0.56));

    expect(find.byKey(const ValueKey('profile-level-progress-bar')), findsOneWidget);
    expect(find.text('50000 EXP / 50500'), findsOneWidget);
  });

  testWidgets('new reward animates as a separate progress segment then merges', (
    tester,
  ) async {
    final firstRewardAt = DateTime(2026, 12, 17, 10);
    final nextRewardAt = firstRewardAt.add(const Duration(minutes: 5));

    await tester.pumpWidget(
      _panel(
        level: 5,
        showProgress: true,
        totalEXP: 120,
        progressEXP: 20,
        requiredEXP: 50,
        nextLevelTotalEXP: 150,
        recentReward: RecentExperienceReward(
          activity: 'PHOTO_POST',
          rewardExp: 5,
          createdAt: firstRewardAt,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('120 EXP / 150'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('profile-level-progress-base-segment')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('profile-level-progress-reward-segment')),
      findsNothing,
    );

    await tester.pumpWidget(
      _panel(
        level: 5,
        showProgress: true,
        totalEXP: 130,
        progressEXP: 30,
        requiredEXP: 50,
        nextLevelTotalEXP: 150,
        recentReward: RecentExperienceReward(
          activity: 'PHOTO_POST',
          rewardExp: 10,
          createdAt: nextRewardAt,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 380));

    final rewardSegmentFinder = find.byKey(
      const ValueKey('profile-level-progress-reward-segment'),
    );
    expect(rewardSegmentFinder, findsOneWidget);
    final rewardSegment = tester.widget<ColoredBox>(rewardSegmentFinder);
    final levelFill = FixbackLevelBadgeTokens.backgroundColor(
      5,
      Brightness.light,
    );
    expect(
      rewardSegment.color,
      Color.lerp(
        levelFill,
        FixbackLevelBadgeTokens.foregroundColor(Brightness.light),
        0.16,
      ),
    );
    expect(find.textContaining('+10 EXP'), findsNothing);

    await tester.pump(const Duration(milliseconds: 420));
    expect(
      find.byKey(const ValueKey('profile-level-progress-reward-segment')),
      findsNothing,
    );
    expect(find.text('130 EXP / 150'), findsOneWidget);
  });
}
