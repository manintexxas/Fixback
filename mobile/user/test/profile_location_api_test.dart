import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/features/profile/data/profile_location_api.dart';

const _cooldownJson = {
  'server_now': '2026-12-17T02:00:00Z',
  'last_changed_at': '2026-12-17T02:00:00Z',
  'next_available_at': '2026-12-31T02:00:00Z',
  'can_change': false,
};

void main() {
  test('updates only the manual display label through authenticated PATCH', () async {
    late http.Request capturedRequest;
    final apiClient = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'data': {
              'location_label': 'Bandung',
              'location_cooldown': _cooldownJson,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(apiClient.close);

    final api = ProfileLocationApi(
      apiClient: apiClient,
      accessTokenProvider: () async => 'test-access-token',
    );

    final result = await api.updateLocation('Bandung');

    expect(result.changed, isTrue);
    expect(result.locationLabel, 'Bandung');
    expect(result.cooldown.canChange, isFalse);
    expect(result.cooldown.nextAvailableAt, DateTime.utc(2026, 12, 31, 2));
    expect(capturedRequest.method, 'PATCH');
    expect(capturedRequest.url.path, '/v1/profile/location');
    expect(capturedRequest.headers['authorization'], 'Bearer test-access-token');

    final requestBody = jsonDecode(capturedRequest.body) as Map<String, dynamic>;
    expect(requestBody, {'location_label': 'Bandung'});
    expect(requestBody, isNot(contains('latitude')));
    expect(requestBody, isNot(contains('longitude')));
    expect(requestBody, isNot(contains('user_id')));
  });

  test('refreshes authoritative profile state after a cooldown rejection', () async {
    final methods = <String>[];
    final apiClient = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((request) async {
        methods.add(request.method);
        if (request.method == 'PATCH') {
          return http.Response(
            jsonEncode({'error': 'profile_location_cooldown_active'}),
            429,
            headers: {'content-type': 'application/json'},
          );
        }

        return http.Response(
          jsonEncode({
            'data': {
              'location_label': 'Jakarta Timur',
              'location_cooldown': _cooldownJson,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(apiClient.close);

    final api = ProfileLocationApi(
      apiClient: apiClient,
      accessTokenProvider: () async => 'test-access-token',
    );

    final result = await api.updateLocation('Bandung');

    expect(result.changed, isFalse);
    expect(result.locationLabel, 'Jakarta Timur');
    expect(result.cooldown.canChange, isFalse);
    expect(methods, ['PATCH', 'GET']);
  });

  test('requires an authenticated access token', () async {
    final apiClient = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((_) async {
        fail('The API request must not be sent without an access token.');
      }),
    );
    addTearDown(apiClient.close);

    final api = ProfileLocationApi(
      apiClient: apiClient,
      accessTokenProvider: () async => null,
    );

    await expectLater(
      api.updateLocation('Bandung'),
      throwsA(
        isA<Exception>().having(
          (error) => error.toString(),
          'description',
          contains('unauthorized'),
        ),
      ),
    );
  });
}
