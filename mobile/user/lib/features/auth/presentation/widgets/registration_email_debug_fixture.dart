import 'package:flutter/foundation.dart';

enum RegistrationEmailCheckStatus {
  available,
  alreadyUsed,
  rateLimited,
}

class RegistrationEmailCheckResult {
  const RegistrationEmailCheckResult({
    required this.status,
    this.retryAfter = Duration.zero,
  });

  const RegistrationEmailCheckResult.available()
      : status = RegistrationEmailCheckStatus.available,
        retryAfter = Duration.zero;

  const RegistrationEmailCheckResult.alreadyUsed()
      : status = RegistrationEmailCheckStatus.alreadyUsed,
        retryAfter = Duration.zero;

  const RegistrationEmailCheckResult.rateLimited({
    required this.retryAfter,
  }) : status = RegistrationEmailCheckStatus.rateLimited;

  final RegistrationEmailCheckStatus status;
  final Duration retryAfter;
}

abstract final class RegistrationEmailDebugFixture {
  static const String alreadyUsedEmail = 'already-used@fixback.test';

  static const Duration responseDelay = Duration(milliseconds: 420);

  static const Duration rateLimitDuration = Duration(seconds: 60);

  static const int maximumValidationAttempts = 5;

  static int _validationAttempts = 0;
  static DateTime? _blockedUntil;

  static void reset() {
    _validationAttempts = 0;
    _blockedUntil = null;
  }

  static int get validationAttempts => _validationAttempts;

  static Future<RegistrationEmailCheckResult> check(String email) async {
    if (!kDebugMode) {
      throw StateError(
        'Registration email availability is not connected.',
      );
    }

    await Future<void>.delayed(responseDelay);

    final now = DateTime.now();
    final blockedUntil = _blockedUntil;

    if (blockedUntil != null) {
      final remaining = blockedUntil.difference(now);

      if (remaining > Duration.zero) {
        return RegistrationEmailCheckResult.rateLimited(
          retryAfter: remaining,
        );
      }

      _blockedUntil = null;
      _validationAttempts = 0;
    }

    if (_validationAttempts >= maximumValidationAttempts) {
      _blockedUntil = now.add(rateLimitDuration);

      return const RegistrationEmailCheckResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    _validationAttempts++;

    if (email.trim().toLowerCase() == alreadyUsedEmail) {
      return const RegistrationEmailCheckResult.alreadyUsed();
    }

    return const RegistrationEmailCheckResult.available();
  }
}