import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../../../../core/network/api_exception.dart';
import '../../application/auth_controller.dart';
import '../widgets/auth_ambient_background.dart';
import '../widgets/auth_brand_header.dart';
import '../widgets/auth_floating_notfication.dart';
import '../widgets/login_form.dart';
import '../widgets/registration_layer1_content.dart';
import '../widgets/registration_layer2_content.dart';
import '../widgets/registration_layer3_content.dart';
import '../widgets/registration_email_debug_fixture.dart';
import '../widgets/registration_otp_debug_fixture.dart';
import '../widgets/forgot_account_layer1_content.dart';
import '../widgets/forgot_account_layer2_content.dart';
import '../widgets/forgot_account_otp_debug_fixture.dart';
import '../widgets/forgot_account_layer3_content.dart';
import '../widgets/forgot_account_layer3_debug_fixture.dart';

enum _AuthView {
  login,
  registration,
  registrationVerification,
  registrationDetails,
  forgotAccount,
  forgotAccountVerification,
  forgotAccountUpdate,
}

class LoginPage extends StatefulWidget {
  const LoginPage({
    this.authController,
    this.registrationAccountCreator,
    super.key,
  });

  final AuthController? authController;

  final RegistrationAccountCreator? registrationAccountCreator;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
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
      await controller.login(username: username, password: password);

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

    RegistrationEmailDebugFixture.reset();
    RegistrationOtpDebugFixture.reset();

    setState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationBack() {
    if (_authView != _AuthView.registration) return;

    _dismissNotification();

    _registrationEmail = '';
    _registrationUsername = '';

    RegistrationEmailDebugFixture.reset();
    RegistrationOtpDebugFixture.reset();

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

    RegistrationEmailDebugFixture.reset();
    RegistrationOtpDebugFixture.reset();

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

    RegistrationEmailDebugFixture.reset();
    RegistrationOtpDebugFixture.reset();

    setState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationSessionExpired() {
    if (_authView != _AuthView.registrationDetails) {
      return;
    }

    _dismissNotification();

    RegistrationOtpDebugFixture.reset();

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

    ForgotAccountOtpDebugFixture.reset();
    ForgotAccountLayer3DebugFixture.reset();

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

    ForgotAccountOtpDebugFixture.reset();
    ForgotAccountLayer3DebugFixture.reset();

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

    ForgotAccountOtpDebugFixture.reset();
    ForgotAccountLayer3DebugFixture.reset();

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

    ForgotAccountOtpDebugFixture.reset();
    ForgotAccountLayer3DebugFixture.reset();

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

    ForgotAccountOtpDebugFixture.reset();
    ForgotAccountLayer3DebugFixture.reset();

    setState(() {
      _authView = _AuthView.login;
    });
  }

  // Account Not Found -> Create Account -> Registration Layer 1.
  void _handleForgotAccountCreateAccount(String email) {
    if (_isSubmitting) return;

    _dismissNotification();

    _forgotAccountRecoveryGrant = '';

    ForgotAccountOtpDebugFixture.reset();
    ForgotAccountLayer3DebugFixture.reset();

    _registrationEmail = email.trim().toLowerCase();
    _registrationUsername = '';

    RegistrationEmailDebugFixture.reset();
    RegistrationOtpDebugFixture.reset();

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
        return _LoginContent(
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
          createAccount: widget.registrationAccountCreator,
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
              ForgotAccountLayer3DebugFixture.loadCurrentUsername,
          updateCredential: ForgotAccountLayer3DebugFixture.updateCredential,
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
                            child: _AuthCard(
                              key: _authCardKey,
                              view: _authView,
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

class _AuthCard extends StatefulWidget {
  const _AuthCard({required this.view, required this.content, super.key});

  final _AuthView view;
  final Widget content;

  @override
  State<_AuthCard> createState() => _AuthCardState();
}

class _AuthCardState extends State<_AuthCard> {
  static const Duration _fadeOutDuration = Duration(milliseconds: 140);

  static const Duration _pauseAfterFadeOut = Duration(milliseconds: 80);

  static const Duration _resizeDuration = Duration(milliseconds: 240);

  static const Duration _pauseAfterResize = Duration(milliseconds: 80);

  static const Duration _fadeInDuration = Duration(milliseconds: 200);

  late _AuthView _displayedView;
  late Widget _displayedContent;

  bool _contentVisible = true;
  bool _transitionRunning = false;
  bool _transitionScheduled = false;

  int _transitionGeneration = 0;
  int _scheduleGeneration = 0;

  @override
  void initState() {
    super.initState();

    _displayedView = widget.view;
    _displayedContent = widget.content;
  }

  @override
  void didUpdateWidget(covariant _AuthCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.view != widget.view) {
      final targetView = widget.view;
      final targetContent = widget.content;
      final schedule = ++_scheduleGeneration;

      _transitionScheduled = true;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || schedule != _scheduleGeneration) {
          return;
        }

        _transitionScheduled = false;

        unawaited(
          _transitionToView(
            targetView: targetView,
            targetContent: targetContent,
          ),
        );
      });

      return;
    }

    if (!_transitionRunning &&
        !_transitionScheduled &&
        _displayedView == widget.view) {
      _displayedContent = widget.content;
    }
  }

  Future<void> _transitionToView({
    required _AuthView targetView,
    required Widget targetContent,
  }) async {
    final generation = ++_transitionGeneration;

    _transitionRunning = true;

    setState(() {
      _contentVisible = false;
    });

    await Future<void>.delayed(_fadeOutDuration);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    await Future<void>.delayed(_pauseAfterFadeOut);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    setState(() {
      _displayedView = targetView;
      _displayedContent = targetContent;
    });

    await Future<void>.delayed(_resizeDuration);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    await Future<void>.delayed(_pauseAfterResize);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    setState(() {
      _contentVisible = true;
    });

    await Future<void>.delayed(_fadeInDuration);

    if (!mounted || generation != _transitionGeneration) {
      return;
    }

    _transitionRunning = false;
  }

  @override
  void dispose() {
    _transitionGeneration++;
    _scheduleGeneration++;

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(FixbackSizes.space4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        border: Border.all(color: colors.borderSubtle, width: 1),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            blurRadius: 24,
            spreadRadius: -7,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: AnimatedSize(
        duration: _resizeDuration,
        curve: Curves.easeInOutCubic,
        alignment: Alignment.topCenter,
        clipBehavior: Clip.hardEdge,
        child: ClipRect(
          child: AnimatedOpacity(
            duration: _contentVisible ? _fadeInDuration : _fadeOutDuration,
            curve: _contentVisible ? Curves.easeOutCubic : Curves.easeInCubic,
            opacity: _contentVisible ? 1 : 0,
            child: KeyedSubtree(
              key: ValueKey<_AuthView>(_displayedView),
              child: _displayedContent,
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginContent extends StatelessWidget {
  const _LoginContent({
    required this.isCompact,
    required this.formKey,
    required this.isLoading,
    required this.isSuccess,
    required this.isRateLimited,
    required this.remainingSeconds,
    required this.onLogin,
    required this.onLoginCompleted,
    required this.onSignUp,
    required this.onForgotAccount,
    required this.onGoogleSignIn,
    required this.onAppleSignIn,
    super.key,
  });

  final bool isCompact;

  final GlobalKey<LoginFormState> formKey;

  final bool isLoading;
  final bool isSuccess;
  final bool isRateLimited;
  final int remainingSeconds;

  final LoginSubmitCallback onLogin;
  final VoidCallback onLoginCompleted;

  final VoidCallback onSignUp;
  final VoidCallback onForgotAccount;
  final VoidCallback onGoogleSignIn;
  final VoidCallback onAppleSignIn;

  ThemeData _buildActionTheme(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final primary = theme.colorScheme.primary;

    final overlayColor = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.pressed)) {
        return primary.withValues(alpha: 0.085);
      }

      if (states.contains(WidgetState.hovered)) {
        return primary.withValues(alpha: 0.045);
      }

      return Colors.transparent;
    });

    final actionShape = WidgetStateProperty.resolveWith<OutlinedBorder>((
      states,
    ) {
      final focused = states.contains(WidgetState.focused);

      return RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
        side: BorderSide(
          color: focused ? colors.borderSubtle : Colors.transparent,
          width: 1,
        ),
      );
    });

    return theme.copyWith(
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          overlayColor: overlayColor,
          splashFactory: NoSplash.splashFactory,
          shape: actionShape,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          opacity: isLoading ? 0.82 : 1,
          child: AuthBrandHeader(isCompact: isCompact),
        ),
        SizedBox(height: isCompact ? FixbackSizes.space2 : FixbackSizes.space3),
        Theme(
          data: _buildActionTheme(context),
          child: LoginForm(
            key: formKey,
            isLoading: isLoading,
            isSuccess: isSuccess,
            isRateLimited: isRateLimited,
            remainingSeconds: remainingSeconds,
            onLogin: onLogin,
            onLoginCompleted: onLoginCompleted,
            onSignUp: onSignUp,
            onForgotAccount: onForgotAccount,
            onGoogleSignIn: onGoogleSignIn,
            onAppleSignIn: onAppleSignIn,
          ),
        ),
      ],
    );
  }
}
