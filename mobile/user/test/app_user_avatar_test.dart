import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_user_avatar.dart';

void main() {
  testWidgets('AppUserAvatar uses a rounded square at its requested size', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: Center(
            child: AppUserAvatar(
              size: 48,
              child: Text('AB'),
            ),
          ),
        ),
      ),
    );

    final avatarFinder = find.byType(AppUserAvatar);
    final avatarContainer = tester.widget<Container>(
      find.descendant(
        of: avatarFinder,
        matching: find.byType(Container),
      ),
    );
    final decoration = avatarContainer.decoration as BoxDecoration;

    expect(
      tester.getSize(avatarFinder),
      const Size(48, 48),
    );
    expect(
      decoration.borderRadius,
      BorderRadius.circular(FixbackSizes.radiusMedium),
    );
  });
}
