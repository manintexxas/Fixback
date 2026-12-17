import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:user/core/network/api_client.dart';
import 'package:user/features/activity/data/notification_api.dart';

class _Reply {
  const _Reply(this.body, {this.statusCode = 200});

  final Map<String, dynamic> body;
  final int statusCode;
}

class _QueueHttpClient extends http.BaseClient {
  _QueueHttpClient(this.replies);

  final List<_Reply> replies;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final reply = replies.removeAt(0);
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(reply.body))),
      reply.statusCode,
      headers: const {'content-type': 'application/json'},
    );
  }
}

void main() {
  test('loads the authenticated unified inbox', () async {
    final client = _QueueHttpClient([
      const _Reply({
        'data': {
          'unread_count': 1,
          'items': [
            {
              'id': 'notification-1',
              'event_type': 'PROFILE_LOCATION_UPDATED',
              'category': 'SYSTEM',
              'actor_user_id': null,
              'actor_username': null,
              'resource_type': 'PROFILE',
              'resource_id': 'user-1',
              'payload': {'location_label': 'Jakarta'},
              'created_at': '2026-12-17T08:00:00Z',
              'read_at': null,
            },
          ],
        },
      }),
    ]);
    final api = NotificationApi(
      apiClient: ApiClient(
        baseUri: Uri.parse('https://api.fixback.test/'),
        client: client,
      ),
      accessTokenProvider: () async => 'access-token',
    );

    final inbox = await api.loadInbox(limit: 10);

    expect(inbox.unreadCount, 1);
    expect(inbox.items.single.eventType, 'PROFILE_LOCATION_UPDATED');
    expect(client.requests.single.method, 'GET');
    expect(client.requests.single.url.path, '/v1/notifications');
    expect(client.requests.single.url.queryParameters['limit'], '10');
    expect(client.requests.single.headers['Authorization'], 'Bearer access-token');
  });

  test('marks one notification and all notifications as read', () async {
    final client = _QueueHttpClient([
      const _Reply({'data': {'read': true}}),
      const _Reply({'data': {'updated': 3}}),
    ]);
    final api = NotificationApi(
      apiClient: ApiClient(
        baseUri: Uri.parse('https://api.fixback.test/'),
        client: client,
      ),
      accessTokenProvider: () async => 'access-token',
    );

    await api.markRead('notification-1');
    final updated = await api.markAllRead();

    expect(updated, 3);
    expect(client.requests[0].method, 'PATCH');
    expect(client.requests[0].url.path, '/v1/notifications/notification-1/read');
    expect(client.requests[1].method, 'PATCH');
    expect(client.requests[1].url.path, '/v1/notifications/read-all');
    expect(client.requests.every(
      (request) => request.headers['Authorization'] == 'Bearer access-token',
    ), isTrue);
  });

  test('rejects missing authentication before network access', () async {
    final client = _QueueHttpClient([]);
    final api = NotificationApi(
      apiClient: ApiClient(
        baseUri: Uri.parse('https://api.fixback.test/'),
        client: client,
      ),
      accessTokenProvider: () async => null,
    );

    await expectLater(api.loadInbox(), throwsA(isA<Exception>()));
    expect(client.requests, isEmpty);
  });
}
