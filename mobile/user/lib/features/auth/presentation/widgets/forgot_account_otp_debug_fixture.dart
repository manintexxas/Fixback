import 'package:flutter/foundation.dart';

import 'forgot_account_layer3_debug_fixture.dart';

enum ForgotAccountOtpVerificationStatus {
  verified,
  invalid,
  expired,
  rateLimited,
}

class ForgotAccountOtpVerificationResult {
  const ForgotAccountOtpVerificationResult._({
    required this.status,
    this.retryAfter = Duration.zero,
    this.recoveryGrant,
  });

  final String? recoveryGrant;

  const ForgotAccountOtpVerificationResult.verified({
    required String recoveryGrant,
  }) : this._(
         status: ForgotAccountOtpVerificationStatus.verified,
         recoveryGrant: recoveryGrant,
       );
       
  const ForgotAccountOtpVerificationResult.invalid()
    : this._(status: ForgotAccountOtpVerificationStatus.invalid);

  const ForgotAccountOtpVerificationResult.expired()
    : this._(status: ForgotAccountOtpVerificationStatus.expired);

  const ForgotAccountOtpVerificationResult.rateLimited({
    required Duration retryAfter,
  }) : this._(
         status: ForgotAccountOtpVerificationStatus.rateLimited,
         retryAfter: retryAfter,
       );

  final ForgotAccountOtpVerificationStatus status;
  final Duration retryAfter;
}

class ForgotAccountOtpResendResult {
  const ForgotAccountOtpResendResult.sent({required this.cooldown})
    : rateLimited = false,
      retryAfter = Duration.zero;

  const ForgotAccountOtpResendResult.rateLimited({required this.retryAfter})
    : rateLimited = true,
      cooldown = Duration.zero;

  final bool rateLimited;
  final Duration cooldown;
  final Duration retryAfter;
}

abstract final class ForgotAccountOtpDebugFixture {
  static const String validCode = '123456';
  static const String expiredCode = '000000';

  static const Duration initialCooldown = Duration(seconds: 30);
  static const Duration resendCooldown = Duration(seconds: 30);
  static const Duration rateLimitDuration = Duration(seconds: 60);

  static const Duration verificationDelay = Duration(milliseconds: 450);
  static const Duration resendDelay = Duration(milliseconds: 400);

  static const int maximumResends = 2;
  static const int maximumVerificationAttempts = 5;

  static int _resendCount = 0;
  static DateTime? _resendBlockedUntil;

  static int _verificationAttemptsInWindow = 0;
  static int _totalVerificationFailures = 0;
  static DateTime? _verificationBlockedUntil;

  static int get resendAttempts => _resendCount;

  static int get totalVerificationFailures => _totalVerificationFailures;

  static int get verificationAttemptsInWindow => _verificationAttemptsInWindow;

  static bool get isVerificationBlocked {
    final deadline = _verificationBlockedUntil;

    return deadline != null && deadline.isAfter(DateTime.now());
  }

  static bool get isResendBlocked {
    final deadline = _resendBlockedUntil;

    return deadline != null && deadline.isAfter(DateTime.now());
  }

  static void reset() {
    _resendCount = 0;
    _resendBlockedUntil = null;

    _verificationAttemptsInWindow = 0;
    _totalVerificationFailures = 0;
    _verificationBlockedUntil = null;
  }

  static Duration? _remainingDuration(DateTime? deadline) {
    if (deadline == null) return null;

    final remaining = deadline.difference(DateTime.now());

    if (remaining <= Duration.zero) return null;

    return remaining;
  }

  static void _synchronizeResendWindow() {
    final deadline = _resendBlockedUntil;

    if (deadline == null || deadline.isAfter(DateTime.now())) {
      return;
    }

    _resendBlockedUntil = null;
    _resendCount = 0;
  }

  static void _synchronizeVerificationWindow() {
    final deadline = _verificationBlockedUntil;

    if (deadline == null || deadline.isAfter(DateTime.now())) {
      return;
    }

    _verificationBlockedUntil = null;
    _verificationAttemptsInWindow = 0;
  }

  static Future<ForgotAccountOtpVerificationResult> verify(String code) async {
    if (!kDebugMode) {
      throw StateError('Forgot account OTP verification is not connected.');
    }

    _synchronizeVerificationWindow();

    final existingBlock = _remainingDuration(_verificationBlockedUntil);

    if (existingBlock != null) {
      return ForgotAccountOtpVerificationResult.rateLimited(
        retryAfter: existingBlock,
      );
    }

    await Future<void>.delayed(verificationDelay);

    _synchronizeVerificationWindow();

    final activeBlock = _remainingDuration(_verificationBlockedUntil);

    if (activeBlock != null) {
      return ForgotAccountOtpVerificationResult.rateLimited(
        retryAfter: activeBlock,
      );
    }

    if (code == validCode) {
      return const ForgotAccountOtpVerificationResult.verified(
        recoveryGrant: ForgotAccountLayer3DebugFixture.recoveryGrant,
      );
    }

    if (code == expiredCode) {
      return const ForgotAccountOtpVerificationResult.expired();
    }

    _verificationAttemptsInWindow++;
    _totalVerificationFailures++;

    if (_verificationAttemptsInWindow >= maximumVerificationAttempts) {
      _verificationBlockedUntil = DateTime.now().add(rateLimitDuration);

      _verificationAttemptsInWindow = 0;

      return const ForgotAccountOtpVerificationResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    return const ForgotAccountOtpVerificationResult.invalid();
  }

  static Future<ForgotAccountOtpResendResult> resend() async {
    if (!kDebugMode) {
      throw StateError('Forgot account OTP resend is not connected.');
    }

    _synchronizeResendWindow();

    final existingBlock = _remainingDuration(_resendBlockedUntil);

    if (existingBlock != null) {
      return ForgotAccountOtpResendResult.rateLimited(
        retryAfter: existingBlock,
      );
    }

    await Future<void>.delayed(resendDelay);

    _synchronizeResendWindow();

    final activeBlock = _remainingDuration(_resendBlockedUntil);

    if (activeBlock != null) {
      return ForgotAccountOtpResendResult.rateLimited(retryAfter: activeBlock);
    }

    if (_resendCount >= maximumResends) {
      _resendBlockedUntil = DateTime.now().add(rateLimitDuration);

      return const ForgotAccountOtpResendResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    _resendCount++;

    return const ForgotAccountOtpResendResult.sent(cooldown: resendCooldown);
  }
}
