/// Monthly-baseline snapshots for the cumulative Profile statistics.
///
/// [totalCount] is the current lifetime total displayed on the card.
/// [baselineCount] is the lifetime total captured at the start of the current
/// calendar month. The backend rolls this baseline forward on the first day
/// of each month.
enum ProfileStatisticTrend {
  unavailable,
  newActivity,
  up,
  neutral,
  down,
}

class ProfileStatisticSnapshot {
  const ProfileStatisticSnapshot({
    required this.totalCount,
    required this.baselineCount,
  }) : assert(totalCount == null || totalCount >= 0),
       assert(baselineCount == null || baselineCount >= 0);

  const ProfileStatisticSnapshot.unavailable()
    : totalCount = null,
      baselineCount = null;

  final int? totalCount;
  final int? baselineCount;

  int? get changeCount {
    final total = totalCount;
    final baseline = baselineCount;
    if (total == null || baseline == null) return null;
    return total - baseline;
  }

  ProfileStatisticTrend get trend {
    final total = totalCount;
    final baseline = baselineCount;

    if (total == null || baseline == null) {
      return ProfileStatisticTrend.unavailable;
    }

    if (baseline == 0) {
      return total == 0
          ? ProfileStatisticTrend.neutral
          : ProfileStatisticTrend.newActivity;
    }

    if (total > baseline) return ProfileStatisticTrend.up;
    if (total < baseline) return ProfileStatisticTrend.down;
    return ProfileStatisticTrend.neutral;
  }

  /// Returns the signed percentage change from the month's cumulative
  /// baseline. A zero baseline has no mathematically valid percentage.
  int? get percentageChange {
    final total = totalCount;
    final baseline = baselineCount;

    if (total == null || baseline == null || baseline == 0) {
      return null;
    }

    return (((total - baseline) / baseline) * 100).round();
  }

  /// Compact card label. The arrow communicates direction.
  String get indicatorLabel {
    switch (trend) {
      case ProfileStatisticTrend.unavailable:
        return '—';
      case ProfileStatisticTrend.newActivity:
        return 'NEW +${changeCount ?? 0}';
      case ProfileStatisticTrend.up:
      case ProfileStatisticTrend.down:
        return '${percentageChange!.abs()}%';
      case ProfileStatisticTrend.neutral:
        return '0%';
    }
  }
}

class ProfileStatistics {
  const ProfileStatistics({
    required this.posts,
    required this.contributions,
    required this.connections,
    required this.impact,
  });

  const ProfileStatistics.unavailable()
    : posts = const ProfileStatisticSnapshot.unavailable(),
      contributions = const ProfileStatisticSnapshot.unavailable(),
      connections = const ProfileStatisticSnapshot.unavailable(),
      impact = const ProfileStatisticSnapshot.unavailable();

  /// Temporary preview values to make all trend states visible in the UI.
  ///
  /// Replace these with the authenticated Profile API response when available.
  const ProfileStatistics.preview()
    : posts = const ProfileStatisticSnapshot(
        totalCount: 12,
        baselineCount: 10,
      ),
      contributions = const ProfileStatisticSnapshot(
        totalCount: 8,
        baselineCount: 9,
      ),
      connections = const ProfileStatisticSnapshot(
        totalCount: 17,
        baselineCount: 20,
      ),
      impact = const ProfileStatisticSnapshot(
        totalCount: 31,
        baselineCount: 25,
      );

  final ProfileStatisticSnapshot posts;
  final ProfileStatisticSnapshot contributions;
  final ProfileStatisticSnapshot connections;
  final ProfileStatisticSnapshot impact;
}
