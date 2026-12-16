import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/experience/data/experience_snapshot.dart';

void main() {
  test('parses Level and most recent reward from Experience API', () {
    final snapshot = ExperienceSnapshot.fromApiResponse({
      'data': {
        'level': 3,
        'recent_reward': {
          'activity_type': 'PHOTO_POST',
          'reward_exp': 10,
          'created_at': '2026-12-17T03:30:00Z',
        },
      },
    });

    expect(snapshot.level, 3);
    expect(snapshot.recentReward, isNotNull);
    expect(snapshot.recentReward!.activity, 'PHOTO_POST');
    expect(snapshot.recentReward!.rewardExp, 10);
    expect(
      snapshot.recentReward!.createdAt,
      DateTime.parse('2026-12-17T03:30:00Z'),
    );
  });

  test('accepts a Level snapshot before the first reward', () {
    final snapshot = ExperienceSnapshot.fromApiResponse({
      'data': {'level': 1, 'recent_reward': null},
    });

    expect(snapshot.level, 1);
    expect(snapshot.recentReward, isNull);
  });

  test('rejects an invalid Level or malformed recent reward', () {
    expect(
      () => ExperienceSnapshot.fromApiResponse({
        'data': {'level': 0, 'recent_reward': null},
      }),
      throwsFormatException,
    );

    expect(
      () => ExperienceSnapshot.fromApiResponse({
        'data': {
          'level': 2,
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
      reward.indicatorLabel,
      '+10 EXP · 2 menit yang lalu',
    );
  });
}
