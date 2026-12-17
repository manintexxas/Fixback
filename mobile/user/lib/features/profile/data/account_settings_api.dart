import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// Authenticated API boundary for username and password changes in Settings.
class AccountSettingsApi {
  const AccountSettingsApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : _apiClient = apiClient,
       _accessTokenProvider = accessTokenProvider;

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<void> changeUsername(String username) async {
    final accessToken = await _requireAccessToken();
    final response = await _apiClient.patchJson(
      'v1/account/username',
      body: <String, Object?>{'username': username},
      bearerToken: accessToken,
    );
    final rawData = response['data'];
    if (rawData is! Map || rawData['username'] is! String) {
      throw const ApiException(code: 'invalid_server_response');
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final accessToken = await _requireAccessToken();
    final response = await _apiClient.patchJson(
      'v1/account/password',
      body: <String, Object?>{
        'current_password': currentPassword,
        'new_password': newPassword,
      },
      bearerToken: accessToken,
    );
    final rawData = response['data'];
    if (rawData is! Map || rawData['updated'] != true) {
      throw const ApiException(code: 'invalid_server_response');
    }
  }

  Future<String> _requireAccessToken() async {
    final accessToken = await _accessTokenProvider();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }
    return accessToken;
  }
}
