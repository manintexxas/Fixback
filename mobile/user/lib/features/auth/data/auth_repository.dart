import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'auth_session.dart';
import 'recovery_models.dart';
import 'registration_models.dart';

class AuthRepository {
  AuthRepository({
    required ApiClient apiClient,
    required FlutterSecureStorage secureStorage,
  }) : _apiClient = apiClient,
       _secureStorage = secureStorage;

  static const String _sessionStorageKey = 'fixback.auth.session.v1';

  final ApiClient _apiClient;
  final FlutterSecureStorage _secureStorage;

  Future<AuthSession>? _refreshInFlight;

  Future<AuthSession> login({
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    final response = await _apiClient.postJson(
      'v1/auth/login',
      body: {
        'username': username,
        'password': password,
        'remember_me': rememberMe,
      },
    );

    final session = AuthSession.fromApiResponse(response);

    await _saveSession(session);

    return session;
  }

  Future<RegistrationEmailCheckResult> startRegistration(String email) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/registration/start',
        body: {'email': email},
      );
      final data = _readData(response);
      final emailAvailable = data['email_available'];
      if (emailAvailable is! bool) {
        throw const ApiException(code: 'invalid_server_response');
      }
      if (!emailAvailable) {
        return const RegistrationEmailCheckResult.alreadyUsed();
      }

      final challengeValue = data['challenge'];
      if (challengeValue is! Map) {
        throw const ApiException(code: 'invalid_server_response');
      }
      final challenge = Map<String, dynamic>.from(challengeValue);
      final rawCooldown = challenge['resend_cooldown_seconds'];
      final cooldown = Duration(
        seconds: (rawCooldown is num ? rawCooldown.toInt() : 30)
            .clamp(1, 3600)
            .toInt(),
      );
      return RegistrationEmailCheckResult.available(
        initialCooldown: _readResendCooldown(challenge, fallback: cooldown),
        deliveryPending: challenge['delivery_pending'] == true,
      );
    } on ApiException catch (error) {
      if (error.isRateLimited) {
        return RegistrationEmailCheckResult.rateLimited(
          retryAfter: _retryAfter(error),
        );
      }
      if (error.code == 'invalid_request' || error.statusCode == 400) {
        return const RegistrationEmailCheckResult.invalidFormat();
      }
      rethrow;
    }
  }

  Future<AuthOtpVerificationResult> verifyRegistrationOtp(
    String email,
    String code,
  ) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/registration/verify',
        body: {'email': email, 'code': code},
      );
      final data = _readData(response);
      final grant = data['registration_grant'];
      if (grant is! String || grant.trim().isEmpty) {
        throw const ApiException(code: 'invalid_server_response');
      }
      return AuthOtpVerificationResult.verified(recoveryGrant: grant);
    } on ApiException catch (error) {
      if (error.code == 'invalid_otp') {
        return const AuthOtpVerificationResult.invalid();
      }
      if (error.code == 'otp_delivery_pending') {
        return const AuthOtpVerificationResult.deliveryPending();
      }
      if (error.code == 'registration_grant_expired' ||
          error.code == 'otp_expired' ||
          error.statusCode == 410) {
        return const AuthOtpVerificationResult.expired();
      }
      if (error.isRateLimited) {
        return AuthOtpVerificationResult.rateLimited(
          retryAfter: _retryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<AuthOtpResendResult> resendRegistrationOtp(String email) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/registration/resend',
        body: {'email': email},
      );
      final data = _readData(response);
      return AuthOtpResendResult.sent(
        cooldown: _readResendCooldown(data),
        deliveryPending: data['delivery_pending'] == true,
      );
    } on ApiException catch (error) {
      if (error.isRateLimited) {
        return AuthOtpResendResult.rateLimited(
          retryAfter: _retryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<AuthSession> completeRegistration({
    required String email,
    required String registrationGrant,
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    final response = await _apiClient.postJson(
      'v1/auth/registration/complete',
      body: {
        'email': email,
        'registration_grant': registrationGrant,
        'username': username,
        'password': password,
        'remember_me': rememberMe,
      },
    );
    final session = AuthSession.fromApiResponse(response);
    await _saveSession(session);
    return session;
  }

  Future<AuthSession?> restoreSession() async {
    final storedSession = await _readSession();

    if (storedSession == null) {
      return null;
    }

    if (!storedSession.needsRefresh) {
      return storedSession;
    }

    try {
      return await _refreshSession(storedSession.refreshToken);
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _clearSession();
        return null;
      }

      rethrow;
    }
  }

  Future<AuthSession> refresh() async {
    final existingRefresh = _refreshInFlight;

    if (existingRefresh != null) {
      return existingRefresh;
    }

    final pendingRefresh = _refreshStoredSession();

    _refreshInFlight = pendingRefresh;

    try {
      return await pendingRefresh;
    } finally {
      if (identical(_refreshInFlight, pendingRefresh)) {
        _refreshInFlight = null;
      }
    }
  }

  Future<AuthSession> _refreshStoredSession() async {
    final storedSession = await _readSession();

    if (storedSession == null) {
      throw const ApiException(code: 'no_local_session', statusCode: 401);
    }

    return _refreshSession(storedSession.refreshToken);
  }

  Future<AuthSession> _refreshSession(String refreshToken) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/refresh',
        body: {'refresh_token': refreshToken},
      );

      final session = AuthSession.fromApiResponse(response);

      await _saveSession(session);

      return session;
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _clearSession();
      }

      rethrow;
    }
  }

  Future<String?> currentAccessToken() async {
    final session = await _readSession();

    if (session == null) {
      return null;
    }

    if (!session.needsRefresh) {
      return session.accessToken;
    }

    final refreshedSession = await refresh();

    return refreshedSession.accessToken;
  }

  Future<void> logout() async {
    final session = await _readSession();

    if (session == null) {
      await _clearSession();
      return;
    }

    // Keep local credentials until the backend confirms revocation.
    await _apiClient.postJson(
      'v1/auth/logout',
      body: {'refresh_token': session.refreshToken},
    );

    await _clearSession();
  }


  Future<ForgotAccountCheckResult> startAccountRecovery(String email) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/recovery/start',
        body: {'email': email},
      );
      final data = _readData(response);
      final accountFound = data['account_found'];
      if (accountFound is! bool) {
        throw const ApiException(code: 'invalid_server_response');
      }
      if (!accountFound) {
        return const ForgotAccountCheckResult.accountNotFound();
      }
      final challengeValue = data['challenge'];
      if (challengeValue is! Map) {
        throw const ApiException(code: 'invalid_server_response');
      }
      final challenge = Map<String, dynamic>.from(challengeValue);
      final rawCooldown = challenge['resend_cooldown_seconds'];
      final seconds = rawCooldown is num ? rawCooldown.toInt() : 30;
      final configuredCooldown = Duration(
        seconds: seconds.clamp(1, 3600).toInt(),
      );
      return ForgotAccountCheckResult.accountFound(
        initialCooldown: _readResendCooldown(
          challenge,
          fallback: configuredCooldown,
        ),
      );
    } on ApiException catch (error) {
      if (error.isRateLimited) {
        return ForgotAccountCheckResult.rateLimited(
          retryAfter: _retryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<AuthOtpVerificationResult> verifyAccountRecoveryOtp(
    String email,
    String code,
  ) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/recovery/verify',
        body: {'email': email, 'code': code},
      );
      final data = _readData(response);
      final grant = data['recovery_grant'];
      if (grant is! String || grant.trim().isEmpty) {
        throw const ApiException(code: 'invalid_server_response');
      }
      return AuthOtpVerificationResult.verified(recoveryGrant: grant);
    } on ApiException catch (error) {
      if (error.code == 'invalid_otp') {
        return const AuthOtpVerificationResult.invalid();
      }
      if (error.code == 'recovery_grant_expired' ||
          error.code == 'otp_expired' ||
          error.statusCode == 410) {
        return const AuthOtpVerificationResult.expired();
      }
      if (error.isRateLimited) {
        return AuthOtpVerificationResult.rateLimited(
          retryAfter: _retryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<AuthOtpResendResult> resendAccountRecoveryOtp(String email) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/recovery/resend',
        body: {'email': email},
      );
      final data = _readData(response);
      return AuthOtpResendResult.sent(
        cooldown: _readResendCooldown(data),
        deliveryPending: data['delivery_pending'] == true,
      );
    } on ApiException catch (error) {
      if (error.isRateLimited) {
        return AuthOtpResendResult.rateLimited(
          retryAfter: _retryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<String> loadRecoveryUsername(String recoveryGrant) async {
    final response = await _apiClient.postJson(
      'v1/auth/recovery/current-username',
      body: {'recovery_grant': recoveryGrant},
    );
    final data = _readData(response);
    final username = data['username'];
    if (username is! String || username.isEmpty) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return username;
  }

  Future<void> updateRecoveryCredentials({
    required String recoveryGrant,
    String? newUsername,
    String? newPassword,
  }) async {
    await _apiClient.postJson(
      'v1/auth/recovery/credentials',
      body: {
        'recovery_grant': recoveryGrant,
        'new_username': newUsername,
        'new_password': newPassword,
      },
    );
  }

  Map<String, dynamic> _readData(Map<String, dynamic> response) {
    final value = response['data'];
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    throw const ApiException(code: 'invalid_server_response');
  }

  Duration _retryAfter(ApiException error) {
    final seconds = (error.retryAfterSeconds ?? 30).clamp(1, 86400).toInt();
    return Duration(seconds: seconds);
  }

  Duration _readResendCooldown(
    Map<String, dynamic> data, {
    Duration fallback = const Duration(seconds: 30),
  }) {
    final rawNow = data['server_now'];
    final rawNext = data['resend_available_at'];
    if (rawNow is String && rawNext is String) {
      final serverNow = DateTime.tryParse(rawNow);
      final availableAt = DateTime.tryParse(rawNext);
      if (serverNow != null && availableAt != null) {
        final remaining = availableAt.difference(serverNow);
        return remaining > Duration.zero ? remaining : Duration.zero;
      }
    }
    return fallback;
  }

  Future<AuthSession?> _readSession() async {
    final raw = await _secureStorage.read(key: _sessionStorageKey);

    if (raw == null || raw.isEmpty) {
      return null;
    }

    try {
      return AuthSession.fromStorageJson(raw);
    } on FormatException {
      await _clearSession();
      return null;
    }
  }

  Future<void> _saveSession(AuthSession session) async {
    await _secureStorage.write(
      key: _sessionStorageKey,
      value: session.toStorageJson(),
    );
  }

  Future<void> _clearSession() {
    return _secureStorage.delete(key: _sessionStorageKey);
  }

  void dispose() {
    _apiClient.close();
  }
}
