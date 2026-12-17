import 'package:flutter/foundation.dart';

import '../../experience/data/experience_snapshot.dart';
import '../../activity/data/notification_models.dart';
import '../data/auth_account.dart';
import '../data/auth_repository.dart';
import '../data/auth_session.dart';
import '../data/recovery_models.dart';
import '../data/registration_models.dart';

enum AuthStatus { restoring, signedOut, loginPending, signedIn, unavailable }

class AuthController extends ChangeNotifier {
  AuthController({required AuthRepository repository}) : this._(repository);

  AuthController._(this._repository);

  final AuthRepository _repository;

  AuthStatus _status = AuthStatus.restoring;

  AuthSession? _session;
  AuthSession? _pendingSession;

  bool _isBusy = false;
  bool _rememberMe = false;

  AuthStatus get status => _status;

  AuthSession? get session => _session;

  bool get isBusy => _isBusy;

  bool get rememberMe => _rememberMe;

  Future<AuthAccount> loadCurrentAccount() {
    if (_status != AuthStatus.signedIn) {
      throw StateError('A signed-in account is required.');
    }
    return _repository.loadCurrentAccount();
  }

  Future<ExperienceSnapshot> loadExperienceSnapshot() {
    if (_status != AuthStatus.signedIn) {
      throw StateError('A signed-in account is required.');
    }
    return _repository.loadExperienceSnapshot();
  }

  Future<NotificationInbox> loadNotificationInbox() {
    if (_status != AuthStatus.signedIn) {
      throw StateError('A signed-in account is required.');
    }
    return _repository.loadNotificationInbox();
  }

  Future<void> markNotificationRead(String notificationID) {
    if (_status != AuthStatus.signedIn) {
      throw StateError('A signed-in account is required.');
    }
    return _repository.markNotificationRead(notificationID);
  }

  Future<int> markAllNotificationsRead() {
    if (_status != AuthStatus.signedIn) {
      throw StateError('A signed-in account is required.');
    }
    return _repository.markAllNotificationsRead();
  }

  Future<void> setRememberMePreference(bool value) async {
    _rememberMe = value;
    notifyListeners();
    // Preference persistence must never prevent authentication itself.
    try {
      await _repository.saveRememberMePreference(value);
    } catch (_) {
      // The in-memory selection remains available for this app process.
    }
  }

  Future<RegistrationEmailCheckResult> startRegistration(String email) {
    return _repository.startRegistration(email);
  }

  Future<AuthOtpVerificationResult> verifyRegistrationOtp(
    String email,
    String code,
  ) {
    return _repository.verifyRegistrationOtp(email, code);
  }

  Future<AuthOtpResendResult> loadRegistrationOtpState(String email) {
    return _repository.loadRegistrationOtpState(email);
  }

  Future<AuthOtpResendResult> resendRegistrationOtp(String email) {
    return _repository.resendRegistrationOtp(email);
  }

  Future<void> completeRegistration({
    required String email,
    required String registrationGrant,
    required String username,
    required String password,
    required bool rememberMe,
  }) async {
    if (_isBusy || _status == AuthStatus.loginPending) {
      throw StateError('Authentication operation is already running.');
    }
    _isBusy = true;
    notifyListeners();
    try {
      _session = await _repository.completeRegistration(
        email: email,
        registrationGrant: registrationGrant,
        username: username,
        password: password,
        rememberMe: rememberMe,
      );
      _pendingSession = null;
      _status = AuthStatus.signedIn;
    } catch (_) {
      _session = null;
      rethrow;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<ForgotAccountCheckResult> startAccountRecovery(String email) {
    return _repository.startAccountRecovery(email);
  }

  Future<AuthOtpVerificationResult> verifyAccountRecoveryOtp(
    String email,
    String code,
  ) {
    return _repository.verifyAccountRecoveryOtp(email, code);
  }

  Future<AuthOtpResendResult> loadAccountRecoveryOtpState(String email) {
    return _repository.loadAccountRecoveryOtpState(email);
  }

  Future<AuthOtpResendResult> resendAccountRecoveryOtp(String email) {
    return _repository.resendAccountRecoveryOtp(email);
  }

  Future<RecoveryUsernameState> loadRecoveryUsername(String recoveryGrant) {
    return _repository.loadRecoveryUsername(recoveryGrant);
  }

  Future<void> updateRecoveryCredentials({
    required String recoveryGrant,
    String? newUsername,
    String? newPassword,
  }) {
    return _repository.updateRecoveryCredentials(
      recoveryGrant: recoveryGrant,
      newUsername: newUsername,
      newPassword: newPassword,
    );
  }

  Future<void> restoreSession() async {
    if (_isBusy) return;

    _isBusy = true;
    _status = AuthStatus.restoring;
    _pendingSession = null;

    notifyListeners();

    try {
      try {
        _rememberMe = await _repository.loadRememberMePreference();
      } catch (_) {
        _rememberMe = false;
      }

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
    required bool rememberMe,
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
        rememberMe: rememberMe,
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

  void prepareDebugLogin() {
    if (!kDebugMode) {
      throw StateError('Debug authentication is unavailable in release builds.');
    }

    if (_isBusy || _status == AuthStatus.loginPending) {
      throw StateError('Authentication operation is already running.');
    }

    _pendingSession = _createDebugSession();
    _status = AuthStatus.loginPending;
    notifyListeners();
  }

  void completeDebugRegistration() {
    if (!kDebugMode) {
      throw StateError('Debug authentication is unavailable in release builds.');
    }

    if (_isBusy || _status == AuthStatus.loginPending) {
      throw StateError('Authentication operation is already running.');
    }

    _session = _createDebugSession();
    _pendingSession = null;
    _status = AuthStatus.signedIn;
    notifyListeners();
  }

  AuthSession _createDebugSession() {
    return AuthSession(
      accessToken: 'debug-access-token',
      refreshToken: 'debug-refresh-token',
      tokenType: 'Bearer',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      isDebugFixture: true,
    );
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
      if (_session?.isDebugFixture != true) {
        await _repository.logout();
      }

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
