import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/config/api_config.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/features/location/data/datasource/location_api_data_source.dart';
import 'package:user/features/location/data/repositories/location_repositories_impl.dart';
import 'package:user/features/location/domain/model/location_model.dart';
import 'package:user/features/location/domain/repositories/location_repositories.dart';

void main() {
  late LocationRepository repository;
  late ApiClient apiClient;

  setUp(() {
    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/v1/location-codes/resolve') {
        return http.Response(
          jsonEncode({
            'code_id': 'code-1',
            'access_point_id': 'access-point-1',
            'access_point_name': 'Main Entrance',
            'access_type': 'QR',
            'location_id': 'location-1',
            'location_name': 'FIXBACK Location',
            'location_type': 'ZONE',
          }),
          200,
        );
      }

      if (request.url.path.endsWith('/presence/evaluate')) {
        return http.Response(
          jsonEncode({
            'location_id': 'location-1',
            'presence': 'ACTIVE',
            'verified_at': '2026-12-07T10:00:00Z',
            'expires_at': '2026-12-07T10:05:00Z',
          }),
          200,
        );
      }

      if (request.url.path.endsWith('/presence')) {
        return http.Response(
          jsonEncode({'location_id': 'location-1', 'presence': 'INACTIVE'}),
          200,
        );
      }

      return http.Response('{"error":{"message":"resource not found"}}', 404);
    });

    apiClient = ApiClient(
      config: const ApiConfig(baseUrl: 'http://localhost:8080'),
      client: mockClient,
    );

    final dataSource = LocationApiDataSource(apiClient);
    repository = LocationRepositoryImpl(dataSource);
  });

  group('LocationRepository', () {
    test('resolves a location code', () async {
      final result = await repository.resolveCode('FIXBACK-CODE');

      expect(result.locationId, 'location-1');
      expect(result.locationName, 'FIXBACK Location');
      expect(result.accessPointName, 'Main Entrance');
    });

    test('evaluates presence using GPS observation', () async {
      final observation = LocationObservation(
        latitude: -6.2,
        longitude: 106.8,
        accuracyMeters: 5,
        observedAt: DateTime.utc(2026, 12, 7, 10),
      );

      final result = await repository.evaluatePresence(
        'location-1',
        observation,
      );

      expect(result.locationId, 'location-1');
      expect(result.status, LocationPresenceStatus.active);
      expect(result.isActive, isTrue);
      expect(result.expiresAt, DateTime.utc(2026, 12, 7, 10, 5));
    });

    test('gets inactive presence', () async {
      final result = await repository.getPresence('location-1');

      expect(result.locationId, 'location-1');
      expect(result.status, LocationPresenceStatus.inactive);
      expect(result.isActive, isFalse);
      expect(result.verifiedAt, isNull);
      expect(result.expiresAt, isNull);
    });
  });

  tearDown(() {
    apiClient.close();
  });
}
