import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/floating_navigation_dock.dart';

void main() {
  testWidgets('navigation shadow follower glides to the selected destination', (
    tester,
  ) async {
    var selectedIndex = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return FloatingNavigationDock(
                selectedIndex: selectedIndex,
                onDestinationSelected: (index) {
                  setState(() => selectedIndex = index);
                },
              );
            },
          ),
        ),
      ),
    );

    const followerKey = ValueKey(
      'floating-navigation-gliding-follower',
    );
    final initialPosition = tester.getTopLeft(find.byKey(followerKey));

    await tester.tap(find.byTooltip('Activity'));
    await tester.pump(const Duration(milliseconds: 110));

    final movingPosition = tester.getTopLeft(find.byKey(followerKey));
    expect(movingPosition.dx, greaterThan(initialPosition.dx));

    await tester.pumpAndSettle();
    final settledPosition = tester.getTopLeft(find.byKey(followerKey));
    expect(settledPosition.dx, greaterThan(movingPosition.dx));
  });

  testWidgets('navigation follower respects reduced-motion settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const Scaffold(
            body: FloatingNavigationDock(
              selectedIndex: 2,
              onDestinationSelected: _ignoreSelection,
            ),
          ),
        ),
      ),
    );

    expect(
      find.byKey(
        const ValueKey('floating-navigation-gliding-follower'),
      ),
      findsOneWidget,
    );
  });
  testWidgets('unread dots are independently controlled for Activity and Message', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: FloatingNavigationDock(
            selectedIndex: 0,
            onDestinationSelected: _ignoreSelection,
            hasUnreadActivity: true,
            hasUnreadMessages: false,
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('floating-navigation-unread-activity')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('floating-navigation-unread-message')),
      findsNothing,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: const Scaffold(
          body: FloatingNavigationDock(
            selectedIndex: 0,
            onDestinationSelected: _ignoreSelection,
            hasUnreadActivity: false,
            hasUnreadMessages: true,
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('floating-navigation-unread-activity')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('floating-navigation-unread-message')),
      findsOneWidget,
    );
  });
}

void _ignoreSelection(int index) {}
