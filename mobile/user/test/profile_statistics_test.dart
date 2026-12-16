import 'package:flutter_test/flutter_test.dart';

import 'package:user/features/profile/presentation/models/profile_statistics.dart';

void main() {
  group('ProfileStatisticSnapshot monthly trend', () {
    test('uses NEW when the previous-month baseline is zero', () {
      const snapshot = ProfileStatisticSnapshot(
        totalCount: 10,
        currentMonthCount: 10,
        previousMonthCount: 0,
      );

      expect(snapshot.trend, ProfileStatisticTrend.newActivity);
      expect(snapshot.percentageChange, isNull);
      expect(snapshot.indicatorLabel, 'NEW +10');
    });

    test('reports an increase against the previous-month baseline', () {
      const snapshot = ProfileStatisticSnapshot(
        totalCount: 25,
        currentMonthCount: 15,
        previousMonthCount: 10,
      );

      expect(snapshot.trend, ProfileStatisticTrend.up);
      expect(snapshot.percentageChange, 50);
      expect(snapshot.indicatorLabel, '50%');
    });

    test('reports neutral when both months have equal activity', () {
      const snapshot = ProfileStatisticSnapshot(
        totalCount: 40,
        currentMonthCount: 8,
        previousMonthCount: 8,
      );

      expect(snapshot.trend, ProfileStatisticTrend.neutral);
      expect(snapshot.percentageChange, 0);
      expect(snapshot.indicatorLabel, '0%');
    });

    test('reports a decrease against the previous-month baseline', () {
      const snapshot = ProfileStatisticSnapshot(
        totalCount: 40,
        currentMonthCount: 5,
        previousMonthCount: 10,
      );

      expect(snapshot.trend, ProfileStatisticTrend.down);
      expect(snapshot.percentageChange, -50);
      expect(snapshot.indicatorLabel, '50%');
    });

    test('reports zero activity as a full decrease when baseline is nonzero', () {
      const snapshot = ProfileStatisticSnapshot(
        totalCount: 50,
        currentMonthCount: 0,
        previousMonthCount: 10,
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
    });

    test('uses neutral when both the new month and baseline are zero', () {
      const snapshot = ProfileStatisticSnapshot(
        totalCount: 0,
        currentMonthCount: 0,
        previousMonthCount: 0,
      );

      expect(snapshot.trend, ProfileStatisticTrend.neutral);
      expect(snapshot.indicatorLabel, '0%');
    });
  });
}
