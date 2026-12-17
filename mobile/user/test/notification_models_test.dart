import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/activity/data/notification_models.dart';

void main() {
  test('parses inbox, social actor, payload, and unread state', () {
    final inbox = NotificationInbox.fromApiResponse({
      'data': {
        'unread_count': 1,
        'items': [
          {
            'id': 'notification-1',
            'event_type': 'POST_LIKED',
            'category': 'SOCIAL',
            'actor_user_id': 'actor-1',
            'actor_username': 'nadia',
            'resource_type': 'POST',
            'resource_id': 'post-1',
            'payload': {'post_title': 'Broken streetlight'},
            'created_at': '2026-12-17T08:00:00Z',
            'read_at': null,
          },
        ],
      },
    });

    expect(inbox.unreadCount, 1);
    expect(inbox.items, hasLength(1));
    expect(inbox.items.single.isUnread, isTrue);
    expect(inbox.items.single.actorUsername, 'nadia');
    expect(inbox.items.single.payload['post_title'], 'Broken streetlight');
  });

  test('parses read system notification', () {
    final notification = UserNotification.fromJson({
      'id': 'notification-2',
      'event_type': 'USERNAME_CHANGED',
      'category': 'SYSTEM',
      'actor_user_id': null,
      'actor_username': null,
      'resource_type': 'ACCOUNT',
      'resource_id': 'user-1',
      'payload': {'new_username': 'newname'},
      'created_at': '2026-12-17T08:00:00Z',
      'read_at': '2026-12-17T08:01:00Z',
    });

    expect(notification.isUnread, isFalse);
    expect(notification.category, 'SYSTEM');
  });

  test('rejects malformed inbox count and notification timestamps', () {
    expect(
      () => NotificationInbox.fromApiResponse({
        'data': {'unread_count': -1, 'items': []},
      }),
      throwsFormatException,
    );
    expect(
      () => UserNotification.fromJson({
        'id': 'x',
        'event_type': 'POST_LIKED',
        'category': 'SOCIAL',
        'payload': {},
        'created_at': 'not-a-date',
        'read_at': null,
      }),
      throwsFormatException,
    );
  });
}
