import 'dart:math';
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class PostLocation {
  const PostLocation({
    required this.latitude,
    required this.longitude,
    this.label = '',
  });

  final double latitude;
  final double longitude;
  final String label;

  bool get isValid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180 &&
      label.trim().runes.length <= 160;

  factory PostLocation.fromJson(Map<String, dynamic> json) {
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    final label = json['label'];
    if (latitude is! num ||
        longitude is! num ||
        (label != null && label is! String)) {
      throw const ApiException(code: 'invalid_server_response');
    }
    final location = PostLocation(
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      label: label as String? ?? '',
    );
    if (!location.isValid) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return location;
  }

  Map<String, String> toMultipartFields() {
    if (!isValid) throw const ApiException(code: 'invalid_location');
    return <String, String>{
      'latitude': latitude.toString(),
      'longitude': longitude.toString(),
      if (label.trim().isNotEmpty) 'location_label': label.trim(),
    };
  }

  PostLocation copyWith({String? label}) {
    return PostLocation(
      latitude: latitude,
      longitude: longitude,
      label: label ?? this.label,
    );
  }
}

class AnalyzedPostDraft {
  const AnalyzedPostDraft({
    required this.id,
    required this.titleDisplay,
    required this.descDisplay,
    required this.civicCategory,
    required this.mediaUrl,
    this.location,
  });

  final String id;
  final String titleDisplay;
  final String descDisplay;
  final String civicCategory;
  final String mediaUrl;
  final PostLocation? location;

  factory AnalyzedPostDraft.fromJson(Map<String, dynamic> json) {
    final locationRaw = json['location'];
    return AnalyzedPostDraft(
      id: _requiredString(json, 'id'),
      titleDisplay: _requiredString(json, 'title_display'),
      descDisplay: _requiredString(json, 'desc_display'),
      civicCategory: _requiredString(json, 'civic_category'),
      mediaUrl: _optionalString(json, 'media_url'),
      location: locationRaw is Map
          ? PostLocation.fromJson(Map<String, dynamic>.from(locationRaw))
          : null,
    );
  }
}

class PostAnalysisResult {
  const PostAnalysisResult({
    required this.status,
    required this.issueEligible,
    required this.persisted,
    required this.titleDisplay,
    required this.descDisplay,
    required this.civicCategory,
    this.post,
  });

  final String status;
  final bool issueEligible;
  final bool persisted;
  final String titleDisplay;
  final String descDisplay;
  final String civicCategory;
  final AnalyzedPostDraft? post;

  factory PostAnalysisResult.fromResponse(Map<String, dynamic> response) {
    final data = _requiredMap(response, 'data');
    final ai = _requiredMap(data, 'ai');
    final model2Raw = ai['model2'];
    final model2 = model2Raw is Map
        ? Map<String, dynamic>.from(model2Raw)
        : const <String, dynamic>{};
    final contentRaw = model2['content'];
    final content = contentRaw is Map
        ? Map<String, dynamic>.from(contentRaw)
        : const <String, dynamic>{};
    final postRaw = data['post'];
    final post = postRaw is Map
        ? AnalyzedPostDraft.fromJson(Map<String, dynamic>.from(postRaw))
        : null;

    return PostAnalysisResult(
      status: _requiredString(data, 'status'),
      issueEligible: data['issue_eligible'] == true,
      persisted: data['persisted'] == true,
      titleDisplay: _optionalString(content, 'titleDisplay'),
      descDisplay: _optionalString(content, 'descDisplay'),
      civicCategory: _optionalString(model2, 'civic_category'),
      post: post,
    );
  }
}

class FeedPost {
  const FeedPost({
    required this.id,
    required this.username,
    required this.titleDisplay,
    required this.descDisplay,
    required this.civicCategory,
    required this.reportStatus,
    required this.publishedAt,
    required this.mediaUrl,
  });

  final String id;
  final String username;
  final String titleDisplay;
  final String descDisplay;
  final String civicCategory;
  final String reportStatus;
  final DateTime publishedAt;
  final String mediaUrl;

  factory FeedPost.fromJson(Map<String, dynamic> json) {
    final date = DateTime.tryParse(_requiredString(json, 'published_at'));
    if (date == null) throw const ApiException(code: 'invalid_server_response');
    return FeedPost(
      id: _requiredString(json, 'id'),
      username: _requiredString(json, 'username'),
      titleDisplay: _requiredString(json, 'title_display'),
      descDisplay: _requiredString(json, 'desc_display'),
      civicCategory: _requiredString(json, 'civic_category'),
      reportStatus: _requiredString(json, 'report_status'),
      publishedAt: date.toLocal(),
      mediaUrl: _requiredString(json, 'media_url'),
    );
  }
}

class MapReportPost {
  const MapReportPost({
    required this.id,
    required this.username,
    required this.titleDisplay,
    required this.descDisplay,
    required this.civicCategory,
    required this.reportStatus,
    required this.publishedAt,
    required this.mediaUrl,
    required this.location,
  });

  final String id;
  final String username;
  final String titleDisplay;
  final String descDisplay;
  final String civicCategory;
  final String reportStatus;
  final DateTime publishedAt;
  final String mediaUrl;
  final PostLocation location;

  factory MapReportPost.fromJson(Map<String, dynamic> json) {
    final date = DateTime.tryParse(_requiredString(json, 'published_at'));
    final locationRaw = json['location'];
    if (date == null || locationRaw is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return MapReportPost(
      id: _requiredString(json, 'id'),
      username: _requiredString(json, 'username'),
      titleDisplay: _requiredString(json, 'title_display'),
      descDisplay: _requiredString(json, 'desc_display'),
      civicCategory: _requiredString(json, 'civic_category'),
      reportStatus: _requiredString(json, 'report_status'),
      publishedAt: date.toLocal(),
      mediaUrl: _requiredString(json, 'media_url'),
      location: PostLocation.fromJson(Map<String, dynamic>.from(locationRaw)),
    );
  }
}

class PostsApi {
  PostsApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : _apiClient = apiClient,
       _accessTokenProvider = accessTokenProvider;

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;
  String _lastPostsMode = 'LIVE';
  String get lastPostsMode => _lastPostsMode;
  bool get isMockMode => _lastPostsMode == 'MOCK';

  Future<PostAnalysisResult> analyze({
    required Uint8List imageBytes,
    String body = '',
    String? clientRequestId,
    PostLocation? location,
  }) async {
    if (imageBytes.isEmpty) throw const ApiException(code: 'image_required');
    if (location != null && !location.isValid) {
      throw const ApiException(code: 'invalid_location');
    }
    final token = await _requireAccessToken();
    final requestID = clientRequestId ?? newClientRequestID();
    final response = await _apiClient.postMultipartBytes(
      'v1/posts/analyze',
      fieldName: 'image',
      fileName: 'post-image',
      bytes: imageBytes,
      bearerToken: token,
      fields: <String, String>{
        'client_request_id': requestID,
        'body': body,
        if (location != null) ...location.toMultipartFields(),
      },
      timeout: const Duration(seconds: 140),
    );
    return PostAnalysisResult.fromResponse(response);
  }

  Future<void> publish(String postID) async {
    final token = await _requireAccessToken();
    await _apiClient.postJson(
      'v1/posts/$postID/publish',
      body: const <String, Object?>{},
      bearerToken: token,
    );
  }

  Future<void> discardDraft(String postID) async {
    final token = await _requireAccessToken();
    await _apiClient.delete('v1/posts/$postID', bearerToken: token);
  }

  Future<List<FeedPost>> loadFeed({int limit = 20, int offset = 0}) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.getJson(
      'v1/posts/feed?limit=$limit&offset=$offset',
      bearerToken: token,
    );
    final metaRaw = response['meta'];
    final meta = metaRaw is Map
        ? Map<String, dynamic>.from(metaRaw)
        : const <String, dynamic>{};
    _lastPostsMode = (meta['posts_mode'] as String? ?? 'LIVE').toUpperCase();
    final data = response['data'];
    if (data is! List) throw const ApiException(code: 'invalid_server_response');
    return data.map((item) {
      if (item is! Map) throw const ApiException(code: 'invalid_server_response');
      return FeedPost.fromJson(Map<String, dynamic>.from(item));
    }).toList(growable: false);
  }

  Future<List<MapReportPost>> loadMapPosts({
    required double west,
    required double south,
    required double east,
    required double north,
    String? status,
    int limit = 100,
  }) async {
    final values = <double>[west, south, east, north];
    if (values.any((value) => !value.isFinite) ||
        west < -180 ||
        east > 180 ||
        south < -90 ||
        north > 90 ||
        west >= east ||
        south >= north ||
        limit < 1 ||
        limit > 200) {
      throw const ApiException(code: 'invalid_map_bounds');
    }
    final normalizedStatus = status?.trim().toUpperCase();
    const allowedStatuses = <String>{
      'CYCLE',
      'CONFIRMED',
      'FIXED',
      'ARCHIVED',
    };
    if (normalizedStatus != null &&
        normalizedStatus.isNotEmpty &&
        !allowedStatuses.contains(normalizedStatus)) {
      throw const ApiException(code: 'invalid_report_status');
    }

    final token = await _requireAccessToken();
    final query = <String, String>{
      'west': west.toString(),
      'south': south.toString(),
      'east': east.toString(),
      'north': north.toString(),
      'limit': limit.toString(),
      if (normalizedStatus != null && normalizedStatus.isNotEmpty)
        'status': normalizedStatus,
    };
    final response = await _apiClient.getJson(
      'v1/posts/map?${Uri(queryParameters: query).query}',
      bearerToken: token,
    );
    final metaRaw = response['meta'];
    final meta = metaRaw is Map
        ? Map<String, dynamic>.from(metaRaw)
        : const <String, dynamic>{};
    _lastPostsMode = (meta['posts_mode'] as String? ?? _lastPostsMode).toUpperCase();
    final data = response['data'];
    if (data is! List) throw const ApiException(code: 'invalid_server_response');
    return data.map((item) {
      if (item is! Map) throw const ApiException(code: 'invalid_server_response');
      return MapReportPost.fromJson(Map<String, dynamic>.from(item));
    }).toList(growable: false);
  }

  Future<Uint8List> loadMedia(String mediaPath) async {
    final token = await _requireAccessToken();
    return Uint8List.fromList(await _apiClient.getBytes(
      mediaPath,
      bearerToken: token,
    ));
  }

  Future<String> _requireAccessToken() async {
    final token = await _accessTokenProvider();
    if (token == null || token.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }
    return token;
  }

  String newClientRequestID() {
    final random = Random.secure();
    final entropy = List<int>.generate(20, (_) => random.nextInt(256));
    final encoded = entropy.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return 'post-$encoded';
  }
}

Map<String, dynamic> _requiredMap(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const ApiException(code: 'invalid_server_response');
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw const ApiException(code: 'invalid_server_response');
}

String _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return '';
  if (value is String) return value;
  throw const ApiException(code: 'invalid_server_response');
}
