import '../../../core/network/api_exception.dart';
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
  });

  final String userID;
  final String username;
  final ProfileStatistics statistics;
  final ProfilePhotoCooldown photoCooldown;

  AuthAccount copyWith({
    String? userID,
    String? username,
    ProfileStatistics? statistics,
    ProfilePhotoCooldown? photoCooldown,
  }) {
    return AuthAccount(
      userID: userID ?? this.userID,
      username: username ?? this.username,
      statistics: statistics ?? this.statistics,
      photoCooldown: photoCooldown ?? this.photoCooldown,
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

    if (userID is! String ||
        userID.trim().isEmpty ||
        username is! String ||
        username.trim().isEmpty ||
        rawStatistics is! Map ||
        (rawPhotoCooldown != null && rawPhotoCooldown is! Map)) {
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
      );
    } on FormatException {
      throw const ApiException(code: 'invalid_server_response');
    }
  }
}