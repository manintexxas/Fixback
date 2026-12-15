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
    _registrationGrant = '';

    _setCoordinatorState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationBack() {
    if (_authView != _AuthView.registration) return;

    _dismissNotification();

    _registrationEmail = '';
    _registrationUsername = '';
    _registrationGrant = '';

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

  void _handleRegistrationContinue(
    String email,
    Duration initialCooldown,
    bool deliveryPending,
    bool deliveryFailed,
    Duration deliveryRetryAfter,
  ) {
    _dismissNotification();

    _setCoordinatorState(() {
      _registrationEmail = email.trim().toLowerCase();
      _registrationInitialCooldown = initialCooldown;
      _registrationInitialDeliveryPending = deliveryPending;
      _registrationInitialDeliveryFailed = deliveryFailed;
      _registrationInitialDeliveryRetryAfter = deliveryRetryAfter;
      _registrationGrant = '';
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

    _registrationEmail = '';
    _registrationUsername = '';
    _registrationGrant = '';

    _setCoordinatorState(() {
      _authView = _AuthView.login;
    });
  }

  void _handleRegistrationVerified(String registrationGrant) {
    if (_authView != _AuthView.registrationVerification) {
      return;
    }

    final normalizedGrant = registrationGrant.trim();
    if (normalizedGrant.isEmpty) {
      _showNotification(
        title: 'Registration unavailable',
        message: 'We could not verify this registration. Please try again.',
        tone: AuthNotificationTone.error,
      );
      return;
    }

    _dismissNotification();
    _registrationGrant = normalizedGrant;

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
    _registrationGrant = '';

    _setCoordinatorState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationSessionExpired() {
    if (_authView != _AuthView.registrationDetails) {
      return;
    }

    _dismissNotification();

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

    if (controller.status != AuthStatus.signedIn) {
      await controller.restoreSession();
    }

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
