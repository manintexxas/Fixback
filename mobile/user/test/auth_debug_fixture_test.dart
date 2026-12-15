import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/presentation/debug/auth_debug_fixture.dart';

void main() {
  setUp(AuthDebugFixture.resetAll);

  group('Login debug scenarios', () {
    test('success account accepts its documented password', () async {
      expect(AuthDebugFixture.handlesLogin('success'), isTrue);

      await AuthDebugFixture.login(
        username: 'success',
        password: 'Fixback123!',
      );
    });

    test('invalid credentials remain generic', () async {
      await expectLater(
        AuthDebugFixture.login(
          username: 'invalid_password',
          password: 'Anything123!',
        ),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'public error code',
            'invalid_credentials',
          ),
        ),
      );
    });

    test('rate limit account triggers a rate limit response', () async {
      await expectLater(
        AuthDebugFixture.login(username: 'rate_limit', password: 'Anything123!'),
        throwsA(isA<ApiException>().having((error) => error.isRateLimited, 'rate limited', isTrue)),
      );
    });

    test('timeout account throws a request timeout', () async {
      await expectLater(
        AuthDebugFixture.login(username: 'timeout', password: 'Anything123!'),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('Registration debug scenarios', () {
    test('email conflict is deterministic', () async {
      final result = await AuthDebugFixture.checkRegistrationEmail(
        'email_used@fixback.test',
      );

      expect(result.status, RegistrationEmailCheckStatus.alreadyUsed);
    });

    test('syntactically valid fixture address can trigger invalid-format response', () async {
      final result = await AuthDebugFixture.checkRegistrationEmail(
        'invalid_format@fixback.test',
      );

      expect(result.status, RegistrationEmailCheckStatus.invalidFormat);
    });

    test('email rate limit can be triggered by a fixture address', () async {
      final result = await AuthDebugFixture.checkRegistrationEmail(
        'rate_limit@fixback.test',
      );

      expect(result.status, RegistrationEmailCheckStatus.rateLimited);
    });

    test('valid OTP verifies Registration', () async {
      final result = await AuthDebugFixture.verifyRegistrationOtp(
        'available@fixback.test',
        AuthDebugFixture.otpValidCode,
      );

      expect(result.status, AuthOtpVerificationStatus.verified);
      expect(result.recoveryGrant, isNull);
    });

    test('expired OTP is distinguishable from an invalid OTP', () async {
      final result = await AuthDebugFixture.verifyRegistrationOtp(
        'available@fixback.test',
        AuthDebugFixture.otpExpiredCode,
      );

      expect(result.status, AuthOtpVerificationStatus.expired);
    });
  });

  group('Forgot Account debug scenarios', () {
    test('unknown account is reported as not found', () async {
      final result = await AuthDebugFixture.checkRecoveryAccount(
        'recovery_not_found@fixback.test',
      );

      expect(result.status, ForgotAccountCheckStatus.accountNotFound);
    });

    test('verified recovery OTP returns the recovery grant', () async {
      final result = await AuthDebugFixture.verifyRecoveryOtp(
        'recovery@fixback.test',
        AuthDebugFixture.otpValidCode,
      );

      expect(result.status, AuthOtpVerificationStatus.verified);
      expect(result.recoveryGrant, AuthDebugFixture.recoveryGrant);
    });

    test('credential update is applied to fixture memory', () async {
      await AuthDebugFixture.updateCredential(
        recoveryGrant: AuthDebugFixture.recoveryGrant,
        newUsername: 'recovered_user',
      );

      final username = await AuthDebugFixture.loadCurrentUsername(
        AuthDebugFixture.recoveryGrant,
      );

      expect(username.username, 'recovered_user');
    });
  });
}
