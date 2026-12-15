class ForgotAccountCheckResult {
  const ForgotAccountCheckResult._(
    this.status, [
    this.retryAfter = Duration.zero,
  ]);

  const ForgotAccountCheckResult.accountFound()
      : this._(ForgotAccountCheckStatus.accountFound);

  const ForgotAccountCheckResult.accountNotFound()
      : this._(ForgotAccountCheckStatus.accountNotFound);

  const ForgotAccountCheckResult.rateLimited({required Duration retryAfter})
      : this._(ForgotAccountCheckStatus.rateLimited, retryAfter);

  final ForgotAccountCheckStatus status;
  final Duration retryAfter;
}

enum ForgotAccountCheckStatus { accountFound, accountNotFound, rateLimited }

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

