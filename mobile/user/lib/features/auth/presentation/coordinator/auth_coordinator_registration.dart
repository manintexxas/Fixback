part of 'auth_coordinator.dart';

extension _AuthCoordinatorRegistrationHandlers on _AuthCoordinatorState {
  void _handleSignUp() {
    if (_isSubmitting || _isRateLimited) return;

    if (_authView == _AuthView.registration ||
        _authView == _AuthView.registrationVerification ||
        _authView == _AuthView.registrationDetails) {
      return;
    }

    _dismissNotification();

    _registrationEmail = '';
    _registrationUsername = '';

    AuthDebugFixture.resetRegistration();

    _setCoordinatorState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationBack() {
    if (_authView != _AuthView.registration) return;

    _dismissNotification();

    _registrationEmail = '';
    _registrationUsername = '';

    AuthDebugFixture.resetRegistration();

    _setCoordinatorState(() {
      _authView = _AuthView.login;
    });
  }

  void _handleRegistrationEmailChanged(String email) {
    _registrationEmail = email;
  }

  void _handleRegistrationUsernameChanged(String username) {
    _registrationUsername = username;
  }

  void _handleRegistrationContinue(String email) {
    _dismissNotification();

    _setCoordinatorState(() {
      _registrationEmail = email.trim().toLowerCase();
      _authView = _AuthView.registrationVerification;
    });
  }

  void _handleRegistrationLayer2Back() {
    if (_authView != _AuthView.registrationVerification) {
      return;
    }

    _dismissNotification();

    _setCoordinatorState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationDiscard() {
    _dismissNotification();

    AuthDebugFixture.resetRegistration();

    _registrationEmail = '';
    _registrationUsername = '';

    _setCoordinatorState(() {
      _authView = _AuthView.login;
    });
  }

  void _handleRegistrationVerified() {
    if (_authView != _AuthView.registrationVerification) {
      return;
    }

    _dismissNotification();

    _setCoordinatorState(() {
      _authView = _AuthView.registrationDetails;
    });
  }

  void _handleRegistrationChangeEmail() {
    if (_authView != _AuthView.registrationDetails) {
      return;
    }

    _dismissNotification();

    _registrationEmail = '';

    AuthDebugFixture.resetRegistration();

    _setCoordinatorState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationSessionExpired() {
    if (_authView != _AuthView.registrationDetails) {
      return;
    }

    _dismissNotification();

    AuthDebugFixture.resetRegistration();

    _setCoordinatorState(() {
      _authView = _AuthView.registrationVerification;
    });
  }

  void _handleRegistrationNotification(AuthNotificationData notification) {
    _showNotification(
      title: notification.title,
      message: notification.message,
      tone: notification.tone,
    );
  }

  Future<void> _handleRegistrationAccountCreated() async {
    final controller = _coordinatorWidget.authController;

    if (controller == null) {
      throw StateError('The authentication service is not configured.');
    }

    if (kDebugMode && _coordinatorWidget.registrationAccountCreator == null) {
      controller.completeDebugRegistration();
      return;
    }

    await controller.restoreSession();

    if (controller.status != AuthStatus.signedIn) {
      throw StateError('The registration session could not be restored.');
    }
  }

  void _handleRegistrationRequestTimeout() {
    _showNotification(
      title: 'Request timed out',
      message: 'The server took too long to respond. Please try again.',
      tone: AuthNotificationTone.warning,
    );
  }
}
