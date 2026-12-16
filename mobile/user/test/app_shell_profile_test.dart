import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/app_shell.dart';
import 'package:user/features/auth/data/auth_account.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

void main() {
  testWidgets('AppShell displays the authenticated account and DB statistics', (
    tester,
  ) async {
    const account = AuthAccount(
      userID: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      username: 'actual_member',
      statistics: ProfileStatistics(
        posts: ProfileStatisticSnapshot(
          displayCount: 120,
          seasonActual: 12,
          seasonBaseline: 10,
        ),
        contributions: ProfileStatisticSnapshot(
          displayCount: 35,
          seasonActual: 8,
          seasonBaseline: 9,
        ),
        connections: ProfileStatisticSnapshot(
          displayCount: 17,
          seasonActual: 2,
          seasonBaseline: 2,
        ),
        impact: ProfileStatisticSnapshot(
          displayCount: 90,
          seasonActual: 31,
          seasonBaseline: 25,
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: AppShell(
          onLogoutTap: () async => false,
          loadCurrentAccount: () async => account,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('actual_member'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('35'), findsOneWidget);
    expect(find.text('17'), findsOneWidget);
    expect(find.text('90'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('11%'), findsOneWidget);
    expect(find.text('24%'), findsOneWidget);
  });
}
