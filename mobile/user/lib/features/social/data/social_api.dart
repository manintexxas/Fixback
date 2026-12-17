import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'social_models.dart';

class SocialApi {
  SocialApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : _apiClient = apiClient,
       _accessTokenProvider = accessTokenProvider;

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<SocialInteractions> loadInteractions(String postID) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.getJson(
      'v1/posts/$postID/interactions',
      bearerToken: token,
    );
    return SocialInteractions.fromJson(_data(response));
  }

  Future<SocialInteractions> setLiked(String postID, bool liked) async {
    final token = await _requireAccessToken();
    final response = liked
        ? await _apiClient.postJson(
            'v1/posts/$postID/like',
            body: const <String, Object?>{},
            bearerToken: token,
          )
        : await _apiClient.deleteJson(
            'v1/posts/$postID/like',
            bearerToken: token,
          );
    return SocialInteractions.fromJson(_data(response));
  }

  Future<List<SocialComment>> loadComments(String postID) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.getJson(
      'v1/posts/$postID/comments',
      bearerToken: token,
    );
    final data = response['data'];
    if (data is! List) {
      throw const FormatException('Invalid social comments response.');
    }
    return data
        .map((value) {
          if (value is! Map) {
            throw const FormatException('Invalid social comment.');
          }
          return SocialComment.fromJson(Map<String, dynamic>.from(value));
        })
        .toList(growable: false);
  }

  Future<SocialComment> addComment(String postID, String message) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.postJson(
      'v1/posts/$postID/comments',
      body: <String, Object?>{'message': message},
      bearerToken: token,
    );
    return SocialComment.fromJson(_data(response));
  }

  Future<SocialInteractions> recordShare(String postID) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.postJson(
      'v1/posts/$postID/share',
      body: const <String, Object?>{},
      bearerToken: token,
    );
    return SocialInteractions.fromJson(_data(response));
  }

  Future<SocialPublicProfile> loadProfile(String username) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.getJson(
      'v1/users/${Uri.encodeComponent(username)}/profile',
      bearerToken: token,
    );
    return SocialPublicProfile.fromJson(_data(response));
  }

  Future<String> requestConnection(String username) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.postJson(
      'v1/users/${Uri.encodeComponent(username)}/connections',
      body: const <String, Object?>{},
      bearerToken: token,
    );
    final data = _data(response);
    final state = data['connection_state'];
    if (state is! String) {
      throw const FormatException('Invalid connection response.');
    }
    return state;
  }

  Future<String> cancelConnection(String username) async {
    final token = await _requireAccessToken();
    final response = await _apiClient.deleteJson(
      'v1/users/${Uri.encodeComponent(username)}/connections',
      bearerToken: token,
    );
    final data = _data(response);
    final state = data['connection_state'];
    if (state is! String) {
      throw const FormatException('Invalid connection response.');
    }
    return state;
  }

  Future<String> _requireAccessToken() async {
    final token = await _accessTokenProvider();
    if (token == null || token.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }
    return token;
  }

  Map<String, dynamic> _data(Map<String, dynamic> response) {
    final value = response['data'];
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const ApiException(code: 'invalid_server_response');
  }
}
