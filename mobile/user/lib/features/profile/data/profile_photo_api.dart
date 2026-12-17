import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../presentation/models/profile_photo_cooldown.dart';

/// API boundary for profile-photo cooldowns.
/// The photo bytes and local file path are deliberately never sent to the API.
class ProfilePhotoApi {
  const ProfilePhotoApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : this._(apiClient, accessTokenProvider);

  const ProfilePhotoApi._(
    this._apiClient,
    this._accessTokenProvider,
  );

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<ProfilePhotoChangeResult> changePhoto() async {
    final accessToken = await _accessTokenProvider();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }

    try {
      final response = await _apiClient.postJson(
        'v1/profile/photo-change',
        body: const <String, Object?>{},
        bearerToken: accessToken,
      );

      final rawData = response['data'];
      if (rawData is! Map) {
        throw const ApiException(code: 'invalid_server_response');
      }
      final data = Map<String, dynamic>.from(rawData);
      final rawCooldown = data['photo_cooldown'];
      final cooldownJson = rawCooldown is Map
          ? Map<String, dynamic>.from(rawCooldown)
          : data;

      return ProfilePhotoChangeResult(
        changed: true,
        cooldown: ProfilePhotoCooldown.fromJson(cooldownJson),
      );
    } on ApiException catch (error) {
      if (error.code != 'profile_photo_cooldown_active') rethrow;

      // ApiClient intentionally exposes only a sanitized error code, not the
      // response body. Refresh the authenticated Profile snapshot to get the
      // current server timestamp and exact deadline after a 429 response.
      final currentProfile = await _apiClient.getJson(
        'v1/profile/me',
        bearerToken: accessToken,
      );

      return ProfilePhotoChangeResult(
        changed: false,
        cooldown: ProfilePhotoCooldown.fromProfileResponse(currentProfile),
      );
    }
  }
}