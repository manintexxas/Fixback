/// Persistent Profile statistics. The main card count is cumulative while
/// the Season values are a separate, hidden comparison dataset.
enum ProfileStatisticTrend {
  unavailable,
  newActivity,
  up,
  neutral,
  down,
}

class ProfileStatisticSnapshot {
  const ProfileStatisticSnapshot({
    required this.displayCount,
    required this.seasonActual,
    required this.seasonBaseline,
  }) : assert(displayCount == null || displayCount >= 0),
       assert(seasonActual == null || seasonActual >= 0),
       assert(seasonBaseline == null || seasonBaseline >= 0);

  const ProfileStatisticSnapshot.unavailable()
    : displayCount = null,
      seasonActual = null,
      seasonBaseline = null;

  /// Lifetime/cumulative value rendered as the main card number.
  final int? displayCount;

  /// Activity accumulated in the current calendar Season.
  final int? seasonActual;

  /// Prorated baseline from the previous Season. Null means not comparable.
  final double? seasonBaseline;

  double? get changeCount {
    final actual = seasonActual;
    final baseline = seasonBaseline;
    if (actual == null || baseline == null) return null;
    return actual - baseline;
  }

  ProfileStatisticTrend get trend {
    final actual = seasonActual;
    final baseline = seasonBaseline;

    if (actual == null || baseline == null) {
      return ProfileStatisticTrend.unavailable;
    }

    if (baseline == 0) {
      return actual == 0
          ? ProfileStatisticTrend.neutral
          : ProfileStatisticTrend.newActivity;
    }

    if (actual > baseline) return ProfileStatisticTrend.up;
    if (actual < baseline) return ProfileStatisticTrend.down;
    return ProfileStatisticTrend.neutral;
  }

  int? get percentageChange {
    final actual = seasonActual;
    final baseline = seasonBaseline;
    if (actual == null || baseline == null || baseline == 0) return null;
    return (((actual - baseline) / baseline) * 100).round();
  }

  String get indicatorLabel {
    switch (trend) {
      case ProfileStatisticTrend.unavailable:
        return '—';
      case ProfileStatisticTrend.newActivity:
        return 'NEW +${changeCount?.round() ?? 0}';
      case ProfileStatisticTrend.up:
      case ProfileStatisticTrend.down:
        return '${percentageChange!.abs()}%';
      case ProfileStatisticTrend.neutral:
        return '0%';
    }
  }

  factory ProfileStatisticSnapshot.fromJson(Map<String, dynamic> json) {
    final displayCount = json['display_count'];
    final seasonActual = json['season_actual'];
    final seasonBaseline = json['season_baseline'];

    if (displayCount is! num ||
        seasonActual is! num ||
        (seasonBaseline != null && seasonBaseline is! num)) {
      throw const FormatException('Invalid Profile statistic snapshot.');
    }

    final parsedDisplay = displayCount.toInt();
    final parsedActual = seasonActual.toInt();
    final parsedBaseline = seasonBaseline == null
        ? null
        : (seasonBaseline as num).toDouble();

    if (parsedDisplay < 0 ||
        parsedActual < 0 ||
        (parsedBaseline != null && parsedBaseline < 0)) {
      throw const FormatException('Profile statistic values cannot be negative.');
    }

    return ProfileStatisticSnapshot(
      displayCount: parsedDisplay,
      seasonActual: parsedActual,
      seasonBaseline: parsedBaseline,
    );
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

  /// Development-only preview values inserted by cmd/dev into PostgreSQL.
  /// Production Profile data is always loaded from the authenticated API.
  const ProfileStatistics.baselinePreview()
    : posts = const ProfileStatisticSnapshot(
        displayCount: 12,
        seasonActual: 12,
        seasonBaseline: 10,
      ),
      contributions = const ProfileStatisticSnapshot(
        displayCount: 8,
        seasonActual: 8,
        seasonBaseline: 9,
      ),
      connections = const ProfileStatisticSnapshot(
        displayCount: 17,
        seasonActual: 17,
        seasonBaseline: 17,
      ),
      impact = const ProfileStatisticSnapshot(
        displayCount: 31,
        seasonActual: 31,
        seasonBaseline: 25,
      );

  final ProfileStatisticSnapshot posts;
  final ProfileStatisticSnapshot contributions;
  final ProfileStatisticSnapshot connections;
  final ProfileStatisticSnapshot impact;

  factory ProfileStatistics.fromJson(Map<String, dynamic> json) {
    ProfileStatisticSnapshot read(String key) {
      final value = json[key];
      if (value is! Map) {
        throw FormatException('Missing Profile statistic: $key');
      }
      return ProfileStatisticSnapshot.fromJson(
        Map<String, dynamic>.from(value),
      );
    }

    return ProfileStatistics(
      posts: read('posts'),
      contributions: read('contributions'),
      connections: read('connections'),
      impact: read('impact'),
    );
  }
}
