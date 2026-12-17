import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:user/core/network/api_client.dart';
import 'package:user/features/message/data/chat_api.dart';
import 'package:user/features/message/data/chat_models.dart';

class _Reply {
  const _Reply(this.statusCode, this.body);

  final int statusCode;
  final Map<String, dynamic> body;
}

class _QueueHttpClient extends http.BaseClient {
  _QueueHttpClient(this.replies);

  final List<_Reply> replies;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final reply = replies.removeAt(0);
    final body = reply.statusCode == 204 ? '' : jsonEncode(reply.body);
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(body)),
      reply.statusCode,
      headers: reply.statusCode == 204
          ? const {}
          : const {'content-type': 'application/json'},
    );
  }
}

void main() {
  ChatApi createApi(_QueueHttpClient client) {
    return ChatApi(
      apiClient: ApiClient(
        baseUri: Uri.parse('https://api.fixback.test/'),
        client: client,
      ),
      accessTokenProvider: () async => 'access-token',
    );
  }

  test('parses disconnected conversation without losing its UUID identity', () {
    final conversation = ChatConversation.fromJson({
      'id': 'conversation-1',
      'other_participant': {
        'user_id': 'recipient-uuid',
        'username': 'nadia',
      },
      'last_message': {
        'sender_id': 'sender-uuid',
        'body': 'Existing history',
        'sequence': 4,
        'created_at': '2026-12-17T08:00:00Z',
      },
      'unread_count': 0,
      'created_at': '2026-12-17T07:00:00Z',
      'activity_at': '2026-12-17T08:00:00Z',
      'is_connected': false,
    });

    expect(conversation.id, 'conversation-1');
    expect(conversation.otherParticipant.userId, 'recipient-uuid');
    expect(conversation.isConnected, isFalse);
    expect(conversation.lastMessage?.body, 'Existing history');
  });

  test('searches Connect candidates using authenticated API', () async {
    final client = _QueueHttpClient([
      _Reply(200, {
        'data': [
          {'user_id': 'candidate-uuid', 'username': 'nadia'},
        ],
      }),
    ]);
    final api = createApi(client);

    final candidates = await api.findConnectionRecipients('na');

    expect(candidates.single.userId, 'candidate-uuid');
    expect(candidates.single.username, 'nadia');
    expect(client.requests.single.method, 'GET');
    expect(client.requests.single.url.path, '/v1/connections/recipients');
    expect(client.requests.single.url.queryParameters['q'], 'na');
    expect(
      client.requests.single.headers['Authorization'],
      'Bearer access-token',
    );
  });

  test('creates Connect requests and accepts them using authenticated routes', () async {
    final connection = {
      'id': 'connection-1',
      'participant_low_id': 'actor-uuid',
      'participant_high_id': 'recipient-uuid',
      'requested_by_user_id': 'actor-uuid',
      'status': 'PENDING',
      'requested_at': '2026-12-17T08:00:00Z',
      'accepted_at': null,
    };
    final accepted = {
      ...connection,
      'status': 'CONNECTED',
      'accepted_at': '2026-12-17T08:01:00Z',
    };
    final client = _QueueHttpClient([
      _Reply(201, {'data': connection}),
      _Reply(200, {'data': accepted}),
    ]);
    final api = createApi(client);

    final requested = await api.requestConnection('recipient-uuid');
    final result = await api.acceptConnection('connection-1');

    expect(requested.status, 'PENDING');
    expect(result.status, 'CONNECTED');
    expect(client.requests[0].method, 'POST');
    expect(client.requests[0].url.path, '/v1/connections/requests');
    expect(
      jsonDecode((client.requests[0] as http.Request).body),
      {'recipient_id': 'recipient-uuid'},
    );
    expect(client.requests[1].url.path, '/v1/connections/connection-1/accept');
    expect(
      client.requests.every(
        (request) => request.headers['Authorization'] == 'Bearer access-token',
      ),
      isTrue,
    );
  });

  test('declines and disconnects through authenticated routes', () async {
    final client = _QueueHttpClient([
      _Reply(204, const {}),
      _Reply(204, const {}),
    ]);
    final api = createApi(client);

    await api.declineConnection('connection-1');
    await api.disconnectConnection('connection-1');

    expect(client.requests[0].method, 'POST');
    expect(client.requests[0].url.path, '/v1/connections/connection-1/decline');
    expect(client.requests[1].method, 'DELETE');
    expect(client.requests[1].url.path, '/v1/connections/connection-1');
  });

  test('does not send a request when authentication is missing', () async {
    final client = _QueueHttpClient([]);
    final api = ChatApi(
      apiClient: ApiClient(
        baseUri: Uri.parse('https://api.fixback.test/'),
        client: client,
      ),
      accessTokenProvider: () async => null,
    );

    await expectLater(
      api.findConnectionRecipients('na'),
      throwsA(isA<Exception>()),
    );
    expect(client.requests, isEmpty);
  });
}
