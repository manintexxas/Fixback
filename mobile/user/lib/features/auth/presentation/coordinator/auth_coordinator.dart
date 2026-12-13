import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/application/auth_controller.dart';
import 'package:user/features/auth/presentation/debug/auth_debug_fixture.dart';
import 'package:user/features/auth/presentation/flows/login/pages/login_page.dart';
import 'package:user/features/auth/presentation/flows/login/widgets/login_form.dart';
import 'package:user/features/auth/presentation/flows/registration/layer1/registration_layer1_content.dart';
import 'package:user/features/auth/presentation/flows/registration/layer2/registration_layer2_content.dart';
import 'package:user/features/auth/presentation/flows/registration/layer3/registration_layer3_content.dart';
import 'package:user/features/auth/presentation/flows/forgot_account/layer1/forgot_account_layer1_content.dart';
import 'package:user/features/auth/presentation/flows/forgot_account/layer2/forgot_account_layer2_content.dart';
import 'package:user/features/auth/presentation/flows/forgot_account/layer3/forgot_account_layer3_content.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_ambient_background.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_flow_card.dart';




enum _AuthView {
  login,
  registration,
  registrationVerification,
  registrationDetails,
  forgotAccount,
  forgotAccountVerification,
  forgotAccountUpdate,
}

class AuthCoordinator extends StatefulWidget {
  const AuthCoordinator({
    this.authController,
    this.registrationAccountCreator,
    super.key,
  });

  final AuthController? authController;

  final RegistrationAccountCreator? registrationAccountCreator;

  @override
  State<AuthCoordinator> createState() => _AuthCoordinatorState();
}

class _AuthCoordinatorState extends State<AuthCoordinator> with WidgetsBindingObserver {
  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);

  static const Duration _successTransitionDelay = Duration(milliseconds: 900);

  final GlobalKey<LoginFormState> _loginFormKey = GlobalKey<LoginFormState>();

  final GlobalKey _authCardKey = GlobalKey();

  _AuthView _authView = _AuthView.login;

  _AuthView _forgotAccountReturnView = _AuthView.login;

  AuthNotificationData? _notification;

  bool _notificationVisible = false;
  bool _isRateLimited = false;
  bool _isSubmitting = false;
  bool _isLoginSuccess = false;

  int _remainingSeconds = 0;

  DateTime? _rateLimitUntil;

  Timer? _rateLimitTimer;
  Timer? _autoDismissTimer;
  Timer? _removeNotificationTimer;

  String _registrationEmail = '';
  String _registrationUsername = '';

  String _forgotAccountEmail = '';
  String _forgotAccountRecoveryGrant = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _handleAppResumed();
    }
  }

  void _handleAppResumed() {
    if (!mounted || !_isRateLimited) return;

    _restartRateLimitTicker();

    if (_isRateLimited) {
      _loginFormKey.currentState?.clearCredentials();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _rateLimitTimer?.cancel();
    _autoDismissTimer?.cancel();
    _removeNotificationTimer?.cancel();

    super.dispose();
  }

  Future<void> _ensureMinimumLoadingDuration(Stopwatch loadingClock) async {
    final remaining = _minimumLoadingDuration - loadingClock.elapsed;

    if (remaining > Duration.zero) {
      await Future<void>.delayed(remaining);
    }
  }

  void _showNotification({
    required String title,
    required String message,
    AuthNotificationTone tone = AuthNotificationTone.info,
  }) {
    _autoDismissTimer?.cancel();
    _removeNotificationTimer?.cancel();

    setState(() {
      _notification = AuthNotificationData(
        title: title,
        message: message,
        tone: tone,
      );

      _notificationVisible = true;
    });

    _autoDismissTimer = Timer(const Duration(seconds: 4), _dismissNotification);
  }

  void _handleInvalidCredentials() {
    _loginFormKey.currentState?.clearPassword();

    _showNotification(
      title: 'Invalid credentials',
      message: 'Your username or password is incorrect. Please try again.',
      tone: AuthNotificationTone.warning,
    );
  }

  void _dismissNotification() {
    _autoDismissTimer?.cancel();

    if (!_notificationVisible) return;

    setState(() {
      _notificationVisible = false;
    });

    _removeNotificationTimer?.cancel();

    _removeNotificationTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _notificationVisible) return;

      setState(() {
        _notification = null;
      });
    });
  }

  void _startRateLimitCountdown(int retryAfterSeconds) {
    _rateLimitTimer?.cancel();
    _autoDismissTimer?.cancel();
    _removeNotificationTimer?.cancel();

    final safeSeconds = retryAfterSeconds.clamp(1, 86400).toInt();

    final duration = Duration(seconds: safeSeconds);
    final deadline = DateTime.now().add(duration);

    _loginFormKey.currentState?.clearCredentials();

    setState(() {
      _isRateLimited = true;
      _rateLimitUntil = deadline;
      _remainingSeconds = safeSeconds;

      _notification = const AuthNotificationData(
        title: 'Too Many Attempts',
        message: 'Too many login attempts. Please wait before trying again.',
        tone: AuthNotificationTone.warning,
      );

      _notificationVisible = true;
    });

    _restartRateLimitTicker();

    _autoDismissTimer = Timer(const Duration(seconds: 4), _dismissNotification);
  }

  void _restartRateLimitTicker() {
    _rateLimitTimer?.cancel();

    _synchronizeRateLimit();

    if (!mounted || !_isRateLimited) return;

    _rateLimitTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _synchronizeRateLimit(),
    );
  }

  void _synchronizeRateLimit() {
    if (!mounted || !_isRateLimited) return;

    final deadline = _rateLimitUntil;

    if (deadline == null) {
      _finishRateLimit();
      return;
    }

    final remainingMilliseconds = deadline
        .difference(DateTime.now())
        .inMilliseconds;

    final remaining = remainingMilliseconds <= 0
        ? 0
        : (remainingMilliseconds + 999) ~/ 1000;

    if (remaining <= 0) {
      _finishRateLimit();
      return;
    }

    if (_remainingSeconds != remaining) {
      setState(() {
        _remainingSeconds = remaining;
      });
    }
  }

  void _finishRateLimit() {
    if (!mounted) return;

    _rateLimitTimer?.cancel();
    _rateLimitUntil = null;

    _loginFormKey.currentState?.clearCredentials();

    setState(() {
      _isRateLimited = false;
      _remainingSeconds = 0;
    });

    if (_notification?.title == 'Too Many Attempts') {
      _dismissNotification();
    }
  }

  Future<LoginResult> _handleLogin(String username, String password) async {
    if (_isSubmitting || _isRateLimited) {
      return LoginResult.failure;
    }

    final controller = widget.authController;

    if (controller == null) {
      _showNotification(
        title: 'Authentication unavailable',
        message: 'The authentication service is not configured.',
        tone: AuthNotificationTone.error,
      );

      return LoginResult.failure;
    }

    final loadingClock = Stopwatch()..start();

    setState(() {
      _isSubmitting = true;
      _isLoginSuccess = false;
    });

    var loginPrepared = false;

    try {
      if (kDebugMode && AuthDebugFixture.handlesLogin(username)) {
        await AuthDebugFixture.login(username: username, password: password);
        controller.prepareDebugLogin();
      } else {
        await controller.login(username: username, password: password);
      }

      loginPrepared = true;

      await _ensureMinimumLoadingDuration(loadingClock);

      if (!mounted) return LoginResult.success;

      setState(() {
        _isLoginSuccess = true;
      });

      _showNotification(
        title: 'Login successful',
        message: 'Welcome back! You have successfully signed in.',
        tone: AuthNotificationTone.success,
      );

      await Future<void>.delayed(_successTransitionDelay);

      return LoginResult.success;
    } on TimeoutException {
      await _ensureMinimumLoadingDuration(loadingClock);

      if (!mounted) return LoginResult.failure;

      _showNotification(
        title: 'Request timed out',
        message: 'The server took too long to respond. Please try again.',
        tone: AuthNotificationTone.warning,
      );

      return LoginResult.failure;
    } on ApiException catch (error) {
      await _ensureMinimumLoadingDuration(loadingClock);

      if (!mounted) return LoginResult.failure;

      if (error.isRateLimited || error.code == 'too_many_requests') {
        _startRateLimitCountdown(error.retryAfterSeconds ?? 1);

        return LoginResult.failure;
      }

      if (error.code == 'invalid_credentials' || error.statusCode == 401) {
        _handleInvalidCredentials();
        return LoginResult.failure;
      }

      if (error.isRequestTimeout) {
        _showNotification(
          title: 'Request timed out',
          message: 'The server took too long to respond. Please try again.',
          tone: AuthNotificationTone.warning,
        );

        return LoginResult.failure;
      }

      if (error.isNetworkFailure) {
        _showNotification(
          title: 'Connection problem',
          message: 'Unable to reach the server. Check your connection and try again.',
          tone: AuthNotificationTone.error,
        );

        return LoginResult.failure;
      }

      _showNotification(
        title: 'Login unavailable',
        message:
            'Unable to complete your login request. Please try again later.',
        tone: AuthNotificationTone.error,
      );

      return LoginResult.failure;
    } catch (_) {
      await _ensureMinimumLoadingDuration(loadingClock);

      if (mounted) {
        _showNotification(
          title: 'Login failed',
          message: 'An unexpected error occurred. Please try again.',
          tone: AuthNotificationTone.error,
        );
      }

      return LoginResult.failure;
    } finally {
      if (mounted && !loginPrepared) {
        setState(() {
          _isSubmitting = false;
          _isLoginSuccess = false;
        });
      }
    }
  }

  void _completeLogin() {
    widget.authController?.completeLogin();
  }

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

    setState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationBack() {
    if (_authView != _AuthView.registration) return;

    _dismissNotification();

    _registrationEmail = '';
    _registrationUsername = '';

    AuthDebugFixture.resetRegistration();

    setState(() {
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

    setState(() {
      _registrationEmail = email.trim().toLowerCase();
      _authView = _AuthView.registrationVerification;
    });
  }

  void _handleRegistrationLayer2Back() {
    if (_authView != _AuthView.registrationVerification) {
      return;
    }

    _dismissNotification();

    setState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationDiscard() {
    _dismissNotification();

    AuthDebugFixture.resetRegistration();

    _registrationEmail = '';
    _registrationUsername = '';

    setState(() {
      _authView = _AuthView.login;
    });
  }

  void _handleRegistrationVerified() {
    if (_authView != _AuthView.registrationVerification) {
      return;
    }

    _dismissNotification();

    setState(() {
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

    setState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationSessionExpired() {
    if (_authView != _AuthView.registrationDetails) {
      return;
    }

    _dismissNotification();

    AuthDebugFixture.resetRegistration();

    setState(() {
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
    final controller = widget.authController;

    if (controller == null) {
      throw StateError('The authentication service is not configured.');
    }

    if (kDebugMode && widget.registrationAccountCreator == null) {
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

  // Both Forgot Account entry points use this single route.
  void _openForgotAccount({
    required _AuthView returnView,
    String initialEmail = '',
  }) {
    if (_isSubmitting || _isRateLimited) return;

    _dismissNotification();

    _forgotAccountReturnView = returnView;
    _forgotAccountEmail = initialEmail.trim().toLowerCase();
    _forgotAccountRecoveryGrant = '';

    AuthDebugFixture.resetForgotAccount();

    setState(() {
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

    AuthDebugFixture.resetForgotAccount();

    setState(() {
      _authView = _forgotAccountReturnView;
    });
  }

  void _handleForgotAccountEmailChanged(String email) {
    _forgotAccountEmail = email;
  }

  // Forgot Account Layer 1 -> Forgot Account Layer 2.
  void _handleForgotAccountContinue(String email) {
    if (_authView != _AuthView.forgotAccount) return;

    _dismissNotification();

    _forgotAccountEmail = email.trim().toLowerCase();

    setState(() {
      _authView = _AuthView.forgotAccountVerification;
    });
  }

  // Forgot Account Layer 2 -> Forgot Account Layer 1.
  void _handleForgotAccountLayer2Back() {
    if (_authView != _AuthView.forgotAccountVerification) {
      return;
    }

    _dismissNotification();

    setState(() {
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

    AuthDebugFixture.resetForgotAccount();

    setState(() {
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

    setState(() {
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

    AuthDebugFixture.resetForgotAccount();

    setState(() {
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

    AuthDebugFixture.resetForgotAccount();

    setState(() {
      _authView = _AuthView.login;
    });
  }

  // Account Not Found -> Create Account -> Registration Layer 1.
  void _handleForgotAccountCreateAccount(String email) {
    if (_isSubmitting) return;

    _dismissNotification();

    _forgotAccountRecoveryGrant = '';

    AuthDebugFixture.resetForgotAccount();

    _registrationEmail = email.trim().toLowerCase();
    _registrationUsername = '';

    AuthDebugFixture.resetRegistration();

    setState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleForgotAccountRequestTimeout() {
    _handleRegistrationRequestTimeout();
  }

  void _handleGoogleSignIn() {
    if (_isSubmitting || _isRateLimited) return;

    _showNotification(
      title: 'Google sign-in',
      message: 'Google authentication is not connected yet.',
    );
  }

  void _handleAppleSignIn() {
    if (_isSubmitting || _isRateLimited) return;

    _showNotification(
      title: 'Apple sign-in',
      message: 'Apple authentication is not connected yet.',
    );
  }

  Widget _buildCurrentAuthContent({required bool isCompact}) {
    switch (_authView) {
      case _AuthView.login:
        return LoginPage(
          key: const ValueKey('auth-login-content'),
          isCompact: isCompact,
          formKey: _loginFormKey,
          isLoading: _isSubmitting,
          isSuccess: _isLoginSuccess,
          isRateLimited: _isRateLimited,
          remainingSeconds: _remainingSeconds,
          onLogin: _handleLogin,
          onLoginCompleted: _completeLogin,
          onSignUp: _handleSignUp,
          onForgotAccount: _handleForgotAccount,
          onGoogleSignIn: _handleGoogleSignIn,
          onAppleSignIn: _handleAppleSignIn,
        );

      case _AuthView.registration:
        return RegistrationLayer1Content(
          key: const ValueKey('auth-registration-layer-1'),
          isCompact: isCompact,
          cardAnchorKey: _authCardKey,
          initialEmail: _registrationEmail,
          onEmailChanged: _handleRegistrationEmailChanged,
          onBack: _handleRegistrationBack,
          onContinue: _handleRegistrationContinue,
          onForgotAccount: _handleRegistrationRecovery,
          onRequestTimeout: _handleRegistrationRequestTimeout,
        );

      case _AuthView.registrationVerification:
        return RegistrationLayer2Content(
          key: const ValueKey('auth-registration-layer-2'),
          email: _registrationEmail,
          isCompact: isCompact,
          cardAnchorKey: _authCardKey,
          onBack: _handleRegistrationLayer2Back,
          onDiscard: _handleRegistrationDiscard,
          onVerified: _handleRegistrationVerified,
          onRequestTimeout: _handleRegistrationRequestTimeout,
        );

      case _AuthView.registrationDetails:
        return RegistrationLayer3Content(
          key: const ValueKey('auth-registration-layer-3'),
          email: _registrationEmail,
          initialUsername: _registrationUsername,
          isCompact: isCompact,
          cardAnchorKey: _authCardKey,
          onUsernameChanged: _handleRegistrationUsernameChanged,
          onChangeEmail: _handleRegistrationChangeEmail,
          onDiscard: _handleRegistrationDiscard,
          onSessionExpired: _handleRegistrationSessionExpired,
          onNotification: _handleRegistrationNotification,
          createAccount: widget.registrationAccountCreator ??
              (kDebugMode ? AuthDebugFixture.createAccount : null),
          onAccountCreated: _handleRegistrationAccountCreated,
        );

      case _AuthView.forgotAccount:
        return ForgotAccountLayer1Content(
          key: const ValueKey('auth-forgot-account-layer-1'),
          isCompact: isCompact,
          cardAnchorKey: _authCardKey,
          initialEmail: _forgotAccountEmail,
          onEmailChanged: _handleForgotAccountEmailChanged,
          onBack: _handleForgotAccountBack,
          onContinue: _handleForgotAccountContinue,
          onCreateAccount: _handleForgotAccountCreateAccount,
          onRequestTimeout: _handleForgotAccountRequestTimeout,
        );

      case _AuthView.forgotAccountVerification:
        return ForgotAccountLayer2Content(
          key: const ValueKey('auth-forgot-account-layer-2'),
          email: _forgotAccountEmail,
          isCompact: isCompact,
          cardAnchorKey: _authCardKey,
          onBack: _handleForgotAccountLayer2Back,
          onExit: _handleForgotAccountExit,
          onVerified: _handleForgotAccountVerified,
          onRequestTimeout: _handleForgotAccountRequestTimeout,
        );

      case _AuthView.forgotAccountUpdate:
        return ForgotAccountLayer3Content(
          key: const ValueKey('auth-forgot-account-layer-3'),
          recoveryGrant: _forgotAccountRecoveryGrant,
          loadCurrentUsername:
              AuthDebugFixture.loadCurrentUsername,
          updateCredential: AuthDebugFixture.updateCredential,
          isCompact: isCompact,
          cardAnchorKey: _authCardKey,
          onExit: _handleForgotAccountUpdateExit,
          onCompleted: _handleForgotAccountUpdateCompleted,
          onNotification: _handleRegistrationNotification,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AuthAmbientBackground(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxHeight < 680;

                final horizontalPadding = constraints.maxWidth < 360
                    ? FixbackSizes.space3
                    : FixbackSizes.space4;

                final verticalPadding = isCompact
                    ? FixbackSizes.space2
                    : FixbackSizes.space4;

                final minimumContentHeight =
                    (constraints.maxHeight - verticalPadding * 2)
                        .clamp(0.0, double.infinity)
                        .toDouble();

                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: verticalPadding,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: minimumContentHeight,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: SizedBox(
                            width: double.infinity,
                            child: AuthFlowCard(
                              key: _authCardKey,
                              routeKey: _authView,
                              content: _buildCurrentAuthContent(
                                isCompact: isCompact,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: isCompact
                              ? FixbackSizes.space6
                              : FixbackSizes.space7,
                        ),
                        Text(
                          '© 2026 FIXBACK',
                          textAlign: TextAlign.center,
                          style: FixbackTypography.labelSmallStyle.copyWith(
                            color: colors.textSecondary,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (_notification != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: FixbackSizes.space3,
                        vertical: FixbackSizes.space2,
                      ),
                      child: AbsorbPointer(
                        absorbing: _isSubmitting,
                        child: AuthFloatingNotification(
                          key: ValueKey(_notification),
                          data: _notification!,
                          visible: _notificationVisible,
                          onDismiss: _dismissNotification,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}






