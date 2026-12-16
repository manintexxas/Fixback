import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:user/core/network/api_client.dart';
import 'package:user/features/auth/data/auth_repository.dart';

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
    repository = AuthRepository(
      apiClient: ApiClient(
        baseUri: Uri.parse('http://127.0.0.1:8080/'),
        client: MockClient((request) async {
          requests.add(request);
          return respond(request);
        }),
      ),
      secureStorage: FlutterSecureStorage(),
    );
  }

  test('registration resend limit is read from the backend challenge state', () async {
    createRepository((request) async {
      if (request.url.path == '/v1/auth/registration/resend') {
        return http.Response(
          jsonEncode({'error': 'otp_resend_limit_reached'}),
          409,
        );
      }

      expect(request.url.path, '/v1/auth/registration/status');
      return http.Response(
        jsonEncode({
          'data': {
            'status': 'PENDING',
            'resends_remaining': 0,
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

    final result = await repository.resendRegistrationOtp('person@example.test');

    expect(result.rateLimited, isFalse);
    expect(result.resendLimitReached, isTrue);
    expect(result.resendsRemaining, 0);
    expect(requests, hasLength(2));
  });

  test('registration status hydrates the persisted 60-second verification lock', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/registration/status');
      return http.Response(
        jsonEncode({
          'data': {
            'status': 'LOCKED',
            'resends_remaining': 0,
            'delivery_pending': false,
            'delivery_status': 'SENT',
            'server_now': '2026-12-16T10:00:00Z',
            'verification_retry_available_at': '2026-12-16T10:01:00Z',
          },
        }),
        200,
      );
    });

    final result = await repository.loadRegistrationOtpState('person@example.test');

    expect(result.challengeLocked, isTrue);
    expect(result.verificationRetryAfter, const Duration(seconds: 60));
  });

  test('recovery status hydrates the persisted 60-second verification lock', () async {
    createRepository((request) async {
      expect(request.url.path, '/v1/auth/recovery/status');
      return http.Response(
        jsonEncode({
          'data': {
            'status': 'LOCKED',
            'resends_remaining': 0,
            'delivery_pending': false,
            'delivery_status': 'SENT',
            'server_now': '2026-12-16T10:00:00Z',
            'verification_retry_available_at': '2026-12-16T10:01:00Z',
          },
        }),
        200,
      );
    });

    final result = await repository.loadAccountRecoveryOtpState('person@example.test');

    expect(result.challengeLocked, isTrue);
    expect(result.verificationRetryAfter, const Duration(seconds: 60));
  });

  test('recovery resend limit is read from the backend challenge state', () async {
    createRepository((request) async {
      if (request.url.path == '/v1/auth/recovery/resend') {
        return http.Response(
          jsonEncode({'error': 'otp_resend_limit_reached'}),
          409,
        );
      }

      expect(request.url.path, '/v1/auth/recovery/status');
      return http.Response(
        jsonEncode({
          'data': {
            'status': 'PENDING',
            'resends_remaining': 0,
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

    final result = await repository.resendAccountRecoveryOtp('person@example.test');

    expect(result.rateLimited, isFalse);
    expect(result.resendLimitReached, isTrue);
    expect(result.resendsRemaining, 0);
    expect(requests, hasLength(2));
  });
}
