import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/features/profile/data/account_settings_api.dart';

void main() {
  test('changes username through authenticated account endpoint', () async {
    late http.Request request;
    final client = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((incoming) async {
        request = incoming;
        return http.Response(
          jsonEncode({
            'data': {
              'username': 'newname',
              'server_now': '2026-12-17T00:00:00Z',
              'next_available_at': '2026-12-31T00:00:00Z',
              'can_change': false,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.close);

    final api = AccountSettingsApi(
      apiClient: client,
      accessTokenProvider: () async => 'access-token',
    );

    await api.changeUsername('newname');

    expect(request.method, 'PATCH');
    expect(request.url.path, '/v1/account/username');
    expect(request.headers['authorization'], 'Bearer access-token');
    expect(jsonDecode(request.body), {'username': 'newname'});
  });

  test('changes password using a current value and new value', () async {
    late http.Request request;
    final client = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((incoming) async {
        request = incoming;
        return http.Response(
          jsonEncode({'data': {'updated': true}}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.close);

    final api = AccountSettingsApi(
      apiClient: client,
      accessTokenProvider: () async => 'access-token',
    );

    await api.changePassword(
      currentPassword: 'current-value',
      newPassword: 'new-value',
    );

    expect(request.method, 'PATCH');
    expect(request.url.path, '/v1/account/password');
    expect(request.headers['authorization'], 'Bearer access-token');
    expect(jsonDecode(request.body), {
      'current_password': 'current-value',
      'new_password': 'new-value',
    });
  });

  test('does not make a request without an access token', () async {
    final client = ApiClient(
      baseUri: Uri.parse('https://api.example.test/'),
      client: MockClient((_) async {
        fail('The API must not be called without an access token.');
      }),
    );
    addTearDown(client.close);

    final api = AccountSettingsApi(
      apiClient: client,
      accessTokenProvider: () async => null,
    );

    await expectLater(
      api.changeUsername('newname'),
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
