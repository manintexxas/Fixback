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

enum _AuthView { login, registration }

class LoginPage extends StatefulWidget {
  const LoginPage({this.authController, super.key});

  final AuthController? authController;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);

  static const Duration _successTransitionDelay = Duration(milliseconds: 900);

  final GlobalKey<LoginFormState> _loginFormKey = GlobalKey<LoginFormState>();

  _AuthView _authView = _AuthView.login;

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
      message:
          'Your username or password is incorrect. '
          'Please try again.',
      tone: AuthNotificationTone.warning,
    );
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
        message:
            'Too many login attempts. '
            'Please wait before trying again.',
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

      if (!mounted) {
        return LoginResult.success;
      }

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
          message:
              'The server took too long to respond. '
              'Please try again.',
          tone: AuthNotificationTone.warning,
        );

        return LoginResult.failure;
      }

      if (error.isNetworkFailure) {
        _showNotification(
          title: 'Connection problem',
          message:
              'Unable to reach the server. '
              'Check your connection and try again.',
          tone: AuthNotificationTone.error,
        );

        return LoginResult.failure;
      }

      _showNotification(
        title: 'Login unavailable',
        message:
            'Unable to complete your login request. '
            'Please try again later.',
        tone: AuthNotificationTone.error,
      );

      return LoginResult.failure;
    } catch (_) {
      await _ensureMinimumLoadingDuration(loadingClock);

      if (mounted) {
        _showNotification(
          title: 'Login failed',
          message:
              'An unexpected error occurred. '
              'Please try again.',
          tone: AuthNotificationTone.error,
        );
      }

      return LoginResult.failure;
    } finally {
      // Keep the success state until LoginForm finishes autofill
      // and calls completeLogin().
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
    if (_authView == _AuthView.registration) return;

    _dismissNotification();

    setState(() {
      _authView = _AuthView.registration;
    });
  }

  void _handleRegistrationBack() {
    if (_authView != _AuthView.registration) return;

    _dismissNotification();

    setState(() {
      _authView = _AuthView.login;
    });
  }

  void _handleRegistrationContinue(String email) {
    _showNotification(
      title: 'Email verification is not connected yet',
      message:
          'The email format is valid. '
          'Email availability and verification will be connected '
          'after the registration interface is complete.',
      tone: AuthNotificationTone.info,
    );
  }

  void _handleForgotPassword() {
    if (_isSubmitting) return;

    _showNotification(
      title: 'Password recovery',
      message: 'Password recovery is not connected yet.',
    );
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
          onForgotPassword: _handleForgotPassword,
          onGoogleSignIn: _handleGoogleSignIn,
          onAppleSignIn: _handleAppleSignIn,
        );

      case _AuthView.registration:
        return RegistrationLayer1Content(
          key: const ValueKey('auth-registration-layer-1'),
          isCompact: isCompact,
          onBack: _handleRegistrationBack,
          onContinue: _handleRegistrationContinue,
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

class _AuthCard extends StatelessWidget {
  const _AuthCard({required this.view, required this.content});

  final _AuthView view;
  final Widget content;

  static const Duration _transitionDuration = Duration(milliseconds: 320);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final currentKey = ValueKey<_AuthView>(view);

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
        duration: _transitionDuration,
        curve: Curves.easeInOutCubic,
        alignment: Alignment.topCenter,
        clipBehavior: Clip.hardEdge,
        child: ClipRect(
          child: AnimatedSwitcher(
            duration: _transitionDuration,
            reverseDuration: _transitionDuration,
            layoutBuilder: (currentChild, previousChildren) {
              return Stack(
                alignment: Alignment.topCenter,
                clipBehavior: Clip.hardEdge,
                children: [
                  if (currentChild != null) currentChild,

                  for (final previousChild in previousChildren)
                    Positioned(top: 0, left: 0, right: 0, child: previousChild),
                ],
              );
            },
            transitionBuilder: (child, animation) {
              final isIncoming = child.key == currentKey;

              final incomingOffset = view == _AuthView.registration
                  ? const Offset(0.055, 0)
                  : const Offset(-0.055, 0);

              final initialOffset = isIncoming
                  ? incomingOffset
                  : Offset(-incomingOffset.dx, 0);

              final curvedAnimation = CurvedAnimation(
                parent: animation,
                curve: Curves.easeInOutCubic,
                reverseCurve: Curves.easeInOutCubic,
              );

              final slideAnimation = Tween<Offset>(
                begin: initialOffset,
                end: Offset.zero,
              ).animate(curvedAnimation);

              return FadeTransition(
                opacity: animation,
                child: SlideTransition(position: slideAnimation, child: child),
              );
            },
            child: KeyedSubtree(key: currentKey, child: content),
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
    required this.onForgotPassword,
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
  final VoidCallback onForgotPassword;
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
          opacity: isLoading ? 0.45 : 1,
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
            onForgotPassword: onForgotPassword,
            onGoogleSignIn: onGoogleSignIn,
            onAppleSignIn: onAppleSignIn,
          ),
        ),
      ],
    );
  }
}
