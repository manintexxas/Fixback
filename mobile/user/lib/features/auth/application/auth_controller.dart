import 'package:flutter/foundation.dart';

import '../data/auth_repository.dart';
import '../data/auth_session.dart';

enum AuthStatus { restoring, signedOut, signedIn, unavailable }

class AuthController extends ChangeNotifier {
  AuthController({required this._repository});

  final AuthRepository _repository;

  AuthStatus _status = AuthStatus.restoring;
  AuthSession? _session;

  bool _isBusy = false;
  Object? _lastError;

  AuthStatus get status => _status;

  AuthSession? get session => _session;

  bool get isBusy => _isBusy;

  Object? get lastError => _lastError;

  Future<void> restoreSession() async {
    if (_isBusy) return;

    _isBusy = true;
    _status = AuthStatus.restoring;
    _lastError = null;

    notifyListeners();

    try {
      _session = await _repository.restoreSession();

      _status = _session == null ? AuthStatus.signedOut : AuthStatus.signedIn;
    } catch (error) {
      _session = null;
      _status = AuthStatus.unavailable;
      _lastError = error;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> login({
    required String username,
    required String password,
  }) async {
    if (_isBusy) {
      throw StateError('Authentication operation is already running.');
    }

    _isBusy = true;
    _lastError = null;

    notifyListeners();

    try {
      _session = await _repository.login(
        username: username,
        password: password,
      );

      _status = AuthStatus.signedIn;
    } catch (error) {
      _lastError = error;
      rethrow;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    if (_isBusy) return;

    _isBusy = true;
    _lastError = null;

    notifyListeners();

    try {
      await _repository.logout();

      _session = null;
      _status = AuthStatus.signedOut;
    } catch (error) {
      // Keep the local session when the server cannot confirm revocation.
      _lastError = error;
      rethrow;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _repository.dispose();
    super.dispose();
  }
}
