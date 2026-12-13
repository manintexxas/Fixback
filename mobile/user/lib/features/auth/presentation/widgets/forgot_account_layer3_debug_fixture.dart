import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';

abstract final class ForgotAccountLayer3DebugFixture {
  static const String recoveryGrant = 'debug-recovery-grant';

  static const Duration requestDelay = Duration(milliseconds: 450);

  static String _currentUsername = 'fixback_demo';

  static Future<String> loadCurrentUsername(String grant) async {
    _ensureDebugMode();
    _validateGrant(grant);

    await Future<void>.delayed(requestDelay);

    return _currentUsername;
  }

  static Future<void> updateCredential({
    required String recoveryGrant,
    String? newUsername,
    String? newPassword,
  }) async {
    _ensureDebugMode();
    _validateGrant(recoveryGrant);

    await Future<void>.delayed(requestDelay);

    final hasUsername = newUsername != null;
    final hasPassword = newPassword != null;

    if (!hasUsername && !hasPassword) {
      throw StateError('At least one credential must be updated.');
    }

    // Validate the complete request before applying any change.
    // This keeps the debug fixture atomic.
    if (newUsername == 'taken_user') {
      throw const ApiException(code: 'username_taken', statusCode: 409);
    }

    if (newUsername == 'blocked_user') {
      throw const ApiException(code: 'invalid_username', statusCode: 422);
    }

    if (newPassword == 'Rejected1!') {
      throw const ApiException(code: 'invalid_password', statusCode: 422);
    }

    if (newUsername != null) {
      _currentUsername = newUsername.toLowerCase();
    }

    // Password values are intentionally not persisted by this fixture.
  }

  static void reset() {
    _currentUsername = 'fixback_demo';
  }

  static void _validateGrant(String grant) {
    if (grant != recoveryGrant) {
      throw const ApiException(code: 'recovery_grant_expired', statusCode: 401);
    }
  }

  static void _ensureDebugMode() {
    if (!kDebugMode) {
      throw StateError(
        'Forgot account recovery must be connected to the production API.',
      );
    }
  }
}
