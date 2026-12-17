import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class AccountSettingsUsernameState {
  const AccountSettingsUsernameState({
    required this.username,
    required this.serverNow,
    required this.nextAvailableAt,
    required this.canChange,
  });

  final String username;
  final DateTime serverNow;
  final DateTime? nextAvailableAt;
  final bool canChange;

  factory AccountSettingsUsernameState.fromApiResponse(
    Map<String, dynamic> response,
  ) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }
    final data = Map<String, dynamic>.from(rawData);
    final username = data['username'];
    final rawServerNow = data['server_now'];
    final rawNextAvailable = data['next_available_at'];
    final canChange = data['can_change'];
    final serverNow = rawServerNow is String
        ? DateTime.tryParse(rawServerNow)
        : null;
    final nextAvailableAt = rawNextAvailable is String
        ? DateTime.tryParse(rawNextAvailable)
        : null;

    if (username is! String ||
        username.isEmpty ||
        serverNow == null ||
        canChange is! bool ||
        (!canChange && nextAvailableAt == null)) {
      throw const ApiException(code: 'invalid_server_response');
    }

    return AccountSettingsUsernameState(
      username: username,
      serverNow: serverNow.toUtc(),
      nextAvailableAt: nextAvailableAt?.toUtc(),
      canChange: canChange,
    );
  }
}

/// Authenticated API boundary for username and password changes in Settings.
class AccountSettingsApi {
  const AccountSettingsApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : this._(apiClient, accessTokenProvider);

  const AccountSettingsApi._(
    this._apiClient,
    this._accessTokenProvider,
  );

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<AccountSettingsUsernameState> loadUsernameState() async {
    final accessToken = await _requireAccessToken();
    final response = await _apiClient.getJson(
      'v1/account/username',
      bearerToken: accessToken,
    );
    return AccountSettingsUsernameState.fromApiResponse(response);
  }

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
