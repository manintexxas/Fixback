import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../presentation/models/profile_location_cooldown.dart';

/// API boundary for the user's manually selected Profile location label.
/// Device coordinates and OS permission state are never sent to this API.
class ProfileLocationApi {
  const ProfileLocationApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : this._(apiClient, accessTokenProvider);

  const ProfileLocationApi._(
    this._apiClient,
    this._accessTokenProvider,
  );

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<ProfileLocationUpdateResult> updateLocation(
    String locationLabel,
  ) async {
    final accessToken = await _accessTokenProvider();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }

    try {
      final response = await _apiClient.patchJson(
        'v1/profile/location',
        body: <String, Object?>{'location_label': locationLabel},
        bearerToken: accessToken,
      );
      return ProfileLocationUpdateResult.fromApiResponse(
        response,
        changed: true,
      );
    } on ApiException catch (error) {
      if (error.code != 'profile_location_cooldown_active') rethrow;

      // Error payloads stay sanitized; load current server state instead.
      final currentProfile = await _apiClient.getJson(
        'v1/profile/me',
        bearerToken: accessToken,
      );
      return ProfileLocationUpdateResult.fromProfileResponse(currentProfile);
    }
  }
}
