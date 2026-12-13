import 'package:flutter/foundation.dart';

enum RegistrationOtpDebugVerificationResult { verified, invalid, expired }

class RegistrationOtpDebugResendResult {
  const RegistrationOtpDebugResendResult.sent({required this.cooldown})
    : rateLimited = false,
      retryAfter = Duration.zero;

  const RegistrationOtpDebugResendResult.rateLimited({required this.retryAfter})
    : rateLimited = true,
      cooldown = Duration.zero;

  final bool rateLimited;
  final Duration cooldown;
  final Duration retryAfter;
}

abstract final class RegistrationOtpDebugFixture {
  static const String validCode = '123456';
  static const String expiredCode = '000000';

  static const Duration initialCooldown = Duration(seconds: 30);

  static const Duration resendCooldown = Duration(seconds: 30);

  static const Duration rateLimitDuration = Duration(seconds: 60);

  static const int maximumResends = 2;

  static int _resendCount = 0;
  static DateTime? _blockedUntil;

  static void reset() {
    _resendCount = 0;
    _blockedUntil = null;
  }

  static Future<RegistrationOtpDebugVerificationResult> verify(
    String code,
  ) async {
    if (!kDebugMode) {
      throw StateError('Registration OTP verification is not connected.');
    }

    await Future<void>.delayed(const Duration(milliseconds: 450));

    if (code == validCode) {
      return RegistrationOtpDebugVerificationResult.verified;
    }

    if (code == expiredCode) {
      return RegistrationOtpDebugVerificationResult.expired;
    }

    return RegistrationOtpDebugVerificationResult.invalid;
  }

  static Future<RegistrationOtpDebugResendResult> resend() async {
    if (!kDebugMode) {
      throw StateError('Registration OTP resend is not connected.');
    }

    await Future<void>.delayed(const Duration(milliseconds: 400));

    final now = DateTime.now();
    final blockedUntil = _blockedUntil;

    if (blockedUntil != null) {
      final remaining = blockedUntil.difference(now);

      if (remaining > Duration.zero) {
        return RegistrationOtpDebugResendResult.rateLimited(
          retryAfter: remaining,
        );
      }

      _blockedUntil = null;
      _resendCount = 0;
    }

    if (_resendCount >= maximumResends) {
      _blockedUntil = now.add(rateLimitDuration);

      return const RegistrationOtpDebugResendResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    _resendCount++;

    return const RegistrationOtpDebugResendResult.sent(
      cooldown: resendCooldown,
    );
  }
}
