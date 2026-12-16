import '../../../core/network/api_exception.dart';
import '../../profile/presentation/models/profile_location_cooldown.dart';
import '../../profile/presentation/models/profile_photo_cooldown.dart';
import '../../profile/presentation/models/profile_statistics.dart';

/// Authenticated account identity, Profile cooldown state, and the four
/// statistics returned by GET /v1/profile/me.
class AuthAccount {
  const AuthAccount({
    required this.userID,
    required this.username,
    required this.statistics,
    required this.photoCooldown,
    required this.locationLabel,
    required this.locationCooldown,
  });

  final String userID;
  final String username;
  final ProfileStatistics statistics;
  final ProfilePhotoCooldown photoCooldown;
  final String locationLabel;
  final ProfileLocationCooldown locationCooldown;

  AuthAccount copyWith({
    String? userID,
    String? username,
    ProfileStatistics? statistics,
    ProfilePhotoCooldown? photoCooldown,
    String? locationLabel,
    ProfileLocationCooldown? locationCooldown,
  }) {
    return AuthAccount(
      userID: userID ?? this.userID,
      username: username ?? this.username,
      statistics: statistics ?? this.statistics,
      photoCooldown: photoCooldown ?? this.photoCooldown,
      locationLabel: locationLabel ?? this.locationLabel,
      locationCooldown: locationCooldown ?? this.locationCooldown,
    );
  }

  factory AuthAccount.fromApiResponse(Map<String, dynamic> response) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    final data = Map<String, dynamic>.from(rawData);
    final userID = data['user_id'];
    final username = data['username'];
    final rawStatistics = data['statistics'];
    final rawPhotoCooldown = data['photo_cooldown'];
    final locationLabel = data['location_label'] ?? '';
    final rawLocationCooldown = data['location_cooldown'];

    if (userID is! String ||
        userID.trim().isEmpty ||
        username is! String ||
        username.trim().isEmpty ||
        rawStatistics is! Map ||
        (rawPhotoCooldown != null && rawPhotoCooldown is! Map) ||
        locationLabel is! String ||
        (rawLocationCooldown != null && rawLocationCooldown is! Map)) {
      throw const ApiException(code: 'invalid_server_response');
    }

    try {
      return AuthAccount(
        userID: userID,
        username: username,
        statistics: ProfileStatistics.fromJson(
          Map<String, dynamic>.from(rawStatistics),
        ),
        photoCooldown: rawPhotoCooldown is Map
            ? ProfilePhotoCooldown.fromJson(
                Map<String, dynamic>.from(rawPhotoCooldown),
              )
            : ProfilePhotoCooldown.initial(),
        locationLabel: locationLabel,
        locationCooldown: rawLocationCooldown is Map
            ? ProfileLocationCooldown.fromJson(
                Map<String, dynamic>.from(rawLocationCooldown),
              )
            : ProfileLocationCooldown.initial(),
      );
    } on FormatException {
      throw const ApiException(code: 'invalid_server_response');
    }
  }
}