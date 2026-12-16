import '../../../core/network/api_exception.dart';
import '../../profile/presentation/models/profile_statistics.dart';

/// Authenticated account identity and the Profile statistics returned by
/// GET /v1/profile/me.
class AuthAccount {
  const AuthAccount({
    required this.userID,
    required this.username,
    required this.statistics,
  });

  final String userID;
  final String username;
  final ProfileStatistics statistics;

  factory AuthAccount.fromApiResponse(Map<String, dynamic> response) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    final data = Map<String, dynamic>.from(rawData);
    final userID = data['user_id'];
    final username = data['username'];
    final rawStatistics = data['statistics'];

    if (userID is! String ||
        userID.trim().isEmpty ||
        username is! String ||
        username.trim().isEmpty ||
        rawStatistics is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    try {
      return AuthAccount(
        userID: userID,
        username: username,
        statistics: ProfileStatistics.fromJson(
          Map<String, dynamic>.from(rawStatistics),
        ),
      );
    } on FormatException {
      throw const ApiException(code: 'invalid_server_response');
    }
  }
}
