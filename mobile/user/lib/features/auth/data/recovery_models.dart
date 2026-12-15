class ForgotAccountCheckResult {
  const ForgotAccountCheckResult._(
    this.status, {
    this.retryAfter = Duration.zero,
    this.initialCooldown = const Duration(seconds: 30),
  });

  const ForgotAccountCheckResult.accountFound({
    Duration initialCooldown = const Duration(seconds: 30),
  }) : this._(
          ForgotAccountCheckStatus.accountFound,
          initialCooldown: initialCooldown,
        );

  const ForgotAccountCheckResult.accountNotFound()
      : this._(ForgotAccountCheckStatus.accountNotFound);

  const ForgotAccountCheckResult.rateLimited({required Duration retryAfter})
      : this._(ForgotAccountCheckStatus.rateLimited, retryAfter: retryAfter);

  final ForgotAccountCheckStatus status;
  final Duration retryAfter;
  final Duration initialCooldown;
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
  }) : rateLimited = false,
       retryAfter = Duration.zero;

  const AuthOtpResendResult.rateLimited({required this.retryAfter})
      : rateLimited = true,
        cooldown = Duration.zero,
        deliveryPending = false;

  final bool rateLimited;
  final Duration cooldown;
  final Duration retryAfter;
  final bool deliveryPending;
}
