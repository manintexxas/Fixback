import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_field_frame.dart';
import 'auth_method_button.dart';
import 'auth_password_field.dart';
import 'auth_text_link.dart';
import 'auth_username_field.dart';

enum LoginResult { success, invalidCredentials, tooManyActions, failure }

typedef LoginSubmitCallback = Future<LoginResult> Function(
  String username,
  String password,
);

class LoginForm extends StatefulWidget {
  const LoginForm({
    required this.onLogin,
    required this.onSignUp,
    required this.onForgotPassword,
    required this.onGoogleSignIn,
    required this.onAppleSignIn,
    this.isCompact = false,
    this.isLoading = false,
    this.isRateLimited = false,
    this.remainingSeconds = 0,
    super.key,
  });

  final LoginSubmitCallback onLogin;
  final VoidCallback onSignUp;
  final VoidCallback onForgotPassword;
  final VoidCallback onGoogleSignIn;
  final VoidCallback onAppleSignIn;

  final bool isCompact;
  final bool isLoading;
  final bool isRateLimited;
  final int remainingSeconds;

  @override
  State<LoginForm> createState() => LoginFormState();
}

class LoginFormState extends State<LoginForm> with TickerProviderStateMixin {
  static const Duration _resetPulseDuration = Duration(milliseconds: 220);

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

  bool get _canSubmit {
    return !widget.isLoading &&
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

  void _setRememberMe(bool value) {
    if (!mounted || widget.isLoading || widget.isRateLimited) {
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
    bool rebuild = true,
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

    if (rebuild) {
      setState(() {});
    }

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
    if (!mounted || widget.isRateLimited || widget.isLoading) {
      return;
    }

    setState(() {});
  }

  void _onPasswordChanged(String value) {
    if (!mounted || widget.isRateLimited || widget.isLoading) {
      return;
    }

    setState(() {});
  }

  void _togglePasswordVisibility() {
    if (!mounted || widget.isRateLimited || widget.isLoading) {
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

    try {
      result = await widget.onLogin(
        _usernameController.text.trim(),
        _passwordController.text,
      );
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
  }

  String _countdownLabel() {
    final minutes = widget.remainingSeconds ~/ 60;
    final seconds = widget.remainingSeconds % 60;

    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');

    return 'TRY AGAIN IN $mm:$ss';
  }

  Widget _buildRememberMeControl(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final enabled = !widget.isLoading && !widget.isRateLimited;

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

    final enabled = !widget.isLoading && !widget.isRateLimited;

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
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final inputsEnabled = !widget.isRateLimited && !widget.isLoading;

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
                absorbing: !inputsEnabled,
                child: AuthTextLink(
                  label: 'Forgot password?',
                  highlighted: widget.isRateLimited,
                  onPressed: widget.onForgotPassword,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          SizedBox(
            height: AuthFieldFrame.controlHeight,
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('login-submit'),
              onPressed: _canSubmit ? () => unawaited(_submit()) : null,
              style: FilledButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: theme.colorScheme.onPrimary,
                disabledBackgroundColor: Color.lerp(
                  colors.surfaceContainer,
                  theme.colorScheme.primary,
                  0.45,
                )!,
                disabledForegroundColor: theme.colorScheme.onPrimary,
                minimumSize: const Size.fromHeight(
                  AuthFieldFrame.controlHeight,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
                ),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: widget.isLoading
                    ? Row(
                        key: const ValueKey('login-loading'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary,
                            ),
                          ),
                          const SizedBox(width: FixbackSizes.space2),
                          Text(
                            'PLEASE WAIT',
                            style: FixbackTypography.labelLargeStyle.copyWith(
                              color: theme.colorScheme.onPrimary,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      )
                    : Text(
                        widget.isRateLimited ? _countdownLabel() : 'LOGIN',
                        key: ValueKey(
                          widget.isRateLimited
                              ? widget.remainingSeconds
                              : 'login-label',
                        ),
                        style: FixbackTypography.labelLargeStyle.copyWith(
                          color: theme.colorScheme.onPrimary,
                          letterSpacing: 0.5,
                        ),
                      ),
              ),
            ),
          ),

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
    final isEnabled = !widget.isRateLimited && !widget.isLoading;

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
