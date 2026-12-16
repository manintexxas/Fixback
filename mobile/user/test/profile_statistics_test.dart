import 'package:flutter_test/flutter_test.dart';

import 'package:user/features/profile/presentation/models/profile_statistics.dart';

void main() {
  group('ProfileStatisticSnapshot Season trend', () {
    test('uses NEW when the Season baseline is zero and Actual is positive', () {
      const snapshot = ProfileStatisticSnapshot(
        displayCount: 50,
        seasonActual: 10,
        seasonBaseline: 0,
      );

      expect(snapshot.displayCount, 50);
      expect(snapshot.trend, ProfileStatisticTrend.newActivity);
      expect(snapshot.percentageChange, isNull);
      expect(snapshot.indicatorLabel, 'NEW +10');
    });

    test('calculates Season increase independently of cumulative count', () {
      const snapshot = ProfileStatisticSnapshot(
        displayCount: 120,
        seasonActual: 15,
        seasonBaseline: 10,
      );

      expect(snapshot.displayCount, 120);
      expect(snapshot.trend, ProfileStatisticTrend.up);
      expect(snapshot.percentageChange, 50);
      expect(snapshot.indicatorLabel, '50%');
    });

    test('reports neutral when Season Actual equals Baseline', () {
      const snapshot = ProfileStatisticSnapshot(
        displayCount: 31,
        seasonActual: 18,
        seasonBaseline: 18,
      );

      expect(snapshot.trend, ProfileStatisticTrend.neutral);
      expect(snapshot.percentageChange, 0);
      expect(snapshot.indicatorLabel, '0%');
    });

    test('reports a decrease against Season Baseline', () {
      const snapshot = ProfileStatisticSnapshot(
        displayCount: 90,
        seasonActual: 5,
        seasonBaseline: 10,
      );

      expect(snapshot.displayCount, 90);
      expect(snapshot.trend, ProfileStatisticTrend.down);
      expect(snapshot.percentageChange, -50);
      expect(snapshot.indicatorLabel, '50%');
    });

    test('reports -100 percent when Actual is zero and Baseline is positive', () {
      const snapshot = ProfileStatisticSnapshot(
        displayCount: 80,
        seasonActual: 0,
        seasonBaseline: 10,
      );

      expect(snapshot.trend, ProfileStatisticTrend.down);
      expect(snapshot.percentageChange, -100);
      expect(snapshot.indicatorLabel, '100%');
    });

    test('keeps unavailable data separate from neutral activity', () {
      const snapshot = ProfileStatisticSnapshot.unavailable();

      expect(snapshot.trend, ProfileStatisticTrend.unavailable);
      expect(snapshot.indicatorLabel, '—');
      expect(snapshot.percentageChange, isNull);
      expect(snapshot.displayCount, isNull);
    });

    test('uses neutral when Actual and Baseline are both zero', () {
      const snapshot = ProfileStatisticSnapshot(
        displayCount: 0,
        seasonActual: 0,
        seasonBaseline: 0,
      );

      expect(snapshot.trend, ProfileStatisticTrend.neutral);
      expect(snapshot.indicatorLabel, '0%');
    });

    test('parses independent cumulative and Season fields from the API', () {
      final snapshot = ProfileStatisticSnapshot.fromJson({
        'display_count': 320,
        'season_actual': 14,
        'season_baseline': 8.5,
      });

      expect(snapshot.displayCount, 320);
      expect(snapshot.seasonActual, 14);
      expect(snapshot.seasonBaseline, 8.5);
      expect(snapshot.percentageChange, 65);
    });

    test('allows a missing baseline when comparison is unavailable', () {
      final snapshot = ProfileStatisticSnapshot.fromJson({
        'display_count': 10,
        'season_actual': 0,
        'season_baseline': null,
      });

      expect(snapshot.displayCount, 10);
      expect(snapshot.trend, ProfileStatisticTrend.unavailable);
    });

    test('development baseline seed contains four stable display counts', () {
      const statistics = ProfileStatistics.baselinePreview();

      expect(statistics.posts.displayCount, 12);
      expect(statistics.contributions.displayCount, 8);
      expect(statistics.connections.displayCount, 17);
      expect(statistics.impact.displayCount, 31);
    });
  });
}
