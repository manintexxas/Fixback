import 'dart:math';
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class AnalyzedPostDraft {
  const AnalyzedPostDraft({
    required this.id,
    required this.titleDisplay,
    required this.descDisplay,
    required this.civicCategory,
    required this.mediaUrl,
  });

  final String id;
  final String titleDisplay;
  final String descDisplay;
  final String civicCategory;
  final String mediaUrl;

  factory AnalyzedPostDraft.fromJson(Map<String, dynamic> json) {
    return AnalyzedPostDraft(
      id: _requiredString(json, 'id'),
      titleDisplay: _requiredString(json, 'title_display'),
      descDisplay: _requiredString(json, 'desc_display'),
      civicCategory: _requiredString(json, 'civic_category'),
      mediaUrl: _optionalString(json, 'media_url'),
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
  }) async {
    if (imageBytes.isEmpty) throw const ApiException(code: 'image_required');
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
    final data = response['data'];
    if (data is! List) throw const ApiException(code: 'invalid_server_response');
    final metaRaw = response['meta'];
    final meta = metaRaw is Map ? Map<String, dynamic>.from(metaRaw) : const <String, dynamic>{};
    _lastPostsMode = (meta['posts_mode'] as String? ?? 'LIVE').toUpperCase();
    return data.map((item) {
      if (item is! Map) throw const ApiException(code: 'invalid_server_response');
      return FeedPost.fromJson(Map<String, dynamic>.from(item));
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
