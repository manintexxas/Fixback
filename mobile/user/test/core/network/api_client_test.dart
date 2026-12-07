import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/config/api_config.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/core/network/api_exception.dart';

void main() {
  group('ApiClient', () {
    test('GET sends request to configured API endpoint', () async {
      late Uri requestedUri;

      final mockClient = MockClient((request) async {
        requestedUri = request.url;

        return http.Response(
          '{"status":"ready"}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final apiClient = ApiClient(
        config: const ApiConfig(baseUrl: 'http://localhost:8080'),
        client: mockClient,
      );

      final response = await apiClient.get('api/v1/status');

      expect(requestedUri.toString(), 'http://localhost:8080/api/v1/status');
      expect(response['status'], 'ready');
    });

    test('POST sends JSON request body', () async {
      late Map<String, dynamic> requestBody;

      final mockClient = MockClient((request) async {
        requestBody = {'code': request.body};

        return http.Response('{"location_id":"location-1"}', 200);
      });

      final apiClient = ApiClient(
        config: const ApiConfig(baseUrl: 'http://localhost:8080'),
        client: mockClient,
      );

      final response = await apiClient.post(
        'api/v1/location-codes/resolve',
        body: {'code': 'ABC123'},
      );

      expect(requestBody['code'], '{"code":"ABC123"}');
      expect(response['location_id'], 'location-1');
    });

    test('non-success response becomes ApiException', () async {
      final mockClient = MockClient((request) async {
        return http.Response('{"error":{"message":"resource not found"}}', 404);
      });

      final apiClient = ApiClient(
        config: const ApiConfig(baseUrl: 'http://localhost:8080'),
        client: mockClient,
      );

      expect(
        () => apiClient.get('api/v1/locations/missing'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'statusCode', 404)
              .having(
                (error) => error.message,
                'message',
                'resource not found',
              ),
        ),
      );
    });

    test('invalid JSON response becomes invalidResponse error', () async {
      final mockClient = MockClient((request) async {
        return http.Response('<html>Bad Gateway</html>', 200);
      });

      final apiClient = ApiClient(
        config: const ApiConfig(baseUrl: 'http://localhost:8080'),
        client: mockClient,
      );

      expect(
        () => apiClient.get('api/v1/status'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.type,
            'type',
            ApiFailureType.invalidResponse,
          ),
        ),
      );
    });

    test('invalid base URL is rejected', () {
      final config = ApiConfig(baseUrl: 'ftp://localhost:8080');

      expect(() => config.baseUri, throwsArgumentError);
    });
  });
}
