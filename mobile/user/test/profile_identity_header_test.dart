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

void main() {
  testWidgets('Profile Seen Level panel hides EXP and progress', (tester) async {
    await tester.pumpWidget(
      _panel(level: 25, showProgress: false, totalEXP: 300, progressEXP: 50),
    );
    await tester.pumpAndSettle();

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

    expect(
      find.byKey(const ValueKey('profile-level-progress-reward-segment')),
      findsOneWidget,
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
