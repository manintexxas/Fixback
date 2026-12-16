class ExperienceSnapshot {
  const ExperienceSnapshot({
    required this.level,
    required this.recentReward,
  });

  final int level;
  final RecentExperienceReward? recentReward;

  factory ExperienceSnapshot.fromApiResponse(
    Map<String, dynamic> response,
  ) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const FormatException('Missing experience data.');
    }

    final data = Map<String, dynamic>.from(rawData);
    final rawLevel = data['level'];
    if (rawLevel is! num || rawLevel < 1) {
      throw const FormatException('Invalid experience level.');
    }

    final rawRecentReward = data['recent_reward'];
    if (rawRecentReward == null) {
      return ExperienceSnapshot(
        level: rawLevel.toInt(),
        recentReward: null,
      );
    }
    if (rawRecentReward is! Map) {
      throw const FormatException('Invalid recent experience reward.');
    }

    return ExperienceSnapshot(
      level: rawLevel.toInt(),
      recentReward: RecentExperienceReward.fromJson(
        Map<String, dynamic>.from(rawRecentReward),
      ),
    );
  }
}

class RecentExperienceReward {
  const RecentExperienceReward({
    required this.activity,
    required this.rewardExp,
    required this.createdAt,
  });

  final String activity;
  final int rewardExp;
  final DateTime createdAt;

  factory RecentExperienceReward.fromJson(Map<String, dynamic> json) {
    final activity = json['activity_type'];
    final rewardExp = json['reward_exp'];
    final createdAtRaw = json['created_at'];

    if (activity is! String ||
        activity.trim().isEmpty ||
        rewardExp is! num ||
        rewardExp <= 0 ||
        createdAtRaw is! String) {
      throw const FormatException('Malformed recent experience reward.');
    }

    final createdAt = DateTime.tryParse(createdAtRaw);
    if (createdAt == null) {
      throw const FormatException('Invalid recent reward timestamp.');
    }

    return RecentExperienceReward(
      activity: activity,
      rewardExp: rewardExp.toInt(),
      createdAt: createdAt,
    );
  }

  String relativeTimeLabel({DateTime? now}) {
    final difference = (now ?? DateTime.now()).difference(createdAt);
    if (difference.isNegative || difference.inSeconds < 60) {
      return 'Baru saja';
    }
    if (difference.inMinutes < 60) {
      return '${difference.inMinutes} menit yang lalu';
    }
    if (difference.inHours < 24) {
      return '${difference.inHours} jam yang lalu';
    }
    return '${difference.inDays} hari yang lalu';
  }

  String get indicatorLabel =>
      '+$rewardExp EXP · ${relativeTimeLabel()}';
}
