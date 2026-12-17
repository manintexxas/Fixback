import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/posts/data/posts_api.dart';

void main() {
  final sample = <String, dynamic>{
    'id': '1f7301a3-1a8b-4b3c-b1c4-f61f8d8e2b90',
    'username': 'endruw',
    'title_display': 'Damaged road surface',
    'desc_display': 'A damaged section of road is visible.',
    'civic_category': 'ROAD_DAMAGE',
    'report_status': 'CYCLE',
    'published_at': '2026-12-17T08:00:00Z',
    'media_url': '/v1/posts/1f7301a3-1a8b-4b3c-b1c4-f61f8d8e2b90/media',
    'location': {
      'latitude': -6.2,
      'longitude': 106.8,
      'label': 'Jalan Sudirman',
    },
  };

  test('PostLocation validates and serializes an explicit pin', () {
    const location = PostLocation(
      latitude: -6.2,
      longitude: 106.8,
      label: ' Jalan Sudirman ',
    );

    expect(location.isValid, isTrue);
    expect(location.toMultipartFields(), {
      'latitude': '-6.2',
      'longitude': '106.8',
      'location_label': 'Jalan Sudirman',
    });
    expect(location.copyWith(label: 'Central Jakarta').label, 'Central Jakarta');
  });

  test('MapReportPost parses the real Posts map response contract', () {
    final post = MapReportPost.fromJson(sample);

    expect(post.id, sample['id']);
    expect(post.username, 'endruw');
    expect(post.reportStatus, 'CYCLE');
    expect(post.location.latitude, -6.2);
    expect(post.location.longitude, 106.8);
    expect(post.location.label, 'Jalan Sudirman');
    expect(post.mediaUrl, contains('/v1/posts/'));
  });

  test('loadMapPosts sends authenticated bounds and status filters', () async {
    http.Request? capturedRequest;
    final client = MockClient((request) async {
      capturedRequest = request;
      return http.Response(
        jsonEncode({'data': [sample], 'meta': {'count': 1}}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://127.0.0.1:8080/'),
      client: client,
    );
    addTearDown(apiClient.close);
    final api = PostsApi(
      apiClient: apiClient,
      accessTokenProvider: () async => 'access-token',
    );

    final posts = await api.loadMapPosts(
      west: 106.7,
      south: -6.3,
      east: 106.9,
      north: -6.1,
      status: 'cycle',
      limit: 80,
    );

    expect(posts, hasLength(1));
    expect(capturedRequest?.url.path, '/v1/posts/map');
    expect(capturedRequest?.url.queryParameters, {
      'west': '106.7',
      'south': '-6.3',
      'east': '106.9',
      'north': '-6.1',
      'limit': '80',
      'status': 'CYCLE',
    });
    expect(capturedRequest?.headers['authorization'], 'Bearer access-token');
  });

  test('loadMapPosts omits status when all statuses are requested', () async {
    http.Request? capturedRequest;
    final client = MockClient((request) async {
      capturedRequest = request;
      return http.Response(jsonEncode({'data': []}), 200);
    });
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://127.0.0.1:8080/'),
      client: client,
    );
    addTearDown(apiClient.close);
    final api = PostsApi(
      apiClient: apiClient,
      accessTokenProvider: () async => 'token',
    );

    await api.loadMapPosts(
      west: 106.7,
      south: -6.3,
      east: 106.9,
      north: -6.1,
    );

    expect(capturedRequest?.url.queryParameters.containsKey('status'), isFalse);
  });

  test('loadMapPosts rejects invalid bounds before any request', () async {
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount++;
      return http.Response(jsonEncode({'data': []}), 200);
    });
    final apiClient = ApiClient(
      baseUri: Uri.parse('http://127.0.0.1:8080/'),
      client: client,
    );
    addTearDown(apiClient.close);
    final api = PostsApi(
      apiClient: apiClient,
      accessTokenProvider: () async => 'token',
    );

    await expectLater(
      api.loadMapPosts(
        west: 106.9,
        south: -6.3,
        east: 106.7,
        north: -6.1,
      ),
      throwsA(isA<ApiException>()),
    );
    expect(requestCount, 0);
  });
}
