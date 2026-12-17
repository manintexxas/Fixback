import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/features/activity/presentation/pages/activity_page.dart';
import 'test_support/activity_fixtures.dart';

void main() {
  Future<void> pumpActivityPage(
    WidgetTester tester, {
    ActivityPage page = const ActivityPage(notifications: activityTestNotifications),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(body: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Activity keeps its header and notification field fixed', (
    tester,
  ) async {
    await pumpActivityPage(tester);

    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('activity-header'))).height,
      AppMenuHeader.height,
    );
    expect(find.byKey(const ValueKey('activity-filter-field')), findsOneWidget);

    final header = tester.widget<Container>(
      find.byKey(const ValueKey('activity-header')),
    );
    final headerDecoration = header.decoration as BoxDecoration;
    expect(headerDecoration.border, isNotNull);

    final scrollbar = tester.widget<Scrollbar>(find.byType(Scrollbar));
    final notificationList = tester.widget<ListView>(
      find.byKey(const ValueKey('activity-notification-list')),
    );
    expect(scrollbar.controller, isNotNull);
    expect(scrollbar.controller, same(notificationList.controller));
    expect(scrollbar.controller!.hasClients, isTrue);

    expect(
      tester.getSize(
        find.byKey(
          const ValueKey('activity-accept-connection-request-01'),
        ),
      ),
      const Size(88, 36),
    );
    expect(
      find.byKey(const ValueKey('activity-notification-scroll-field')),
      findsOneWidget,
    );

    final headerPosition = tester.getTopLeft(
      find.byKey(const ValueKey('activity-header')),
    );
    final fieldSize = tester.getSize(
      find.byKey(const ValueKey('activity-notification-scroll-field')),
    );

    await tester.drag(
      find.byKey(const ValueKey('activity-notification-list')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.byKey(const ValueKey('activity-header'))),
      headerPosition,
    );
    expect(
      tester.getSize(
        find.byKey(const ValueKey('activity-notification-scroll-field')),
      ),
      fieldSize,
    );
  });

  testWidgets('segmented filter switches between Actions and Posts', (
    tester,
  ) async {
    await pumpActivityPage(tester);

    await tester.tap(find.byKey(const ValueKey('activity-filter-posts')));
    await tester.pumpAndSettle();

    expect(find.text('Your post was uploaded successfully.'), findsOneWidget);
    expect(find.text("Your post couldn't be uploaded."), findsOneWidget);
    expect(
      find.byKey(const ValueKey('activity-accept-connection-request-01')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('activity-filter-actions')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-accept-connection-request-01')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('activity-notification-connection-accepted-01')),
      findsOneWidget,
    );
  });

  testWidgets('connection request actions update only after success', (
    tester,
  ) async {
    var acceptedRequests = 0;

    await pumpActivityPage(
      tester,
      page: ActivityPage(
        onAcceptConnection: (notification) async {
          acceptedRequests += 1;
          return true;
        },
      ),
    );

    final acceptButton = find.byKey(
      const ValueKey('activity-accept-connection-request-01'),
    );
    await tester.ensureVisible(acceptButton);
    await tester.tap(acceptButton);
    await tester.pumpAndSettle();

    expect(acceptedRequests, 1);
    expect(find.text('Accepted'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('activity-accept-connection-request-01')),
      findsNothing,
    );
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('unread callback updates after the notifications are opened', (
    tester,
  ) async {
    bool? latestUnreadState;
    await pumpActivityPage(
      tester,
      page: ActivityPage(
        onUnreadChanged: (hasUnread) => latestUnreadState = hasUnread,
      ),
    );

    const unreadIds = [
      'connection-accepted-01',
      'post-like-01',
      'post-comment-01',
      'connection-request-01',
      'post-upload-failed-01',
    ];

    for (final id in unreadIds) {
      final row = find.byKey(ValueKey('activity-notification-$id'));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    expect(latestUnreadState, isFalse);
  });

  testWidgets('failed connection action keeps both action buttons available', (
    tester,
  ) async {
    await pumpActivityPage(
      tester,
      page: ActivityPage(
        onDeclineConnection: (notification) async => false,
      ),
    );

    final declineButton = find.byKey(
      const ValueKey('activity-decline-connection-request-01'),
    );
    await tester.ensureVisible(declineButton);
    await tester.tap(declineButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('activity-accept-connection-request-01')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('activity-decline-connection-request-01')),
      findsOneWidget,
    );
    expect(
      find.text('Unable to update the connection request. Try again.'),
      findsOneWidget,
    );
  });
}
