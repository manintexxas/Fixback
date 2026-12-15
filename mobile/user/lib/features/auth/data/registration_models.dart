import 'recovery_models.dart';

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
    this.initialCooldown = const Duration(seconds: 30),
    this.deliveryPending = false,
  });

  const RegistrationEmailCheckResult.available({
    Duration initialCooldown = const Duration(seconds: 30),
    bool deliveryPending = false,
  }) : this._(
         RegistrationEmailCheckStatus.available,
         initialCooldown: initialCooldown,
         deliveryPending: deliveryPending,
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
}
