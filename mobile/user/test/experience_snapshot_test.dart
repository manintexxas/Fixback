import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/experience/data/experience_snapshot.dart';

void main() {
  test('parses private Level progress and the most recent reward', () {
    final snapshot = ExperienceSnapshot.fromApiResponse({
      'data': {
        'level': 5,
        'total_exp': 120,
        'progress_exp': 20,
        'required_exp': 50,
        'next_level_total_exp': 150,
        'recent_reward': {
          'activity_type': 'PHOTO_POST',
          'reward_exp': 5,
          'created_at': '2026-12-17T03:30:00Z',
        },
      },
    });

    expect(snapshot.level, 5);
    expect(snapshot.totalExp, 120);
    expect(snapshot.progressExp, 20);
    expect(snapshot.requiredExp, 50);
    expect(snapshot.nextLevelTotalExp, 150);
    expect(snapshot.recentReward, isNotNull);
    expect(snapshot.recentReward!.activity, 'PHOTO_POST');
    expect(snapshot.recentReward!.rewardExp, 5);
    expect(
      snapshot.recentReward!.createdAt,
      DateTime.parse('2026-12-17T03:30:00Z'),
    );
  });

  test('accepts a Level snapshot before the first reward', () {
    final snapshot = ExperienceSnapshot.fromApiResponse({
      'data': {
        'level': 1,
        'total_exp': 0,
        'progress_exp': 0,
        'required_exp': 10,
        'next_level_total_exp': 10,
        'recent_reward': null,
      },
    });

    expect(snapshot.level, 1);
    expect(snapshot.totalExp, 0);
    expect(snapshot.progressExp, 0);
    expect(snapshot.recentReward, isNull);
  });

  test('rejects invalid Level and inconsistent EXP progress', () {
    expect(
      () => ExperienceSnapshot.fromApiResponse({
        'data': {
          'level': 0,
          'total_exp': 0,
          'progress_exp': 0,
          'required_exp': 10,
          'next_level_total_exp': 10,
          'recent_reward': null,
        },
      }),
      throwsFormatException,
    );

    expect(
      () => ExperienceSnapshot.fromApiResponse({
        'data': {
          'level': 2,
          'total_exp': 20,
          'progress_exp': 21,
          'required_exp': 20,
          'next_level_total_exp': 30,
          'recent_reward': null,
        },
      }),
      throwsFormatException,
    );
  });

  test('rejects a malformed recent reward', () {
    expect(
      () => ExperienceSnapshot.fromApiResponse({
        'data': {
          'level': 2,
          'total_exp': 20,
          'progress_exp': 0,
          'required_exp': 20,
          'next_level_total_exp': 30,
          'recent_reward': {
            'activity_type': 'PHOTO_POST',
            'reward_exp': 0,
            'created_at': 'not-a-date',
          },
        },
      }),
      throwsFormatException,
    );
  });

  test('formats the most recent reward using a relative time label', () {
    final now = DateTime.parse('2026-12-17T10:00:00Z');
    final reward = RecentExperienceReward(
      activity: 'PHOTO_POST',
      rewardExp: 10,
      createdAt: now.subtract(const Duration(minutes: 2)),
    );

    expect(
      reward.relativeTimeLabel(now: now),
      '2 menit yang lalu',
    );
    expect(reward.indicatorLabel, startsWith('+10 EXP · '));
  });
}
