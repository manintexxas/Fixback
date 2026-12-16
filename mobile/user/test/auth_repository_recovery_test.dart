import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/data/auth_repository.dart';
import 'package:user/features/auth/data/recovery_models.dart';
import 'package:user/features/auth/data/registration_models.dart';

void main() {
  late AuthRepository repository;
  late List<http.Request> requests;

  setUp(() {
    requests = <http.Request>[];
  });

  tearDown(() {
    repository.dispose();
  });

  void createRepository(
    Future<http.Response> Function(http.Request request) respond,
  ) {
    final mockClient = MockClient((request) async {
      requests.add(request);
      return respond(request);
    });
    repository = AuthRepository(
      apiClient: ApiClient(
        baseUri: Uri.parse('http://127.0.0.1:8080/'),
        client: mockClient,
      ),
      secureStorage: FlutterSecureStorage(),
    );
  }

  test('registration start checks email and returns server OTP delivery state', () async {
    createRepository((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/auth/registration/start');
      expect(jsonDecode(request.body), {'email': 'new@example.test'});
      return http.Response(
        jsonEncode({
          'data': {
            'email_available': true,
            'challenge': {
              'delivery_pending': true,
              'delivery_status': 'QUEUED',
              'resend_cooldown_seconds': 30,
              'server_now': '2026-12-16T10:00:00Z',
            },
          },
        }),
        200,
      );
    });

    final result = await repository.startRegistration('new@example.test');

    expect(result.status, RegistrationEmailCheckStatus.available);
    expect(result.deliveryPending, isTrue);
    expect(result.initialCooldown, Duration.zero);
  });

  test('registration start keeps failed-delivery retry separate from resend cooldown', () async {
    createRepository((request) async {
      return http.Response(
        jsonEncode({
          'data': {
            'email_available': true,
            'challenge': {
              'delivery_pending': false,
              'delivery_status': 'FAILED',
              'countdown_started': false,
              'server_now': '2026-12-16T10:00:00Z',
              'retry_available_at': '2026-12-16T10:00:45Z',
            },
          },
        }),
        200,
      );
    });

    final result = await repository.startRegistration('new@example.test');

    expect(result.deliveryPending, isFalse);
    expect(result.deliveryFailed, isTrue);
    expect(result.initialCooldown, Duration.zero);
    expect(result.deliveryRetryAfter, const Duration(seconds: 45));
  });

  test('registration email conflict is returned without starting OTP', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/registration/start');
      return http.Response(
        jsonEncode({'data': {'email_available': false}}),
        200,
      );
    });

    final result = await repository.startRegistration('used@example.test');

    expect(result.status, RegistrationEmailCheckStatus.alreadyUsed);
    expect(requests, hasLength(1));
  });

  test('registration OTP verification returns the backend grant', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/registration/verify');
      expect(jsonDecode(request.body), {
        'email': 'new@example.test',
        'code': '654321',
      });
      return http.Response(
        jsonEncode({
          'data': {
            'registration_grant': 'rgr1_test-token',
            'expires_at': '2026-12-16T10:10:00Z',
            'server_now': '2026-12-16T10:00:00Z',
          },
        }),
        200,
      );
    });

    final result = await repository.verifyRegistrationOtp(
      'new@example.test',
      '654321',
    );

    expect(result.status, AuthOtpVerificationStatus.verified);
    expect(result.recoveryGrant, 'rgr1_test-token');
  });

  test('registration OTP verification maps brute-force lock to a 60-second rate limit', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/registration/verify');
      return http.Response(
        jsonEncode({
          'error': 'too_many_requests',
          'retry_after_seconds': 60,
        }),
        429,
      );
    });

    final result = await repository.verifyRegistrationOtp(
      'new@example.test',
      '111111',
    );

    expect(result.status, AuthOtpVerificationStatus.rateLimited);
    expect(result.retryAfter, const Duration(seconds: 60));
  });

  test('registration OTP verification distinguishes pending delivery', () async {
    createRepository((request) async {
      return http.Response(
        jsonEncode({'error': 'otp_delivery_pending'}),
        409,
      );
    });

    final result = await repository.verifyRegistrationOtp(
      'new@example.test',
      '654321',
    );

    expect(result.status, AuthOtpVerificationStatus.deliveryPending);
  });

  test('registration status reads the current delivery state', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/registration/status');
      expect(jsonDecode(request.body), {'email': 'new@example.test'});
      return http.Response(
        jsonEncode({
          'data': {
            'delivery_pending': false,
            'delivery_status': 'SENT',
            'countdown_started': true,
            'server_now': '2026-12-16T10:00:00Z',
            'resend_available_at': '2026-12-16T10:00:30Z',
          },
        }),
        200,
      );
    });

    final result = await repository.loadRegistrationOtpState('new@example.test');
    expect(result.rateLimited, isFalse);
    expect(result.deliveryPending, isFalse);
    expect(result.cooldown, const Duration(seconds: 30));
  });

  test('registration cooldown conflict returns status instead of rate limit', () async {
    createRepository((request) async {
      if (request.url.path == '/v1/auth/registration/resend') {
        return http.Response(jsonEncode({'error': 'otp_resend_cooldown'}), 409);
      }
      expect(request.url.path, '/v1/auth/registration/status');
      return http.Response(
        jsonEncode({
          'data': {
            'delivery_pending': false,
            'delivery_status': 'SENT',
            'countdown_started': true,
            'server_now': '2026-12-16T10:00:00Z',
            'resend_available_at': '2026-12-16T10:00:15Z',
          },
        }),
        200,
      );
    });

    final result = await repository.resendRegistrationOtp('new@example.test');
    expect(result.rateLimited, isFalse);
    expect(result.cooldown, const Duration(seconds: 15));
    expect(requests, hasLength(2));
  });

  test('registration resend reports delivery still queued', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/registration/resend');
      return http.Response(
        jsonEncode({
          'data': {
            'delivery_pending': true,
            'delivery_status': 'PROCESSING',
            'server_now': '2026-12-16T10:00:00Z',
            'resend_available_at': '2026-12-16T10:00:20Z',
          },
        }),
        200,
      );
    });

    final result = await repository.resendRegistrationOtp('new@example.test');

    expect(result.rateLimited, isFalse);
    expect(result.deliveryPending, isTrue);
    expect(result.cooldown, Duration.zero);
  });

  test('start recovery maps an existing account to the approved status', () async {
    createRepository((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/auth/recovery/start');
      expect(jsonDecode(request.body), {'email': 'person@example.test'});
      return http.Response(
        jsonEncode({
          'data': {
            'account_found': true,
            'challenge': {
              'resend_cooldown_seconds': 30,
              'countdown_started': true,
              'delivery_pending': false,
              'server_now': '2026-12-16T10:00:00Z',
              'resend_available_at': '2026-12-16T10:00:20Z',
            },
          },
        }),
        200,
      );
    });

    final result = await repository.startAccountRecovery('person@example.test');

    expect(result.status, ForgotAccountCheckStatus.accountFound);
    expect(result.initialCooldown, const Duration(seconds: 20));
  });

  test('recovery status reads the current delivery state', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/recovery/status');
      expect(jsonDecode(request.body), {'email': 'person@example.test'});
      return http.Response(
        jsonEncode({
          'data': {
            'delivery_pending': true,
            'delivery_status': 'PROCESSING',
            'countdown_started': false,
            'server_now': '2026-12-16T10:00:00Z',
          },
        }),
        200,
      );
    });

    final result = await repository.loadAccountRecoveryOtpState('person@example.test');
    expect(result.rateLimited, isFalse);
    expect(result.deliveryPending, isTrue);
    expect(result.cooldown, Duration.zero);
  });

  test('recovery resend returns delivery retry state without resend cooldown', () async {
    createRepository((request) async {
      return http.Response(
        jsonEncode({
          'data': {
            'delivery_pending': false,
            'delivery_status': 'FAILED',
            'countdown_started': false,
            'server_now': '2026-12-16T10:00:00Z',
            'retry_available_at': '2026-12-16T10:00:25Z',
          },
        }),
        200,
      );
    });

    final result = await repository.resendAccountRecoveryOtp('person@example.test');

    expect(result.rateLimited, isFalse);
    expect(result.deliveryPending, isFalse);
    expect(result.deliveryFailed, isTrue);
    expect(result.cooldown, Duration.zero);
    expect(result.deliveryRetryAfter, const Duration(seconds: 25));
  });

  test('start recovery maps an unknown account to not found', () async {
    createRepository((request) async {
      return http.Response(
        jsonEncode({'data': {'account_found': false}}),
        200,
      );
    });

    final result = await repository.startAccountRecovery('unknown@example.test');

    expect(result.status, ForgotAccountCheckStatus.accountNotFound);
  });

  test('OTP verification returns the server recovery grant', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/recovery/verify');
      expect(jsonDecode(request.body), {
        'email': 'person@example.test',
        'code': '123456',
      });
      return http.Response(
        jsonEncode({
          'data': {
            'recovery_grant': 'rcr1_test-token',
            'expires_at': '2026-12-16T10:10:00Z',
            'server_now': '2026-12-16T10:00:00Z',
          },
        }),
        200,
      );
    });

    final result = await repository.verifyAccountRecoveryOtp(
      'person@example.test',
      '123456',
    );

    expect(result.status, AuthOtpVerificationStatus.verified);
    expect(result.recoveryGrant, 'rcr1_test-token');
  });

  test('invalid OTP maps to the existing invalid result state', () async {
    createRepository((request) async {
      return http.Response(jsonEncode({'error': 'invalid_otp'}), 400);
    });

    final result = await repository.verifyAccountRecoveryOtp(
      'person@example.test',
      '111111',
    );

    expect(result.status, AuthOtpVerificationStatus.invalid);
  });

  test('recovery OTP verification maps brute-force lock to a 60-second rate limit', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/recovery/verify');
      return http.Response(
        jsonEncode({
          'error': 'too_many_requests',
          'retry_after_seconds': 60,
        }),
        429,
      );
    });

    final result = await repository.verifyAccountRecoveryOtp(
      'person@example.test',
      '111111',
    );

    expect(result.status, AuthOtpVerificationStatus.rateLimited);
    expect(result.retryAfter, const Duration(seconds: 60));
  });

  test('resend uses server timestamps to calculate cooldown', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/recovery/resend');
      return http.Response(
        jsonEncode({
          'data': {
            'countdown_started': true,
            'delivery_pending': false,
            'server_now': '2026-12-16T10:00:00Z',
            'resend_available_at': '2026-12-16T10:00:30Z',
          },
        }),
        200,
      );
    });

    final result = await repository.resendAccountRecoveryOtp('person@example.test');

    expect(result.rateLimited, isFalse);
    expect(result.cooldown, const Duration(seconds: 30));
  });

  test('credential read and update use the recovery grant', () async {
    createRepository((request) async {
      if (request.url.path == '/v1/auth/recovery/current-username') {
        expect(jsonDecode(request.body), {'recovery_grant': 'rcr1_test-token'});
        return http.Response(
          jsonEncode({
            'data': {
              'username': 'old_name',
              'username_change_restricted': true,
              'username_change_available_at': '2026-12-30T10:00:00Z',
              'server_now': '2026-12-16T10:00:00Z',
            },
          }),
          200,
        );
      }

      if (request.url.path == '/v1/auth/recovery/credentials') {
        expect(jsonDecode(request.body), {
          'recovery_grant': 'rcr1_test-token',
          'new_username': 'new_name',
          'new_password': 'NewPassword123!',
        });
        return http.Response(jsonEncode({'data': {'updated': true}}), 200);
      }

      return http.Response(jsonEncode({'error': 'unexpected_path'}), 404);
    });

    final username = await repository.loadRecoveryUsername('rcr1_test-token');
    expect(username.username, 'old_name');
    expect(username.usernameChangeRestricted, isTrue);
    expect(
      username.usernameChangeAvailableAt,
      DateTime.parse('2026-12-30T10:00:00Z'),
    );

    await repository.updateRecoveryCredentials(
      recoveryGrant: 'rcr1_test-token',
      newUsername: 'new_name',
      newPassword: 'NewPassword123!',
    );

    expect(requests, hasLength(2));
  });

  test('rate-limited resend maps retry-after metadata', () async {
    createRepository((request) async {
      return http.Response(
        jsonEncode({
          'error': 'too_many_requests',
          'retry_after_seconds': 45,
        }),
        429,
      );
    });

    final result = await repository.resendAccountRecoveryOtp('person@example.test');

    expect(result.rateLimited, isTrue);
    expect(result.retryAfter, const Duration(seconds: 45));
  });

  test('server failures remain API exceptions for floating notification handling', () async {
    createRepository((request) async {
      return http.Response(jsonEncode({'error': 'account_recovery_unavailable'}), 503);
    });

    await expectLater(
      repository.startAccountRecovery('person@example.test'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.statusCode,
          'status code',
          503,
        ),
      ),
    );
  });
}
