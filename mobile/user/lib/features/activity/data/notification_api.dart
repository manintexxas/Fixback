import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'notification_models.dart';

/// Authenticated API boundary for the unified Activity notification inbox.
class NotificationApi {
  const NotificationApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : this._(apiClient, accessTokenProvider);

  const NotificationApi._(this._apiClient, this._accessTokenProvider);

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<NotificationInbox> loadInbox({int limit = 30}) async {
    if (limit < 1 || limit > 50) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 50.');
    }
    final accessToken = await _requireAccessToken();
    final response = await _apiClient.getJson(
      'v1/notifications?limit=$limit',
      bearerToken: accessToken,
    );
    try {
      return NotificationInbox.fromApiResponse(response);
    } on FormatException {
      throw const ApiException(code: 'invalid_server_response');
    }
  }

  Future<void> markRead(String notificationId) async {
    if (notificationId.trim().isEmpty) {
      throw ArgumentError.value(notificationId, 'notificationId');
    }
    final accessToken = await _requireAccessToken();
    final response = await _apiClient.patchJson(
      'v1/notifications/$notificationId/read',
      body: const <String, Object?>{},
      bearerToken: accessToken,
    );
    final rawData = response['data'];
    if (rawData is! Map || rawData['read'] != true) {
      throw const ApiException(code: 'invalid_server_response');
    }
  }

  Future<int> markAllRead() async {
    final accessToken = await _requireAccessToken();
    final response = await _apiClient.patchJson(
      'v1/notifications/read-all',
      body: const <String, Object?>{},
      bearerToken: accessToken,
    );
    final rawData = response['data'];
    if (rawData is! Map || rawData['updated'] is! num) {
      throw const ApiException(code: 'invalid_server_response');
    }
    final updated = (rawData['updated'] as num).toInt();
    if (updated < 0) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return updated;
  }

  Future<String> _requireAccessToken() async {
    final accessToken = await _accessTokenProvider();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }
    return accessToken;
  }
}
