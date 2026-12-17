import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../experience/data/experience_snapshot.dart';
import '../../activity/data/notification_api.dart';
import '../../activity/data/notification_models.dart';
import 'auth_account.dart';
import 'auth_session.dart';
import 'recovery_models.dart';
import 'registration_models.dart';

class AuthRepository {
  AuthRepository({
    required ApiClient apiClient,
    required FlutterSecureStorage secureStorage,
  }) : this._(apiClient, secureStorage);

  AuthRepository._(this._apiClient, this._secureStorage);

  static const String _sessionStorageKey = 'fixback.auth.session.v1';
  static const String _rememberMePreferenceKey =
      'fixback.auth.remember_me.preference.v1';

  final ApiClient _apiClient;
  final FlutterSecureStorage _secureStorage;

  Future<AuthSession>? _refreshInFlight;

  Future<bool> loadRememberMePreference() async {
    return await _secureStorage.read(key: _rememberMePreferenceKey) == 'true';
  }

  Future<void> saveRememberMePreference(bool value) {
    return _secureStorage.write(
      key: _rememberMePreferenceKey,
      value: value ? 'true' : 'false',
    );
  }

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

    try {
      await saveRememberMePreference(rememberMe);
    } catch (_) {
      // A preference storage failure must not turn a successful API login
      // into a failed sign-in. The checkbox callback also persists changes.
    }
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
      return RegistrationEmailCheckResult.available(
        initialCooldown: _readResendCooldown(challenge),
        deliveryPending: challenge['delivery_pending'] == true,
        deliveryFailed: challenge['delivery_status'] == 'FAILED',
        deliveryRetryAfter: _readDeliveryRetryAfter(challenge),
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
          retryAfter: _otpRetryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<AuthOtpResendResult> loadRegistrationOtpState(String email) async {
    final response = await _apiClient.postJson(
      'v1/auth/registration/status',
      body: {'email': email},
    );
    return _readOtpDeliveryState(_readData(response));
  }

  Future<AuthOtpResendResult> resendRegistrationOtp(String email) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/registration/resend',
        body: {'email': email},
      );
      final data = _readData(response);
      return _readOtpDeliveryState(data);
    } on ApiException catch (error) {
      if (error.code == 'otp_resend_cooldown' ||
          error.code == 'otp_delivery_pending' ||
          error.code == 'otp_delivery_retry_cooldown' ||
          error.code == 'otp_resend_limit_reached' ||
          error.code == 'otp_challenge_locked') {
        return loadRegistrationOtpState(email);
      }
      if (error.isRateLimited) {
        return AuthOtpResendResult.rateLimited(
          retryAfter: _otpRetryAfter(error),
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

  Future<AuthAccount> loadCurrentAccount() async {
    final accessToken = await currentAccessToken();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }

    final response = await _apiClient.getJson(
      'v1/profile/me',
      bearerToken: accessToken,
    );
    return AuthAccount.fromApiResponse(response);
  }

  Future<ExperienceSnapshot> loadExperienceSnapshot() async {
    final accessToken = await currentAccessToken();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }

    final response = await _apiClient.getJson(
      'v1/experience/me',
      bearerToken: accessToken,
    );

    try {
      return ExperienceSnapshot.fromApiResponse(response);
    } on FormatException {
      throw const ApiException(code: 'invalid_server_response');
    }
  }

  NotificationApi get _notificationApi => NotificationApi(
    apiClient: _apiClient,
    accessTokenProvider: currentAccessToken,
  );

  Future<NotificationInbox> loadNotificationInbox() {
    return _notificationApi.loadInbox();
  }

  Future<void> markNotificationRead(String notificationID) {
    return _notificationApi.markRead(notificationID);
  }

  Future<int> markAllNotificationsRead() {
    return _notificationApi.markAllRead();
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
      return ForgotAccountCheckResult.accountFound(
        initialCooldown: _readResendCooldown(challenge),
        deliveryPending: challenge['delivery_pending'] == true,
        deliveryFailed: challenge['delivery_status'] == 'FAILED',
        deliveryRetryAfter: _readDeliveryRetryAfter(challenge),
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
          retryAfter: _otpRetryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<AuthOtpResendResult> loadAccountRecoveryOtpState(String email) async {
    final response = await _apiClient.postJson(
      'v1/auth/recovery/status',
      body: {'email': email},
    );
    return _readOtpDeliveryState(_readData(response));
  }

  Future<AuthOtpResendResult> resendAccountRecoveryOtp(String email) async {
    try {
      final response = await _apiClient.postJson(
        'v1/auth/recovery/resend',
        body: {'email': email},
      );
      final data = _readData(response);
      return _readOtpDeliveryState(data);
    } on ApiException catch (error) {
      if (error.code == 'otp_resend_cooldown' ||
          error.code == 'otp_delivery_pending' ||
          error.code == 'otp_delivery_retry_cooldown' ||
          error.code == 'otp_resend_limit_reached' ||
          error.code == 'otp_challenge_locked') {
        return loadAccountRecoveryOtpState(email);
      }
      if (error.isRateLimited) {
        return AuthOtpResendResult.rateLimited(
          retryAfter: _otpRetryAfter(error),
        );
      }
      rethrow;
    }
  }

  Future<RecoveryUsernameState> loadRecoveryUsername(
    String recoveryGrant,
  ) async {
    final response = await _apiClient.postJson(
      'v1/auth/recovery/current-username',
      body: {'recovery_grant': recoveryGrant},
    );
    final data = _readData(response);
    final username = data['username'];
    final serverNowRaw = data['server_now'];
    if (username is! String || username.isEmpty || serverNowRaw is! String) {
      throw const ApiException(code: 'invalid_server_response');
    }

    final serverNow = DateTime.tryParse(serverNowRaw);
    if (serverNow == null) {
      throw const ApiException(code: 'invalid_server_response');
    }

    final restricted = data['username_change_restricted'] == true;
    final availableAtRaw = data['username_change_available_at'];
    DateTime? availableAt;
    if (availableAtRaw is String) {
      availableAt = DateTime.tryParse(availableAtRaw);
    }
    if (restricted && availableAt == null) {
      throw const ApiException(code: 'invalid_server_response');
    }

    return RecoveryUsernameState(
      username: username,
      usernameChangeRestricted: restricted,
      usernameChangeAvailableAt: availableAt,
      serverNow: serverNow,
    );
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

  Duration _readDeliveryRetryAfter(Map<String, dynamic> data) {
    if (data['delivery_status'] != 'FAILED') {
      return Duration.zero;
    }

    final rawNow = data['server_now'];
    final rawRetry = data['retry_available_at'];
    if (rawNow is! String || rawRetry is! String) {
      return Duration.zero;
    }

    final serverNow = DateTime.tryParse(rawNow);
    final retryAvailableAt = DateTime.tryParse(rawRetry);
    if (serverNow == null || retryAvailableAt == null) {
      return Duration.zero;
    }

    final remaining = retryAvailableAt.difference(serverNow);
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  Duration _otpRetryAfter(ApiException error) {
    final seconds = (error.retryAfterSeconds ?? 60).clamp(1, 86400).toInt();
    return Duration(seconds: seconds);
  }

  AuthOtpResendResult _readOtpDeliveryState(Map<String, dynamic> data) {
    final rawResendsRemaining = data['resends_remaining'];
    final resendsRemaining = rawResendsRemaining is num
        ? rawResendsRemaining.toInt().clamp(0, 100000).toInt()
        : null;

    return AuthOtpResendResult.sent(
      cooldown: _readResendCooldown(data),
      deliveryPending: data['delivery_pending'] == true,
      deliveryFailed: data['delivery_status'] == 'FAILED',
      deliveryRetryAfter: _readDeliveryRetryAfter(data),
      resendsRemaining: resendsRemaining,
      challengeLocked: data['status'] == 'LOCKED',
      verificationRetryAfter: _readVerificationRetryAfter(data),
      resendRateLimitAfter: _readResendRateLimitAfter(data),
    );
  }

  Duration _readVerificationRetryAfter(Map<String, dynamic> data) {
    final rawNow = data['server_now'];
    final rawRetry = data['verification_retry_available_at'];
    if (rawNow is! String || rawRetry is! String) return Duration.zero;

    final serverNow = DateTime.tryParse(rawNow);
    final retryAvailableAt = DateTime.tryParse(rawRetry);
    if (serverNow == null || retryAvailableAt == null) return Duration.zero;

    final remaining = retryAvailableAt.difference(serverNow);
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  Duration _readResendRateLimitAfter(Map<String, dynamic> data) {
    final rawNow = data['server_now'];
    final rawRetry = data['resend_rate_limit_available_at'];
    if (rawNow is! String || rawRetry is! String) return Duration.zero;

    final serverNow = DateTime.tryParse(rawNow);
    final retryAvailableAt = DateTime.tryParse(rawRetry);
    if (serverNow == null || retryAvailableAt == null) return Duration.zero;

    final remaining = retryAvailableAt.difference(serverNow);
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  Duration _readResendCooldown(Map<String, dynamic> data) {
    // A queued or failed delivery does not start the resend cooldown.
    // Only a successfully delivered OTP may start that countdown.
    if (data['delivery_pending'] == true ||
        data['countdown_started'] != true) {
      return Duration.zero;
    }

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
    return Duration.zero;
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
