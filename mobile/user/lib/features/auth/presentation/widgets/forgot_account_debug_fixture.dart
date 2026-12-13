import 'package:flutter/foundation.dart';

enum ForgotAccountCheckStatus { accountFound, accountNotFound, rateLimited }

class ForgotAccountCheckResult {
  const ForgotAccountCheckResult._({
    required this.status,
    this.retryAfter = Duration.zero,
  });

  const ForgotAccountCheckResult.accountFound()
    : this._(status: ForgotAccountCheckStatus.accountFound);

  const ForgotAccountCheckResult.accountNotFound()
    : this._(status: ForgotAccountCheckStatus.accountNotFound);

  const ForgotAccountCheckResult.rateLimited({required Duration retryAfter})
    : this._(
        status: ForgotAccountCheckStatus.rateLimited,
        retryAfter: retryAfter,
      );

  final ForgotAccountCheckStatus status;
  final Duration retryAfter;
}

abstract final class ForgotAccountDebugFixture {
  static const String accountNotFoundEmail = 'not-found@fixback.test';

  static const Duration responseDelay = Duration(milliseconds: 420);

  static const Duration rateLimitDuration = Duration(seconds: 60);

  static const int maximumAttempts = 5;

  static int _attempts = 0;
  static DateTime? _blockedUntil;

  static void reset() {
    _attempts = 0;
    _blockedUntil = null;
  }

  static Future<ForgotAccountCheckResult> check(String email) async {
    if (!kDebugMode) {
      throw StateError('Forgot account verification is not connected.');
    }

    await Future<void>.delayed(responseDelay);

    final now = DateTime.now();
    final blockedUntil = _blockedUntil;

    if (blockedUntil != null) {
      final remaining = blockedUntil.difference(now);

      if (remaining > Duration.zero) {
        return ForgotAccountCheckResult.rateLimited(retryAfter: remaining);
      }

      _blockedUntil = null;
      _attempts = 0;
    }

    if (_attempts >= maximumAttempts) {
      _blockedUntil = now.add(rateLimitDuration);

      return const ForgotAccountCheckResult.rateLimited(
        retryAfter: rateLimitDuration,
      );
    }

    _attempts++;

    final normalizedEmail = email.trim().toLowerCase();

    if (normalizedEmail == accountNotFoundEmail) {
      return const ForgotAccountCheckResult.accountNotFound();
    }

    return const ForgotAccountCheckResult.accountFound();
  }
}
