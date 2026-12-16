import '../../../core/network/api_exception.dart';

/// Minimal identity returned by the authenticated current-account endpoint.
class AuthAccount {
  const AuthAccount({
    required this.userID,
    required this.username,
  });

  final String userID;
  final String username;

  factory AuthAccount.fromApiResponse(Map<String, dynamic> response) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    final data = Map<String, dynamic>.from(rawData);
    final userID = data['user_id'];
    final username = data['username'];

    if (userID is! String ||
        userID.trim().isEmpty ||
        username is! String ||
        username.trim().isEmpty) {
      throw const ApiException(code: 'invalid_server_response');
    }

    return AuthAccount(userID: userID, username: username);
  }
}
