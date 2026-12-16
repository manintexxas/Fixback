/// Presentation-ready monthly activity statistics for a Profile metric.
///
/// [totalCount] is the lifetime total shown as the primary value.
/// [currentMonthCount] and [previousMonthCount] are activity counts for the
/// current and immediately preceding calendar months. The backend is
/// responsible for supplying values from the same metric definition.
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
    required this.currentMonthCount,
    required this.previousMonthCount,
  }) : assert(totalCount == null || totalCount >= 0),
       assert(currentMonthCount == null || currentMonthCount >= 0),
       assert(previousMonthCount == null || previousMonthCount >= 0);

  const ProfileStatisticSnapshot.unavailable()
    : totalCount = null,
      currentMonthCount = null,
      previousMonthCount = null;

  final int? totalCount;
  final int? currentMonthCount;
  final int? previousMonthCount;

  ProfileStatisticTrend get trend {
    final current = currentMonthCount;
    final previous = previousMonthCount;

    if (current == null || previous == null) {
      return ProfileStatisticTrend.unavailable;
    }

    if (previous == 0) {
      return current == 0
          ? ProfileStatisticTrend.neutral
          : ProfileStatisticTrend.newActivity;
    }

    if (current > previous) return ProfileStatisticTrend.up;
    if (current < previous) return ProfileStatisticTrend.down;
    return ProfileStatisticTrend.neutral;
  }

  /// Returns a signed whole-number percentage, or null when the baseline is
  /// zero or either monthly value is unavailable.
  int? get percentageChange {
    final current = currentMonthCount;
    final previous = previousMonthCount;

    if (current == null || previous == null || previous == 0) {
      return null;
    }

    return (((current - previous) / previous) * 100).round();
  }

  int? get changeCount {
    final current = currentMonthCount;
    final previous = previousMonthCount;
    if (current == null || previous == null) return null;
    return current - previous;
  }

  /// Compact card label. Direction is communicated by the arrow, so the
  /// percentage itself is shown as an absolute value.
  String get indicatorLabel {
    switch (trend) {
      case ProfileStatisticTrend.unavailable:
        return '—';
      case ProfileStatisticTrend.newActivity:
        return 'NEW +' + (currentMonthCount ?? 0).toString();
      case ProfileStatisticTrend.up:
      case ProfileStatisticTrend.down:
        return percentageChange!.abs().toString() + '%';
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

  final ProfileStatisticSnapshot posts;
  final ProfileStatisticSnapshot contributions;
  final ProfileStatisticSnapshot connections;
  final ProfileStatisticSnapshot impact;
}
