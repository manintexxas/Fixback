import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/features/profile/data/profile_photo_api.dart';

const _cooldownJson = {
  'server_now': '2026-12-17T02:00:00Z',
  'last_changed_at': '2026-12-17T02:00:00Z',
  'next_available_at': '2026-12-31T02:00:00Z',
  'can_change': false,
};

void main() {
  test('commits photo cooldown without sending a file or user ID', () async {
    late http.Request capturedRequest;
    final apiClient = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({'data': _cooldownJson}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(apiClient.close);

    final api = ProfilePhotoApi(
      apiClient: apiClient,
      accessTokenProvider: () async => 'test-access-token',
    );

    final result = await api.changePhoto();

    expect(result.changed, isTrue);
    expect(result.cooldown.canChange, isFalse);
    expect(result.cooldown.nextAvailableAt, DateTime.utc(2026, 12, 31, 2));
    expect(capturedRequest.method, 'POST');
    expect(capturedRequest.url.path, '/v1/profile/photo-change');
    expect(capturedRequest.headers['authorization'], 'Bearer test-access-token');
    expect(capturedRequest.body, '{}');
    expect(capturedRequest.body, isNot(contains('user_id')));
    expect(capturedRequest.body, isNot(contains('photo')));
  });

  test('refreshes current Profile state when the server rejects a cooldown', () async {
    var getCalled = false;
    final apiClient = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((request) async {
        if (request.method == 'POST') {
          return http.Response(
            jsonEncode({'error': 'profile_photo_cooldown_active'}),
            429,
            headers: {'content-type': 'application/json'},
          );
        }

        getCalled = true;
        return http.Response(
          jsonEncode({
            'data': {
              'photo_cooldown': _cooldownJson,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(apiClient.close);

    final api = ProfilePhotoApi(
      apiClient: apiClient,
      accessTokenProvider: () async => 'test-access-token',
    );

    final result = await api.changePhoto();

    expect(result.changed, isFalse);
    expect(result.cooldown.canChange, isFalse);
    expect(getCalled, isTrue);
  });
}