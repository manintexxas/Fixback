enum RegistrationEmailCheckStatus {
  available,
  alreadyUsed,
  invalidFormat,
  invalidDomain,
  rateLimited,
}

class RegistrationEmailCheckResult {
  const RegistrationEmailCheckResult._(
    this.status, {
    this.retryAfter = Duration.zero,
    this.initialCooldown = Duration.zero,
    this.deliveryPending = false,
    this.deliveryFailed = false,
    this.deliveryRetryAfter = Duration.zero,
  });

  const RegistrationEmailCheckResult.available({
    Duration initialCooldown = Duration.zero,
    bool deliveryPending = false,
    bool deliveryFailed = false,
    Duration deliveryRetryAfter = Duration.zero,
  }) : this._(
         RegistrationEmailCheckStatus.available,
         initialCooldown: initialCooldown,
         deliveryPending: deliveryPending,
         deliveryFailed: deliveryFailed,
         deliveryRetryAfter: deliveryRetryAfter,
       );

  const RegistrationEmailCheckResult.alreadyUsed()
      : this._(RegistrationEmailCheckStatus.alreadyUsed);

  const RegistrationEmailCheckResult.invalidFormat()
      : this._(RegistrationEmailCheckStatus.invalidFormat);

  const RegistrationEmailCheckResult.invalidDomain()
      : this._(RegistrationEmailCheckStatus.invalidDomain);

  const RegistrationEmailCheckResult.rateLimited({
    required Duration retryAfter,
  }) : this._(
         RegistrationEmailCheckStatus.rateLimited,
         retryAfter: retryAfter,
       );

  final RegistrationEmailCheckStatus status;
  final Duration retryAfter;
  final Duration initialCooldown;
  final bool deliveryPending;
  final bool deliveryFailed;
  final Duration deliveryRetryAfter;
}
