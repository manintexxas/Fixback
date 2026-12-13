import 'package:flutter/foundation.dart';

enum RegistrationOtpDebugVerificationStatus {
  verified,
  invalid,
  expired,
  rateLimited,
}

class RegistrationOtpDebugVerificationResult {
  const RegistrationOtpDebugVerificationResult._({
    required this.status,
    this.retryAfter = Duration.zero,
  });

  const RegistrationOtpDebugVerificationResult.verified()
    : this._(status: RegistrationOtpDebugVerificationStatus.verified);

  const RegistrationOtpDebugVerificationResult.invalid()
    : this._(status: RegistrationOtpDebugVerificationStatus.invalid);

  const RegistrationOtpDebugVerificationResult.expired()
    : this._(status: RegistrationOtpDebugVerificationStatus.expired);

  const RegistrationOtpDebugVerificationResult.rateLimited({
    required Duration retryAfter,
  }) : this._(
         status: RegistrationOtpDebugVerificationStatus.rateLimited,
         retryAfter: retryAfter,
       );

  final RegistrationOtpDebugVerificationStatus status;
  final Duration retryAfter;
}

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
  static const int maximumVerificationAttempts = 5;

  static const Duration verificationDelay = Duration(milliseconds: 450);

  static const Duration resendDelay = Duration(milliseconds: 400);

  // Resend limiter state.
  static int _resendCount = 0;
  static DateTime? _resendBlockedUntil;

  // Verification limiter state.
  //
  // The window counter resets after its lockout expires.
  // The session total is retained until reset() is called.
  // Resending an OTP never changes either verification counter.
  static int _verificationAttemptsInWindow = 0;
  static int _totalVerificationFailures = 0;
  static DateTime? _verificationBlockedUntil;

  static int get totalVerificationFailures => _totalVerificationFailures;

  static int get verificationAttemptsInWindow => _verificationAttemptsInWindow;

  static int get resendAttempts => _resendCount;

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

  static Future<RegistrationOtpDebugVerificationResult> verify(
    String code,
  ) async {
    if (!kDebugMode) {
      throw StateError('Registration OTP verification is not connected.');
    }

    _synchronizeVerificationWindow();

    final existingBlock = _remainingDuration(_verificationBlockedUntil);

    if (existingBlock != null) {
      return RegistrationOtpDebugVerificationResult.rateLimited(
        retryAfter: existingBlock,
      );
    }

    await Future<void>.delayed(verificationDelay);

    _synchronizeVerificationWindow();

    final activeBlock = _remainingDuration(_verificationBlockedUntil);

    if (activeBlock != null) {
      return RegistrationOtpDebugVerificationResult.rateLimited(
        retryAfter: activeBlock,
      );
    }

    if (code == validCode) {
      return const RegistrationOtpDebugVerificationResult.verified();
    }

    if (code == expiredCode) {
      return const RegistrationOtpDebugVerificationResult.expired();
    }

    _verificationAttemptsInWindow++;
    _totalVerificationFailures++;

    if (_verificationAttemptsInWindow >= maximumVerificationAttempts) {
      _verificationBlockedUntil = DateTime.now().add(rateLimitDuration);

      // The active window is renewed after the cooldown.
      // The session total remains intact.
      _verificationAttemptsInWindow = 0;

      return const RegistrationOtpDebugVerificationResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    return const RegistrationOtpDebugVerificationResult.invalid();
  }

  static Future<RegistrationOtpDebugResendResult> resend() async {
    if (!kDebugMode) {
      throw StateError('Registration OTP resend is not connected.');
    }

    _synchronizeResendWindow();

    final existingBlock = _remainingDuration(_resendBlockedUntil);

    if (existingBlock != null) {
      return RegistrationOtpDebugResendResult.rateLimited(
        retryAfter: existingBlock,
      );
    }

    await Future<void>.delayed(resendDelay);

    _synchronizeResendWindow();

    final activeBlock = _remainingDuration(_resendBlockedUntil);

    if (activeBlock != null) {
      return RegistrationOtpDebugResendResult.rateLimited(
        retryAfter: activeBlock,
      );
    }

    if (_resendCount >= maximumResends) {
      _resendBlockedUntil = DateTime.now().add(rateLimitDuration);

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
