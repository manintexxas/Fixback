import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/profile/presentation/pages/profile_page.dart';

void main() {
  testWidgets('Profile shows identity, location and compact trend cards', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: ProfilePage(
            username: '@endruw',
            locationLabel: 'Jakarta · Jakarta Timur',
            levelLabel: 'Level 3',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('endruw'), findsOneWidget);
    expect(find.text('@endruw'), findsNothing);
    expect(find.text('Jakarta · Jakarta Timur'), findsOneWidget);
    expect(find.text('Level 3'), findsOneWidget);
    expect(find.text('Post History'), findsOneWidget);

    final header = tester.widget<Container>(
      find.byKey(const ValueKey('profile-header')),
    );
    expect((header.decoration as BoxDecoration).border, isNotNull);

    final postsCard = find.byKey(const ValueKey('profile-stat-posts'));
    final contributionsCard = find.byKey(
      const ValueKey('profile-stat-contrib.'),
    );
    final connectionsCard = find.byKey(
      const ValueKey('profile-stat-connections'),
    );
    final impactCard = find.byKey(const ValueKey('profile-stat-impact'));

    expect(postsCard, findsOneWidget);
    expect(contributionsCard, findsOneWidget);
    expect(connectionsCard, findsOneWidget);
    expect(impactCard, findsOneWidget);

    final postsSize = tester.getSize(postsCard);
    expect(postsSize.width, lessThan(100));
    expect(postsSize.height, 108);

    final postsRect = tester.getRect(postsCard);
    final contributionsRect = tester.getRect(contributionsCard);
    expect(
      contributionsRect.left - postsRect.right,
      FixbackSizes.space2,
    );

    expect(find.text('20%'), findsOneWidget);
    expect(find.text('11%'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('24%'), findsOneWidget);
    expect(find.byIcon(Icons.trending_up_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.trending_down_rounded), findsOneWidget);
    expect(find.byIcon(Icons.trending_flat_rounded), findsOneWidget);
    expect(find.byIcon(Icons.groups_outlined), findsOneWidget);
  });

  testWidgets('Profile location defaults to Unset', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: ProfilePage(username: 'endruw'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unset'), findsOneWidget);
  });

  testWidgets('Profile empty composer opens the Home photo source menu', (
    tester,
  ) async {
    var createPostTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: ProfilePage(
            onCreatePostTap: () => createPostTapCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('profile-empty-post-history')),
      findsOneWidget,
    );
    expect(find.text('What do you want to share?'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-open-home-composer')), findsOneWidget);
    expect(find.text('Create Post'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('profile-open-home-composer')),
    );
    await tester.pump();

    expect(createPostTapCount, 1);
  });

  testWidgets('Profile Settings action invokes navigation callback', (
    tester,
  ) async {
    var settingsTapCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: ProfilePage(
            onSettingsTap: () => settingsTapCount++,
          ),
        ),
      ),
    );

    await tester.tap(
      find.byKey(const ValueKey('profile-settings-button')),
    );
    await tester.pump();

    expect(settingsTapCount, 1);
  });
}
