import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import 'auth_session.dart';

class AuthRepository {
  AuthRepository({
    required this._apiClient,
    required this._secureStorage,
  });

  static const String _sessionStorageKey = 'fixback.auth.session.v1';

  final ApiClient _apiClient;
  final FlutterSecureStorage _secureStorage;

  Future<AuthSession>? _refreshInFlight;

  Future<AuthSession> login({
    required String username,
    required String password,
  }) async {
    final response = await _apiClient.postJson(
      'v1/auth/login',
      body: {'username': username, 'password': password},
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
