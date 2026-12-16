part of 'auth_coordinator.dart';

extension _AuthCoordinatorForgotAccountHandlers on _AuthCoordinatorState {
  // Both Forgot Account entry points use this single route.
  void _openForgotAccount({
    required _AuthView returnView,
    String initialEmail = '',
  }) {
    if (_isSubmitting) return;

    _dismissNotification();

    _forgotAccountReturnView = returnView;
    _forgotAccountEmail = initialEmail.trim().toLowerCase();
    _forgotAccountRecoveryGrant = '';
    _setCoordinatorState(() {
      _authView = _AuthView.forgotAccount;
    });
  }

  // Registration Layer 1:
  // Email Already Used -> Forgot Account Layer 1.
  void _handleRegistrationRecovery(String email) {
    _openForgotAccount(returnView: _AuthView.registration, initialEmail: email);
  }

  // Login Form:
  // Forgot account? -> Forgot Account Layer 1.
  void _handleForgotAccount() {
    _openForgotAccount(returnView: _AuthView.login);
  }

  // Forgot Account Layer 1 -> original entry point.
  void _handleForgotAccountBack() {
    if (_authView != _AuthView.forgotAccount) return;

    _dismissNotification();

    _forgotAccountRecoveryGrant = '';
    if (widget.closeWhenRecoveryEnds) {
      Navigator.of(context).maybePop();
      return;
    }
    _setCoordinatorState(() {
      _authView = _forgotAccountReturnView;
    });
  }

  void _handleForgotAccountEmailChanged(String email) {
    _forgotAccountEmail = email;
  }

  // Forgot Account Layer 1 -> Forgot Account Layer 2.
  void _handleForgotAccountContinue(
    String email,
    Duration initialCooldown,
    bool deliveryPending,
    bool deliveryFailed,
    Duration deliveryRetryAfter,
  ) {
    if (_authView != _AuthView.forgotAccount) return;

    _dismissNotification();

    _forgotAccountEmail = email.trim().toLowerCase();
    _forgotAccountInitialCooldown = initialCooldown;
    _forgotAccountInitialDeliveryPending = deliveryPending;
    _forgotAccountInitialDeliveryFailed = deliveryFailed;
    _forgotAccountInitialDeliveryRetryAfter = deliveryRetryAfter;

    _setCoordinatorState(() {
      _authView = _AuthView.forgotAccountVerification;
    });
  }

  // Forgot Account Layer 2 -> Forgot Account Layer 1.
  void _handleForgotAccountLayer2Back() {
    if (_authView != _AuthView.forgotAccountVerification) {
      return;
    }

    _dismissNotification();

    _setCoordinatorState(() {
      _authView = _AuthView.forgotAccount;
    });
  }

  // Exit the complete recovery flow from Layer 2.
  void _handleForgotAccountExit() {
    if (_authView != _AuthView.forgotAccountVerification) {
      return;
    }

    _dismissNotification();

    _forgotAccountRecoveryGrant = '';
    if (widget.closeWhenRecoveryEnds) {
      Navigator.of(context).maybePop();
      return;
    }
    _setCoordinatorState(() {
      _authView = _forgotAccountReturnView;
    });
  }

  // Forgot Account Layer 2 -> Forgot Account Layer 3.
  void _handleForgotAccountVerified(String email, String recoveryGrant) {
    if (_authView != _AuthView.forgotAccountVerification) {
      return;
    }

    final normalizedGrant = recoveryGrant.trim();

    if (normalizedGrant.isEmpty) {
      _showNotification(
        title: 'Recovery unavailable',
        message: 'We could not start account recovery. Please try again.',
        tone: AuthNotificationTone.error,
      );
      return;
    }

    _dismissNotification();

    _forgotAccountEmail = email.trim().toLowerCase();
    _forgotAccountRecoveryGrant = normalizedGrant;

    _setCoordinatorState(() {
      _authView = _AuthView.forgotAccountUpdate;
    });
  }

  // Forgot Account Layer 3 exit.
  void _handleForgotAccountUpdateExit() {
    if (_authView != _AuthView.forgotAccountUpdate) {
      return;
    }

    _dismissNotification();

    _forgotAccountRecoveryGrant = '';
    if (widget.closeWhenRecoveryEnds) {
      Navigator.of(context).maybePop();
      return;
    }
    _setCoordinatorState(() {
      _authView = _forgotAccountReturnView;
    });
  }

  // Forgot Account Layer 3 completed.
  void _handleForgotAccountUpdateCompleted() {
    if (_authView != _AuthView.forgotAccountUpdate) {
      return;
    }

    _dismissNotification();

    _forgotAccountRecoveryGrant = '';
    _forgotAccountEmail = '';
    widget.onRecoveryCompleted?.call();
    if (widget.closeWhenRecoveryEnds) {
      Navigator.of(context).maybePop();
      return;
    }
    _setCoordinatorState(() {
      _authView = _AuthView.login;
    });
  }

  // Account Not Found -> Create Account -> Registration Layer 1.
  void _handleForgotAccountCreateAccount(String email) {
    if (_isSubmitting) return;
    if (widget.closeWhenRecoveryEnds) {
      Navigator.of(context).maybePop();
      return;
    }

    _dismissNotification();

    _forgotAccountRecoveryGrant = '';
    _registrationEmail = email.trim().toLowerCase();
    _registrationUsername = '';
    _setCoordinatorState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleForgotAccountRequestTimeout() {
    _handleRegistrationRequestTimeout();
  }
}


extension _AuthCoordinatorForgotAccountFailure on _AuthCoordinatorState {
  void _handleForgotAccountRequestFailure() {
    _showNotification(
      title: 'Account recovery unavailable',
      message: 'We could not complete this request. Please try again later.',
      tone: AuthNotificationTone.error,
    );
  }
}
