import 'dart:convert';

import '../../../core/network/api_exception.dart';

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    required this.expiresAt,
  });

  static const Duration refreshSkew = Duration(seconds: 30);

  final String accessToken;
  final String refreshToken;
  final String tokenType;
  final DateTime expiresAt;

  bool get needsRefresh {
    return !expiresAt.isAfter(
      DateTime.now().toUtc().add(refreshSkew),
    );
  }

  factory AuthSession.fromApiResponse(
    Map<String, dynamic> response,
  ) {
    final rawData = response['data'];

    if (rawData is! Map) {
      throw const ApiException(
        code: 'invalid_auth_response',
      );
    }

    final data = Map<String, dynamic>.from(rawData);

    final accessToken = data['access_token'];
    final refreshToken = data['refresh_token'];
    final tokenType = data['token_type'];
    final rawExpiresIn = data['expires_in'];

    final expiresIn = rawExpiresIn is num
        ? rawExpiresIn.toInt()
        : int.tryParse(rawExpiresIn?.toString() ?? '');

    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        tokenType is! String ||
        tokenType.toLowerCase() != 'bearer' ||
        expiresIn == null ||
        expiresIn <= 0) {
      throw const ApiException(
        code: 'invalid_auth_response',
      );
    }

    return AuthSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: tokenType,
      expiresAt: DateTime.now().toUtc().add(
        Duration(seconds: expiresIn),
      ),
    );
  }

  Map<String, Object?> toStorageMap() {
    return {
      'access_token': accessToken,
      'refresh_token': refreshToken,
      'token_type': tokenType,
      'expires_at_ms': expiresAt.millisecondsSinceEpoch,
    };
  }

  String toStorageJson() {
    return jsonEncode(toStorageMap());
  }

  factory AuthSession.fromStorageJson(String raw) {
    final decoded = jsonDecode(raw);

    if (decoded is! Map) {
      throw const FormatException('Invalid stored session.');
    }

    final data = Map<String, dynamic>.from(decoded);

    final accessToken = data['access_token'];
    final refreshToken = data['refresh_token'];
    final tokenType = data['token_type'];
    final expiresAtMilliseconds = data['expires_at_ms'];

    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        tokenType is! String ||
        tokenType.toLowerCase() != 'bearer' ||
        expiresAtMilliseconds is! num) {
      throw const FormatException('Invalid stored session.');
    }

    return AuthSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: tokenType,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        expiresAtMilliseconds.toInt(),
        isUtc: true,
      ),
    );
  }
}