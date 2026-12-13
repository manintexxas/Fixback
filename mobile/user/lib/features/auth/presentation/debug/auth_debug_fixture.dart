import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:user/core/network/api_exception.dart';

enum RegistrationEmailCheckStatus {
  available,
  alreadyUsed,
  invalidFormat,
  invalidDomain,
  rateLimited,
}

class RegistrationEmailCheckResult {
  const RegistrationEmailCheckResult._(this.status, [this.retryAfter = Duration.zero]);

  const RegistrationEmailCheckResult.available()
      : this._(RegistrationEmailCheckStatus.available);

  const RegistrationEmailCheckResult.alreadyUsed()
      : this._(RegistrationEmailCheckStatus.alreadyUsed);

  const RegistrationEmailCheckResult.invalidFormat()
      : this._(RegistrationEmailCheckStatus.invalidFormat);

  const RegistrationEmailCheckResult.invalidDomain()
      : this._(RegistrationEmailCheckStatus.invalidDomain);

  const RegistrationEmailCheckResult.rateLimited({required Duration retryAfter})
      : this._(RegistrationEmailCheckStatus.rateLimited, retryAfter);

  final RegistrationEmailCheckStatus status;
  final Duration retryAfter;
}

enum ForgotAccountCheckStatus { accountFound, accountNotFound, rateLimited }

class ForgotAccountCheckResult {
  const ForgotAccountCheckResult._(this.status, [this.retryAfter = Duration.zero]);

  const ForgotAccountCheckResult.accountFound()
      : this._(ForgotAccountCheckStatus.accountFound);

  const ForgotAccountCheckResult.accountNotFound()
      : this._(ForgotAccountCheckStatus.accountNotFound);

  const ForgotAccountCheckResult.rateLimited({required Duration retryAfter})
      : this._(ForgotAccountCheckStatus.rateLimited, retryAfter);

  final ForgotAccountCheckStatus status;
  final Duration retryAfter;
}

enum AuthOtpVerificationStatus { verified, invalid, expired, rateLimited }

class AuthOtpVerificationResult {
  const AuthOtpVerificationResult._(
    this.status, {
    this.retryAfter = Duration.zero,
    this.recoveryGrant,
  });

  const AuthOtpVerificationResult.verified({String? recoveryGrant})
      : this._(
          AuthOtpVerificationStatus.verified,
          recoveryGrant: recoveryGrant,
        );

  const AuthOtpVerificationResult.invalid()
      : this._(AuthOtpVerificationStatus.invalid);

  const AuthOtpVerificationResult.expired()
      : this._(AuthOtpVerificationStatus.expired);

  const AuthOtpVerificationResult.rateLimited({required Duration retryAfter})
      : this._(
          AuthOtpVerificationStatus.rateLimited,
          retryAfter: retryAfter,
        );

  final AuthOtpVerificationStatus status;
  final Duration retryAfter;
  final String? recoveryGrant;
}

class AuthOtpResendResult {
  const AuthOtpResendResult.sent({required this.cooldown})
      : rateLimited = false,
        retryAfter = Duration.zero;

  const AuthOtpResendResult.rateLimited({required this.retryAfter})
      : rateLimited = true,
        cooldown = Duration.zero;

  final bool rateLimited;
  final Duration cooldown;
  final Duration retryAfter;
}

/// Development-only deterministic scenarios for the authentication UI.
///
/// No fixture value is persisted and no fixture token is written to secure
/// storage. Production builds must use the real authentication services.
abstract final class AuthDebugFixture {
  static const String otpValidCode = '123456';
  static const String otpExpiredCode = '000000';
  static const String otpInvalidCode = '111111';

  static const String recoveryGrant = 'debug-recovery-grant';
  static const String initialUsername = 'fixback_demo';

  static const Duration initialCooldown = Duration(seconds: 30);
  static const Duration resendCooldown = Duration(seconds: 30);
  static const Duration rateLimitDuration = Duration(seconds: 60);
  static const Duration emailCheckDelay = Duration(milliseconds: 420);
  static const Duration otpVerificationDelay = Duration(milliseconds: 450);
  static const Duration otpResendDelay = Duration(milliseconds: 400);
  static const Duration loginDelay = Duration(milliseconds: 450);
  static const Duration registrationDelay = Duration(milliseconds: 450);
  static const Duration recoveryDelay = Duration(milliseconds: 420);

  static const int maximumResends = 2;
  static const int maximumVerificationAttempts = 5;
  static const int maximumEmailChecks = 5;

  static const Map<String, String> loginAccounts = {
    'success': 'Fixback123!',
    'success@fixback.test': 'Fixback123!',
    'invalid_password': 'Any password triggers invalid credentials',
    'invalid_password@fixback.test': 'Any password triggers invalid credentials',
    'not_found': 'Any password triggers invalid credentials',
    'not_found@fixback.test': 'Any password triggers invalid credentials',
    'rate_limit': 'Any password triggers rate limit',
    'rate_limit@fixback.test': 'Any password triggers rate limit',
    'timeout': 'Any password triggers request timeout',
    'timeout@fixback.test': 'Any password triggers request timeout',
    'server_error': 'Any password triggers server error',
    'server_error@fixback.test': 'Any password triggers server error',
  };

  static int _registrationEmailAttempts = 0;
  static DateTime? _registrationEmailBlockedUntil;

  static int _registrationResends = 0;
  static DateTime? _registrationResendBlockedUntil;
  static int _registrationOtpAttempts = 0;
  static int _registrationOtpFailures = 0;
  static DateTime? _registrationOtpBlockedUntil;

  static int _recoveryEmailAttempts = 0;
  static DateTime? _recoveryEmailBlockedUntil;

  static int _recoveryResends = 0;
  static DateTime? _recoveryResendBlockedUntil;
  static int _recoveryOtpAttempts = 0;
  static int _recoveryOtpFailures = 0;
  static DateTime? _recoveryOtpBlockedUntil;

  static String _currentUsername = initialUsername;

  static bool handlesLogin(String username) {
    _ensureDebugMode();
    return loginAccounts.containsKey(username.trim().toLowerCase());
  }

  static Future<void> login({
    required String username,
    required String password,
  }) async {
    _ensureDebugMode();

    final identifier = username.trim().toLowerCase();

    if (!loginAccounts.containsKey(identifier)) {
      throw const ApiException(code: 'invalid_credentials', statusCode: 401);
    }

    await Future<void>.delayed(loginDelay);

    if (identifier == 'success' || identifier == 'success@fixback.test') {
      if (password != loginAccounts[identifier]) {
        throw const ApiException(code: 'invalid_credentials', statusCode: 401);
      }
      return;
    }

    if (identifier.startsWith('invalid_password') ||
        identifier.startsWith('not_found')) {
      throw const ApiException(code: 'invalid_credentials', statusCode: 401);
    }

    if (identifier.startsWith('rate_limit')) {
      throw const ApiException(
        code: 'too_many_requests',
        statusCode: 429,
        retryAfterSeconds: 30,
      );
    }

    if (identifier.startsWith('timeout')) {
      throw TimeoutException('Debug login timeout.');
    }

    throw const ApiException(
      code: 'debug_server_error',
      statusCode: 500,
    );
  }

  static Future<RegistrationEmailCheckResult> checkRegistrationEmail(
    String email,
  ) async {
    _ensureDebugMode();
    await Future<void>.delayed(emailCheckDelay);

    final identifier = email.trim().toLowerCase();

    if (identifier == 'registration_timeout@fixback.test') {
      throw TimeoutException('Debug registration email check timeout.');
    }

    if (identifier == 'registration_server_error@fixback.test') {
      throw const ApiException(code: 'debug_server_error', statusCode: 500);
    }

    final blocked = _remaining(_registrationEmailBlockedUntil);
    if (blocked != null) {
      return RegistrationEmailCheckResult.rateLimited(retryAfter: blocked);
    }

    if (identifier == 'rate_limit@fixback.test' ||
        identifier == 'email_rate_limit@fixback.test') {
      return const RegistrationEmailCheckResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    if (_registrationEmailAttempts >= maximumEmailChecks) {
      _registrationEmailBlockedUntil = DateTime.now().add(rateLimitDuration);
      return const RegistrationEmailCheckResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    _registrationEmailAttempts++;

    if (identifier == 'already-used@fixback.test' ||
        identifier == 'email_used@fixback.test') {
      return const RegistrationEmailCheckResult.alreadyUsed();
    }

    if (identifier == 'invalid-format' ||
        identifier == 'invalid_format@fixback.test') {
      return const RegistrationEmailCheckResult.invalidFormat();
    }

    if (identifier == 'qa@invalid-domain.test') {
      return const RegistrationEmailCheckResult.invalidDomain();
    }

    return const RegistrationEmailCheckResult.available();
  }

  static Future<AuthOtpVerificationResult> verifyRegistrationOtp(
    String email,
    String code,
  ) {
    return _verifyOtp(
      email: email,
      code: code,
      isRecovery: false,
    );
  }

  static Future<AuthOtpResendResult> resendRegistrationOtp(String email) {
    return _resendOtp(email: email, isRecovery: false);
  }

  static Future<ForgotAccountCheckResult> checkRecoveryAccount(
    String email,
  ) async {
    _ensureDebugMode();
    await Future<void>.delayed(recoveryDelay);

    final identifier = email.trim().toLowerCase();

    if (identifier == 'recovery_timeout@fixback.test') {
      throw TimeoutException('Debug account lookup timeout.');
    }

    if (identifier == 'recovery_server_error@fixback.test') {
      throw const ApiException(code: 'debug_server_error', statusCode: 500);
    }

    final blocked = _remaining(_recoveryEmailBlockedUntil);
    if (blocked != null) {
      return ForgotAccountCheckResult.rateLimited(retryAfter: blocked);
    }

    if (identifier == 'recovery_rate_limit@fixback.test') {
      return const ForgotAccountCheckResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    if (_recoveryEmailAttempts >= maximumEmailChecks) {
      _recoveryEmailBlockedUntil = DateTime.now().add(rateLimitDuration);
      return const ForgotAccountCheckResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    _recoveryEmailAttempts++;

    if (identifier == 'not-found@fixback.test' ||
        identifier == 'recovery_not_found@fixback.test') {
      return const ForgotAccountCheckResult.accountNotFound();
    }

    return const ForgotAccountCheckResult.accountFound();
  }

  static Future<AuthOtpVerificationResult> verifyRecoveryOtp(
    String email,
    String code,
  ) {
    return _verifyOtp(email: email, code: code, isRecovery: true);
  }

  static Future<AuthOtpResendResult> resendRecoveryOtp(String email) {
    return _resendOtp(email: email, isRecovery: true);
  }

  static Future<String> loadCurrentUsername(String grant) async {
    _ensureDebugMode();
    _validateRecoveryGrant(grant);

    await Future<void>.delayed(registrationDelay);
    return _currentUsername;
  }

  static Future<void> updateCredential({
    required String recoveryGrant,
    String? newUsername,
    String? newPassword,
  }) async {
    _ensureDebugMode();
    _validateRecoveryGrant(recoveryGrant);
    await Future<void>.delayed(registrationDelay);

    if (newUsername == null && newPassword == null) {
      throw StateError('At least one credential must be updated.');
    }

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
  }

  static Future<void> createAccount({
    required String email,
    required String username,
    required String password,
  }) async {
    _ensureDebugMode();
    await Future<void>.delayed(registrationDelay);

    final normalizedEmail = email.trim().toLowerCase();

    if (normalizedEmail == 'email_used@fixback.test' ||
        normalizedEmail == 'already-used@fixback.test') {
      throw const ApiException(code: 'email_already_used', statusCode: 409);
    }

    if (normalizedEmail == 'registration_timeout@fixback.test') {
      throw TimeoutException('Debug account creation timeout.');
    }

    if (normalizedEmail == 'registration_server_error@fixback.test') {
      throw const ApiException(code: 'debug_server_error', statusCode: 500);
    }

    if (username == 'taken_user') {
      throw const ApiException(code: 'username_taken', statusCode: 409);
    }

    if (username == 'blocked_user') {
      throw const ApiException(code: 'invalid_username', statusCode: 422);
    }

    if (password == 'Rejected1!') {
      throw const ApiException(code: 'invalid_password', statusCode: 422);
    }
  }

  static Future<AuthOtpVerificationResult> _verifyOtp({
    required String email,
    required String code,
    required bool isRecovery,
  }) async {
    _ensureDebugMode();
    await Future<void>.delayed(otpVerificationDelay);

    final identifier = email.trim().toLowerCase();
    if (identifier.endsWith('_timeout@fixback.test') ||
        identifier == 'otp_timeout@fixback.test') {
      throw TimeoutException('Debug OTP verification timeout.');
    }

    if (identifier.endsWith('_server_error@fixback.test') ||
        identifier == 'otp_server_error@fixback.test') {
      throw const ApiException(code: 'debug_server_error', statusCode: 500);
    }

    if (identifier == 'otp_rate_limit@fixback.test' ||
        identifier == 'recovery_rate_limit@fixback.test') {
      return const AuthOtpVerificationResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    final blockedUntil = isRecovery
        ? _recoveryOtpBlockedUntil
        : _registrationOtpBlockedUntil;
    final blocked = _remaining(blockedUntil);

    if (blocked != null) {
      return AuthOtpVerificationResult.rateLimited(retryAfter: blocked);
    }

    if (code == otpValidCode) {
      return AuthOtpVerificationResult.verified(
        recoveryGrant: isRecovery ? recoveryGrant : null,
      );
    }

    if (code == otpExpiredCode) {
      return const AuthOtpVerificationResult.expired();
    }

    if (isRecovery) {
      _recoveryOtpAttempts++;
      _recoveryOtpFailures++;
      if (_recoveryOtpAttempts >= maximumVerificationAttempts) {
        _recoveryOtpBlockedUntil = DateTime.now().add(rateLimitDuration);
        _recoveryOtpAttempts = 0;
        return const AuthOtpVerificationResult.rateLimited(
          retryAfter: rateLimitDuration,
        );
      }
    } else {
      _registrationOtpAttempts++;
      _registrationOtpFailures++;
      if (_registrationOtpAttempts >= maximumVerificationAttempts) {
        _registrationOtpBlockedUntil = DateTime.now().add(rateLimitDuration);
        _registrationOtpAttempts = 0;
        return const AuthOtpVerificationResult.rateLimited(
          retryAfter: rateLimitDuration,
        );
      }
    }

    return const AuthOtpVerificationResult.invalid();
  }

  static Future<AuthOtpResendResult> _resendOtp({
    required String email,
    required bool isRecovery,
  }) async {
    _ensureDebugMode();
    await Future<void>.delayed(otpResendDelay);

    final identifier = email.trim().toLowerCase();
    if (identifier == 'otp_timeout@fixback.test') {
      throw TimeoutException('Debug OTP resend timeout.');
    }

    if (identifier == 'otp_rate_limit@fixback.test' ||
        identifier == 'recovery_rate_limit@fixback.test') {
      return const AuthOtpResendResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    final blockedUntil = isRecovery
        ? _recoveryResendBlockedUntil
        : _registrationResendBlockedUntil;
    final blocked = _remaining(blockedUntil);

    if (blocked != null) {
      return AuthOtpResendResult.rateLimited(retryAfter: blocked);
    }

    final resendCount = isRecovery ? _recoveryResends : _registrationResends;
    if (resendCount >= maximumResends) {
      final deadline = DateTime.now().add(rateLimitDuration);
      if (isRecovery) {
        _recoveryResendBlockedUntil = deadline;
      } else {
        _registrationResendBlockedUntil = deadline;
      }

      return const AuthOtpResendResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    if (isRecovery) {
      _recoveryResends++;
    } else {
      _registrationResends++;
    }

    return const AuthOtpResendResult.sent(cooldown: resendCooldown);
  }

  static Duration? _remaining(DateTime? deadline) {
    if (deadline == null) return null;
    final value = deadline.difference(DateTime.now());
    return value > Duration.zero ? value : null;
  }

  static void resetRegistration() {
    _registrationEmailAttempts = 0;
    _registrationEmailBlockedUntil = null;
    _registrationResends = 0;
    _registrationResendBlockedUntil = null;
    _registrationOtpAttempts = 0;
    _registrationOtpFailures = 0;
    _registrationOtpBlockedUntil = null;
  }

  static void resetForgotAccount() {
    _recoveryEmailAttempts = 0;
    _recoveryEmailBlockedUntil = null;
    _recoveryResends = 0;
    _recoveryResendBlockedUntil = null;
    _recoveryOtpAttempts = 0;
    _recoveryOtpFailures = 0;
    _recoveryOtpBlockedUntil = null;
    _currentUsername = initialUsername;
  }

  static void resetAll() {
    resetRegistration();
    resetForgotAccount();
  }

  static int get registrationOtpFailures => _registrationOtpFailures;
  static int get recoveryOtpFailures => _recoveryOtpFailures;
  static int get registrationResendCount => _registrationResends;
  static int get recoveryResendCount => _recoveryResends;

  static void _validateRecoveryGrant(String grant) {
    if (grant != recoveryGrant) {
      throw const ApiException(code: 'recovery_grant_expired', statusCode: 401);
    }
  }

  static void _ensureDebugMode() {
    if (!kDebugMode) {
      throw StateError(
        'Authentication debug fixtures are unavailable in release builds.',
      );
    }
  }
}
