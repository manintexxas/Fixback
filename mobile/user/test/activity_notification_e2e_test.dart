import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/activity/data/notification_models.dart';
import 'package:user/features/activity/presentation/pages/activity_page.dart';

void main() {
  UserNotification notification({
    required String id,
    required String eventType,
    required String category,
    String? actorUsername,
    Map<String, dynamic> payload = const {},
    bool unread = true,
  }) {
    return UserNotification(
      id: id,
      eventType: eventType,
      category: category,
      actorUserId: actorUsername == null ? null : 'actor-id',
      actorUsername: actorUsername,
      resourceType: null,
      resourceId: null,
      payload: payload,
      createdAt: DateTime.now().toUtc(),
      readAt: unread ? null : DateTime.now().toUtc(),
    );
  }

  test('maps a social post notification to Posts with actor identity', () {
    final result = ActivityNotification.fromRecord(notification(
      id: 'like-1',
      eventType: 'POST_LIKED',
      category: 'SOCIAL',
      actorUsername: 'nadia',
      payload: {'post_title': 'Broken streetlight'},
    ));

    expect(result.kind, ActivityKind.postLike);
    expect(result.username, 'nadia');
    expect(result.initials, 'N');
    expect(result.isPostUpdate, isTrue);
    expect(result.isUnread, isTrue);
    expect(result.contextText, 'Broken streetlight');
  });


  test('maps a received Chat message to an Action with conversation routing', () {
    final source = notification(
      id: 'message-1',
      eventType: 'MESSAGE_RECEIVED',
      category: 'SOCIAL',
      actorUsername: 'nadia',
    );
    final record = UserNotification(
      id: source.id,
      eventType: source.eventType,
      category: source.category,
      actorUserId: source.actorUserId,
      actorUsername: source.actorUsername,
      resourceType: 'CHAT_CONVERSATION',
      resourceId: 'conversation-1',
      payload: const {'message_sequence': 1},
      createdAt: source.createdAt,
      readAt: null,
    );

    final result = ActivityNotification.fromRecord(record);

    expect(result.kind, ActivityKind.messageReceived);
    expect(result.kind.isSystemEvent, isFalse);
    expect(result.isPostUpdate, isFalse);
    expect(result.username, 'nadia');
    expect(result.kind.actionText, ' sent you a message.');
    expect(result.resourceType, 'CHAT_CONVERSATION');
    expect(result.resourceId, 'conversation-1');
  });

  test('maps a username cooldown reminder as a system Action', () {
    final result = ActivityNotification.fromRecord(notification(
      id: 'cooldown-1',
      eventType: 'USERNAME_CHANGE_AVAILABLE',
      category: 'SYSTEM',
    ));

    expect(result.kind, ActivityKind.usernameChangeAvailable);
    expect(result.kind.isSystemEvent, isTrue);
    expect(result.isPostUpdate, isFalse);
    expect(result.contextText, 'Masa tunggu 14 hari telah selesai.');
  });

  testWidgets('Activity reads server notifications and persists read state', (
    tester,
  ) async {
    String? markedReadID;
    bool? unreadState;
    final record = ActivityNotification.fromRecord(notification(
      id: 'username-1',
      eventType: 'USERNAME_CHANGED',
      category: 'SYSTEM',
      payload: {'new_username': 'endruw'},
    ));

    await tester.pumpWidget(
      MaterialApp(
        theme: FixbackTheme.light,
        home: Scaffold(
          body: ActivityPage(
            notifications: [record],
            unreadCount: 1,
            onMarkRead: (id) async => markedReadID = id,
            onUnreadChanged: (value) => unreadState = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your username was changed successfully.'), findsOneWidget);
    expect(find.text('Username baru: @endruw'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-notification-username-1')));
    await tester.pumpAndSettle();

    expect(markedReadID, 'username-1');
    expect(unreadState, isFalse);
    expect(find.text('0'), findsNothing);
  });
}
