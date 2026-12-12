import 'package:flutter/foundation.dart';

import '../data/auth_repository.dart';
import '../data/auth_session.dart';

enum AuthStatus { restoring, signedOut, loginPending, signedIn, unavailable }

class AuthController extends ChangeNotifier {
  AuthController({required this._repository});

  final AuthRepository _repository;

  AuthStatus _status = AuthStatus.restoring;

  AuthSession? _session;
  AuthSession? _pendingSession;

  bool _isBusy = false;

  AuthStatus get status => _status;

  AuthSession? get session => _session;

  bool get isBusy => _isBusy;

  Future<void> restoreSession() async {
    if (_isBusy) return;

    _isBusy = true;
    _status = AuthStatus.restoring;
    _pendingSession = null;

    notifyListeners();

    try {
      _session = await _repository.restoreSession();

      _status = _session == null ? AuthStatus.signedOut : AuthStatus.signedIn;
    } catch (_) {
      _session = null;
      _pendingSession = null;
      _status = AuthStatus.unavailable;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> login({
    required String username,
    required String password,
  }) async {
    if (_isBusy || _status == AuthStatus.loginPending) {
      throw StateError('Authentication operation is already running.');
    }

    _isBusy = true;
    _pendingSession = null;

    notifyListeners();

    try {
      _pendingSession = await _repository.login(
        username: username,
        password: password,
      );

      _status = AuthStatus.loginPending;
    } catch (_) {
      _pendingSession = null;
      rethrow;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void completeLogin() {
    final pendingSession = _pendingSession;

    if (_status != AuthStatus.loginPending || pendingSession == null) {
      throw StateError('No pending login session is available.');
    }

    _session = pendingSession;
    _pendingSession = null;
    _status = AuthStatus.signedIn;

    notifyListeners();
  }

  Future<void> logout() async {
    if (_isBusy) return;

    _isBusy = true;

    notifyListeners();

    try {
      await _repository.logout();

      _session = null;
      _pendingSession = null;
      _status = AuthStatus.signedOut;
    } catch (_) {
      // Keep the local session when the server cannot confirm revocation.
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
