class ForgotAccountCheckResult {
  const ForgotAccountCheckResult._(
    this.status, {
    this.retryAfter = Duration.zero,
    this.initialCooldown = Duration.zero,
    this.deliveryPending = false,
    this.deliveryFailed = false,
    this.deliveryRetryAfter = Duration.zero,
  });

  const ForgotAccountCheckResult.accountFound({
    Duration initialCooldown = Duration.zero,
    bool deliveryPending = false,
    bool deliveryFailed = false,
    Duration deliveryRetryAfter = Duration.zero,
  }) : this._(
          ForgotAccountCheckStatus.accountFound,
          initialCooldown: initialCooldown,
          deliveryPending: deliveryPending,
          deliveryFailed: deliveryFailed,
          deliveryRetryAfter: deliveryRetryAfter,
        );

  const ForgotAccountCheckResult.accountNotFound()
      : this._(ForgotAccountCheckStatus.accountNotFound);

  const ForgotAccountCheckResult.rateLimited({required Duration retryAfter})
      : this._(ForgotAccountCheckStatus.rateLimited, retryAfter: retryAfter);

  final ForgotAccountCheckStatus status;
  final Duration retryAfter;
  final Duration initialCooldown;
  final bool deliveryPending;
  final bool deliveryFailed;
  final Duration deliveryRetryAfter;
}

class RecoveryUsernameState {
  const RecoveryUsernameState({
    required this.username,
    required this.usernameChangeRestricted,
    required this.usernameChangeAvailableAt,
    required this.serverNow,
  });

  final String username;
  final bool usernameChangeRestricted;
  final DateTime? usernameChangeAvailableAt;
  final DateTime serverNow;
}

enum ForgotAccountCheckStatus { accountFound, accountNotFound, rateLimited }

enum AuthOtpVerificationStatus { verified, invalid, expired, rateLimited, deliveryPending }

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

  const AuthOtpVerificationResult.deliveryPending()
      : this._(AuthOtpVerificationStatus.deliveryPending);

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
  const AuthOtpResendResult.sent({
    required this.cooldown,
    this.deliveryPending = false,
    this.deliveryFailed = false,
    this.deliveryRetryAfter = Duration.zero,
    this.resendsRemaining,
    this.challengeLocked = false,
    this.verificationRetryAfter = Duration.zero,
    this.resendRateLimitAfter = Duration.zero,
  }) : rateLimited = false,
       retryAfter = Duration.zero;

  const AuthOtpResendResult.rateLimited({required this.retryAfter})
      : rateLimited = true,
        cooldown = Duration.zero,
        deliveryPending = false,
        deliveryFailed = false,
        deliveryRetryAfter = Duration.zero,
        resendsRemaining = null,
        challengeLocked = false,
        verificationRetryAfter = Duration.zero,
        resendRateLimitAfter = retryAfter;

  final bool rateLimited;
  final Duration cooldown;
  final Duration retryAfter;
  final bool deliveryPending;
  final bool deliveryFailed;
  final Duration deliveryRetryAfter;
  final int? resendsRemaining;
  final bool challengeLocked;
  final Duration verificationRetryAfter;
  final Duration resendRateLimitAfter;

  bool get resendLimitReached => resendsRemaining == 0;
}
