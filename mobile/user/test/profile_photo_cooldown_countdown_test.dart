import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/profile/presentation/models/profile_photo_cooldown.dart';
import 'package:user/features/profile/presentation/widgets/current_account_avatar.dart';

void main() {
  testWidgets(
    'cooldown countdown centers REMAINING beside 14 days and 00 hours',
    (tester) async {
      final serverNow = DateTime.utc(2026, 12, 17, 3, 0);
      final cooldown = ProfilePhotoCooldown(
        serverNow: serverNow,
        lastChangedAt: serverNow.subtract(const Duration(days: 1)),
        nextAvailableAt: serverNow.add(const Duration(days: 14)),
        canChange: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: FixbackTheme.light,
          home: Scaffold(
            body: Center(
              child: ProfilePhotoCooldownCountdown(cooldown: cooldown),
            ),
          ),
        ),
      );

      expect(find.text('REMAINING'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);
      expect(find.text('days'), findsOneWidget);
      expect(find.text(':'), findsOneWidget);
      expect(find.text('00'), findsOneWidget);
      expect(find.text('hours'), findsOneWidget);

      final rowRect = tester.getRect(
        find.byKey(
          const ValueKey('profile-photo-cooldown-countdown-row'),
        ),
      );
      final containerRect = tester.getRect(
        find.byKey(
          const ValueKey('profile-photo-cooldown-countdown'),
        ),
      );
      expect(rowRect.center.dx, closeTo(containerRect.center.dx, 0.5));
      expect(rowRect.center.dy, closeTo(containerRect.center.dy, 0.5));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
