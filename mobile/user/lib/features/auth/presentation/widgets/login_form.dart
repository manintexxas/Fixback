import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_field_frame.dart';
import 'auth_method_button.dart';
import 'auth_password_field.dart';
import 'auth_text_link.dart';
import 'auth_username_field.dart';

enum LoginResult { success, failure }

typedef LoginSubmitCallback = Future<LoginResult> Function(
  String username,
  String password,
);

class LoginForm extends StatefulWidget {
  const LoginForm({
    required this.onLogin,
    required this.onLoginCompleted,
    required this.onSignUp,
    required this.onForgotPassword,
    required this.onGoogleSignIn,
    required this.onAppleSignIn,
    this.isLoading = false,
    this.isSuccess = false,
    this.isRateLimited = false,
    this.remainingSeconds = 0,
    super.key,
  });

  final LoginSubmitCallback onLogin;
  final VoidCallback onLoginCompleted;

  final VoidCallback onSignUp;
  final VoidCallback onForgotPassword;
  final VoidCallback onGoogleSignIn;
  final VoidCallback onAppleSignIn;

  final bool isLoading;
  final bool isSuccess;
  final bool isRateLimited;
  final int remainingSeconds;

  @override
  State<LoginForm> createState() => LoginFormState();
}

class LoginFormState extends State<LoginForm> with TickerProviderStateMixin {
  static const Duration _resetPulseDuration = Duration(milliseconds: 220);

  static const Duration _buttonMorphDuration = Duration(milliseconds: 250);

  // Username state.
  final _usernameController = TextEditingController();
  final _usernameFocusNode = FocusNode();

  late final AnimationController _usernameResetController;
  late final Animation<double> _usernameResetPulse;

  bool _highlightUsernameReset = false;
  int _usernameResetGeneration = 0;

  // Password state.
  final _passwordController = TextEditingController();
  final _passwordFocusNode = FocusNode();

  late final AnimationController _passwordResetController;
  late final Animation<double> _passwordResetPulse;

  bool _highlightPasswordReset = false;
  bool _obscurePassword = true;

  int _passwordResetGeneration = 0;

  // Autofill is opt-in.
  bool _rememberMe = false;

  // Rate-limit transition state.
  Timer? _rateLimitLabelTimer;
  bool _showRateLimitLabel = true;

  bool get _canSubmit {
    return !widget.isLoading &&
        !widget.isSuccess &&
        !widget.isRateLimited &&
        _usernameController.text.trim().isNotEmpty &&
        _passwordController.text.length >= 8;
  }

  @override
  void initState() {
    super.initState();

    _usernameResetController = AnimationController(
      vsync: this,
      duration: _resetPulseDuration,
      reverseDuration: _resetPulseDuration,
    );

    _passwordResetController = AnimationController(
      vsync: this,
      duration: _resetPulseDuration,
      reverseDuration: _resetPulseDuration,
    );

    _usernameResetPulse = CurvedAnimation(
      parent: _usernameResetController,
      curve: Curves.easeInOut,
    );

    _passwordResetPulse = CurvedAnimation(
      parent: _passwordResetController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void didUpdateWidget(covariant LoginForm oldWidget) {
    super.didUpdateWidget(oldWidget);

    final wasMorphing = oldWidget.isLoading || oldWidget.isSuccess;

    final isMorphing = widget.isLoading || widget.isSuccess;

    if (!widget.isRateLimited) {
      _rateLimitLabelTimer?.cancel();
      _showRateLimitLabel = true;
      return;
    }

    // Wait until the compact button has expanded.
    if (wasMorphing && !isMorphing) {
      _rateLimitLabelTimer?.cancel();
      _showRateLimitLabel = false;

      _rateLimitLabelTimer = Timer(_buttonMorphDuration, () {
        if (!mounted || !widget.isRateLimited) return;

        setState(() {
          _showRateLimitLabel = true;
        });
      });
    }
  }

  void _setRememberMe(bool value) {
    if (!mounted ||
        widget.isLoading ||
        widget.isSuccess ||
        widget.isRateLimited) {
      return;
    }

    setState(() {
      _rememberMe = value;
    });

    if (!value) {
      TextInput.finishAutofillContext(shouldSave: false);
    }
  }

  void _clearCredentialsWithPulse({
    bool clearUsername = true,
    bool clearPassword = true,
  }) {
    if (!mounted) return;

    final hadUsername = clearUsername && _usernameController.text.isNotEmpty;

    final hadPassword = clearPassword && _passwordController.text.isNotEmpty;

    if (clearUsername) {
      _usernameResetGeneration++;

      _usernameResetController
        ..stop()
        ..value = 0;

      _usernameController.value = TextEditingValue.empty;
      _usernameFocusNode.unfocus();

      _highlightUsernameReset = hadUsername;
    }

    if (clearPassword) {
      _passwordResetGeneration++;

      _passwordResetController
        ..stop()
        ..value = 0;

      _passwordController.value = TextEditingValue.empty;
      _passwordFocusNode.unfocus();

      _obscurePassword = true;
      _highlightPasswordReset = hadPassword;
    }

    setState(() {});

    if (hadUsername) {
      unawaited(_playUsernameReset(_usernameResetGeneration));
    }

    if (hadPassword) {
      unawaited(_playPasswordReset(_passwordResetGeneration));
    }
  }

  Future<void> _playUsernameReset(int generation) async {
    try {
      await _usernameResetController.forward(from: 0).orCancel;
      await _usernameResetController.reverse().orCancel;
    } on TickerCanceled {
      return;
    }

    if (!mounted || generation != _usernameResetGeneration) {
      return;
    }

    setState(() {
      _highlightUsernameReset = false;
    });
  }

  Future<void> _playPasswordReset(int generation) async {
    try {
      await _passwordResetController.forward(from: 0).orCancel;
      await _passwordResetController.reverse().orCancel;
    } on TickerCanceled {
      return;
    }

    if (!mounted || generation != _passwordResetGeneration) {
      return;
    }

    setState(() {
      _highlightPasswordReset = false;
    });
  }

  // Invalid credentials: keep username and clear password only.
  void clearPassword() {
    _clearCredentialsWithPulse(clearUsername: false, clearPassword: true);
  }

  // Rate limit: clear both credentials and cancel autofill.
  void clearCredentials() {
    _rememberMe = false;

    TextInput.finishAutofillContext(shouldSave: false);

    _clearCredentialsWithPulse();
  }

  void _onUsernameChanged(String value) {
    if (!mounted ||
        widget.isRateLimited ||
        widget.isLoading ||
        widget.isSuccess) {
      return;
    }

    setState(() {});
  }

  void _onPasswordChanged(String value) {
    if (!mounted ||
        widget.isRateLimited ||
        widget.isLoading ||
        widget.isSuccess) {
      return;
    }

    setState(() {});
  }

  void _togglePasswordVisibility() {
    if (!mounted ||
        widget.isRateLimited ||
        widget.isLoading ||
        widget.isSuccess) {
      return;
    }

    setState(() {
      _obscurePassword = !_obscurePassword;
    });
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;

    FocusScope.of(context).unfocus();

    final shouldRemember = _rememberMe;
    var result = LoginResult.failure;

    final username = _usernameController.text.trim().toLowerCase();

    final password = _passwordController.text;

    try {
      result = await widget.onLogin(username, password);
    } catch (error, stackTrace) {
      debugPrint('Login submission failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      if (mounted) {
        TextInput.finishAutofillContext(
          shouldSave: shouldRemember && result == LoginResult.success,
        );
      }
    }

    // Complete authentication only after autofill has finished.
    if (!mounted || result != LoginResult.success) {
      return;
    }

    widget.onLoginCompleted();
  }

  Widget _buildCountdownLabel(BuildContext context) {
    final minutes = widget.remainingSeconds ~/ 60;
    final seconds = widget.remainingSeconds % 60;

    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');

    final colors = FixbackColors.of(context);

    final labelStyle = FixbackTypography.labelLargeStyle.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      color: colors.textSecondary,
      letterSpacing: 0.15,
    );

    final timerStyle = FixbackTypography.labelLargeStyle.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: colors.warning,
      letterSpacing: 0.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Semantics(
      label: 'Try again in $mm:$ss',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text('TRY AGAIN IN', style: labelStyle),
            const SizedBox(width: 8),
            _RollingDigit(digit: mm[0], style: timerStyle),
            const SizedBox(width: 2),
            _RollingDigit(digit: mm[1], style: timerStyle),
            const SizedBox(width: 2),
            Text(':', style: timerStyle),
            const SizedBox(width: 2),
            _RollingDigit(digit: ss[0], style: timerStyle),
            const SizedBox(width: 2),
            _RollingDigit(digit: ss[1], style: timerStyle),
          ],
        ),
      ),
    );
  }

  Widget _buildLoginButton(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final isMorphing = widget.isLoading || widget.isSuccess;

    final buttonBackground = widget.isRateLimited
        ? colors.warningContainer
        : theme.colorScheme.primary;

    final buttonForeground = widget.isRateLimited
        ? colors.textSecondary
        : theme.colorScheme.onPrimary;

    final disabledButtonBackground = widget.isRateLimited || isMorphing
        ? buttonBackground
        : Color.lerp(colors.surfaceContainer, theme.colorScheme.primary, 0.45)!;

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(
        isMorphing
            ? AuthFieldFrame.controlHeight / 2
            : FixbackSizes.radiusMedium,
      ),
    );

    Widget buttonContent;

    if (widget.isSuccess) {
      buttonContent = _SuccessCheckmark(
        key: const ValueKey('login-success'),
        color: theme.colorScheme.onPrimary,
      );
    } else if (widget.isLoading) {
      buttonContent = SizedBox(
        key: const ValueKey('login-loading'),
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 3.0,
          color: theme.colorScheme.onPrimary,
        ),
      );
    } else if (widget.isRateLimited && _showRateLimitLabel) {
      buttonContent = KeyedSubtree(
        key: const ValueKey('login-rate-limit'),
        child: _buildCountdownLabel(context),
      );
    } else if (widget.isRateLimited) {
      buttonContent = Icon(
        Icons.hourglass_empty_rounded,
        key: const ValueKey('login-rate-limit-expanding'),
        size: 18,
        color: colors.warning,
      );
    } else {
      buttonContent = Text(
        'LOGIN',
        key: const ValueKey('login-label'),
        style: FixbackTypography.labelLargeStyle.copyWith(
          color: theme.colorScheme.onPrimary,
          letterSpacing: 0.5,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Animate only between finite widths.
        final fullWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        final targetWidth = isMorphing
            ? AuthFieldFrame.controlHeight
            : fullWidth;

        return Align(
          alignment: Alignment.center,
          child: AnimatedContainer(
            duration: _buttonMorphDuration,
            curve: Curves.easeInOutCubic,
            width: targetWidth,
            height: AuthFieldFrame.controlHeight,
            child: FilledButton(
              key: const ValueKey('login-submit'),
              onPressed: _canSubmit ? () => unawaited(_submit()) : null,
              style: FilledButton.styleFrom(
                backgroundColor: buttonBackground,
                foregroundColor: buttonForeground,
                disabledBackgroundColor: disabledButtonBackground,
                disabledForegroundColor: buttonForeground,
                minimumSize: const Size.fromHeight(
                  AuthFieldFrame.controlHeight,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                elevation: 0,
                animationDuration: _buttonMorphDuration,
                shape: buttonShape,
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: buttonContent,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRememberMeControl(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final enabled =
        !widget.isLoading && !widget.isSuccess && !widget.isRateLimited;

    return Semantics(
      label: 'Remember me',
      checked: _rememberMe,
      enabled: enabled,
      child: InkWell(
        onTap: enabled ? () => _setRememberMe(!_rememberMe) : null,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOut,
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: _rememberMe
                      ? theme.colorScheme.primary
                      : Colors.transparent,
                  border: Border.all(
                    color: _rememberMe
                        ? theme.colorScheme.primary
                        : enabled
                        ? colors.borderSubtle
                        : theme.disabledColor,
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: _rememberMe
                    ? Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: theme.colorScheme.onPrimary,
                      )
                    : null,
              ),
              const SizedBox(width: 8),
              Text(
                'Remember me',
                style: FixbackTypography.bodySmallStyle.copyWith(
                  color: enabled ? colors.textSecondary : theme.disabledColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSignupLink(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final enabled =
        !widget.isLoading && !widget.isSuccess && !widget.isRateLimited;

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          "Don't have an account?",
          style: FixbackTypography.bodySmallStyle.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(width: 4),
        TextButton(
          onPressed: enabled ? widget.onSignUp : null,
          style: TextButton.styleFrom(
            foregroundColor: theme.colorScheme.primary,
            disabledForegroundColor: theme.disabledColor,
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          child: Text(
            'Sign up',
            style: FixbackTypography.labelLargeStyle.copyWith(
              color: enabled ? theme.colorScheme.primary : theme.disabledColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _rateLimitLabelTimer?.cancel();

    _usernameResetController.dispose();
    _passwordResetController.dispose();

    _usernameController.dispose();
    _passwordController.dispose();

    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inputsEnabled =
        !widget.isRateLimited && !widget.isLoading && !widget.isSuccess;

    final forgotPasswordEnabled = !widget.isLoading && !widget.isSuccess;

    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AuthUsernameField(
            placeholder: 'Enter your username',
            inputKey: const ValueKey('username-input'),
            controller: _usernameController,
            focusNode: _usernameFocusNode,
            textInputAction: TextInputAction.next,
            autofillHints: _rememberMe ? const [AutofillHints.username] : null,
            enabled: inputsEnabled,
            resetPulse: _highlightUsernameReset ? _usernameResetPulse : null,
            onChanged: _onUsernameChanged,
            onFieldSubmitted: (_) {
              if (inputsEnabled) {
                _passwordFocusNode.requestFocus();
              }
            },
          ),

          const SizedBox(height: 16),

          AuthPasswordField(
            placeholder: 'At least 8 character',
            inputKey: const ValueKey('password-input'),
            controller: _passwordController,
            focusNode: _passwordFocusNode,
            textInputAction: TextInputAction.done,
            autofillHints: _rememberMe ? const [AutofillHints.password] : null,
            obscureText: _obscurePassword,
            onToggleObscure: _togglePasswordVisibility,
            enabled: inputsEnabled,
            resetPulse: _highlightPasswordReset ? _passwordResetPulse : null,
            onChanged: _onPasswordChanged,
            onFieldSubmitted: (_) {
              if (inputsEnabled) {
                unawaited(_submit());
              }
            },
          ),

          const SizedBox(height: 12),

          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildRememberMeControl(context),
              const Spacer(),
              AbsorbPointer(
                absorbing: !forgotPasswordEnabled,
                child: AuthTextLink(
                  label: 'Forgot password?',
                  highlighted: widget.isRateLimited,
                  onPressed: widget.onForgotPassword,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          _buildLoginButton(context),

          const SizedBox(height: 20),

          _buildDivider(context),

          const SizedBox(height: 16),

          _buildAlternativeMethods(),

          const SizedBox(height: 16),

          _buildSignupLink(context),
        ],
      ),
    );
  }

  Widget _buildDivider(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Row(
      children: [
        Expanded(child: Divider(color: colors.borderSubtle, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space3),
          child: Text(
            'OR',
            style: FixbackTypography.labelSmallStyle.copyWith(
              color: colors.textSecondary,
              letterSpacing: 0.5,
            ),
          ),
        ),
        Expanded(child: Divider(color: colors.borderSubtle, height: 1)),
      ],
    );
  }

  Widget _buildAlternativeMethods() {
    final isEnabled =
        !widget.isRateLimited && !widget.isLoading && !widget.isSuccess;

    return Row(
      children: [
        Expanded(
          child: AuthMethodButton(
            label: 'Google',
            assetPath: 'assets/auth/google.png',
            semanticLabel: 'Continue with Google',
            onPressed: isEnabled ? widget.onGoogleSignIn : null,
          ),
        ),
        const SizedBox(width: FixbackSizes.space2),
        Expanded(
          child: AuthMethodButton(
            label: 'Apple',
            assetPath: 'assets/auth/apple.png',
            semanticLabel: 'Continue with Apple',
            onPressed: isEnabled ? widget.onAppleSignIn : null,
          ),
        ),
      ],
    );
  }
}

class _RollingDigit extends StatelessWidget {
  const _RollingDigit({required this.digit, required this.style});

  final String digit;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final currentKey = ValueKey<String>(digit);

    return SizedBox(
      width: 12,
      height: 22,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) {
            return Stack(
              alignment: Alignment.center,
              children: [...previousChildren, ?currentChild],
            );
          },
          transitionBuilder: (child, animation) {
            final isIncoming = child.key == currentKey;

            final startOffset = isIncoming
                ? const Offset(0, 1)
                : const Offset(0, -1);

            final curvedAnimation = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );

            final position = Tween<Offset>(
              begin: startOffset,
              end: Offset.zero,
            ).animate(curvedAnimation);

            return FadeTransition(
              opacity: animation,
              child: SlideTransition(position: position, child: child),
            );
          },
          child: Text(
            digit,
            key: currentKey,
            maxLines: 1,
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
      ),
    );
  }
}

class _SuccessCheckmark extends StatelessWidget {
  const _SuccessCheckmark({required this.color, super.key});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: CustomPaint(painter: _SuccessCheckmarkPainter(color)),
    );
  }
}

class _SuccessCheckmarkPainter extends CustomPainter {
  const _SuccessCheckmarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.76)
      ..lineTo(size.width * 0.84, size.height * 0.24);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SuccessCheckmarkPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
