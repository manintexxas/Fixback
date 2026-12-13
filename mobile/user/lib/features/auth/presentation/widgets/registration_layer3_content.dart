import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../../../../core/network/api_exception.dart';
import 'auth_anchored_dialog.dart';
import 'auth_brand_header.dart';
import 'auth_countdown_display.dart';
import 'auth_field_frame.dart';
import 'auth_floating_notfication.dart';
import 'auth_icon_action_button.dart';
import 'auth_morphing_button.dart';
import 'auth_registration_progress.dart';

typedef RegistrationAccountCreator = Future<void> Function({
  required String email,
  required String username,
  required String password,
});

class RegistrationLayer3Content extends StatefulWidget {
  const RegistrationLayer3Content({
    required this.email,
    required this.initialUsername,
    required this.onUsernameChanged,
    required this.onChangeEmail,
    required this.onDiscard,
    required this.onSessionExpired,
    required this.onNotification,
    required this.cardAnchorKey,
    this.createAccount,
    this.onAccountCreated,
    this.isCompact = false,
    super.key,
  });

  final String email;
  final String initialUsername;

  final ValueChanged<String> onUsernameChanged;
  final VoidCallback onChangeEmail;
  final VoidCallback onDiscard;
  final VoidCallback onSessionExpired;

  final ValueChanged<AuthNotificationData> onNotification;

  final GlobalKey cardAnchorKey;
  final RegistrationAccountCreator? createAccount;
  final Future<void> Function()? onAccountCreated;

  final bool isCompact;

  @override
  State<RegistrationLayer3Content> createState() =>
      _RegistrationLayer3ContentState();
}

enum _RegistrationExitAction { cancel, discard }

class _RegistrationLayer3ContentState extends State<RegistrationLayer3Content> {
  static const Duration _requestTimeout = Duration(seconds: 12);

  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);

  static const Duration _successHoldDuration = Duration(milliseconds: 900);

  static const Duration _dialogPause = Duration(milliseconds: 80);

  late final TextEditingController _emailController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _confirmPasswordController;

  final FocusNode _usernameFocusNode = FocusNode();
  final FocusNode _passwordFocusNode = FocusNode();
  final FocusNode _confirmPasswordFocusNode = FocusNode();

  String? _usernameError;
  String? _passwordError;
  String? _confirmPasswordError;

  bool _passwordObscure = true;
  bool _confirmPasswordObscure = true;

  bool _hasAttemptedSubmit = false;
  bool _isSubmitting = false;
  bool _isSuccess = false;

  bool _rateLimitDialogOpen = false;

  bool get _canCreateAccount {
    return _usernameController.text.isNotEmpty &&
        _passwordController.text.isNotEmpty &&
        _confirmPasswordController.text.isNotEmpty &&
        !_isSubmitting &&
        !_isSuccess;
  }

  double get _sectionGap {
    return widget.isCompact ? FixbackSizes.space3 : FixbackSizes.space4;
  }

  @override
  void initState() {
    super.initState();

    _emailController = TextEditingController(text: widget.email);
    _usernameController = TextEditingController(text: widget.initialUsername);
    _passwordController = TextEditingController();
    _confirmPasswordController = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant RegistrationLayer3Content oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.email != widget.email) {
      _emailController.text = widget.email;
    }

    if (oldWidget.initialUsername != widget.initialUsername &&
        _usernameController.text != widget.initialUsername) {
      _usernameController.text = widget.initialUsername;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();

    super.dispose();
  }

  String? _validateUsername(String value) {
    if (value.length < 3 || value.length > 30) {
      return 'Username must be between 3 and 30 characters.';
    }

    return null;
  }

  String? _validatePassword(String value) {
    if (value.length < 8) {
      return 'Password must be at least 8 characters.';
    }

    final hasUppercase = RegExp(r'[A-Z]').hasMatch(value);
    final hasLowercase = RegExp(r'[a-z]').hasMatch(value);
    final hasNumber = RegExp(r'[0-9]').hasMatch(value);
    final hasSymbol = RegExp(r'[^A-Za-z0-9\s]').hasMatch(value);

    if (!hasUppercase || !hasLowercase || !hasNumber || !hasSymbol) {
      return 'Include uppercase, lowercase, a number, and a symbol.';
    }

    return null;
  }

  String? _validateConfirmPassword() {
    if (_confirmPasswordController.text.isEmpty) {
      return null;
    }

    if (_confirmPasswordController.text != _passwordController.text) {
      return 'Passwords do not match.';
    }

    return null;
  }

  void _handleUsernameChanged(String value) {
    widget.onUsernameChanged(value);

    setState(() {
      if (_hasAttemptedSubmit || _usernameError != null) {
        _usernameError = _validateUsername(value);
      }
    });
  }

  void _handlePasswordChanged(String value) {
    setState(() {
      if (_hasAttemptedSubmit || _passwordError != null) {
        _passwordError = _validatePassword(value);
      }

      if (_hasAttemptedSubmit || _confirmPasswordError != null) {
        _confirmPasswordError = _validateConfirmPassword();
      }
    });
  }

  void _handleConfirmPasswordChanged(String value) {
    setState(() {
      if (_hasAttemptedSubmit || _confirmPasswordError != null) {
        _confirmPasswordError = _validateConfirmPassword();
      }
    });
  }

  bool _validateFields() {
    setState(() {
      _hasAttemptedSubmit = true;

      _usernameError = _validateUsername(_usernameController.text);

      _passwordError = _validatePassword(_passwordController.text);

      _confirmPasswordError = _validateConfirmPassword();
    });

    if (_usernameError != null) {
      _usernameFocusNode.requestFocus();
      return false;
    }

    if (_passwordError != null) {
      _passwordFocusNode.requestFocus();
      return false;
    }

    if (_confirmPasswordError != null) {
      _confirmPasswordFocusNode.requestFocus();
      return false;
    }

    return true;
  }

  Future<void> _waitForMinimumLoading(Stopwatch clock) async {
    final remaining = _minimumLoadingDuration - clock.elapsed;

    if (remaining > Duration.zero) {
      await Future<void>.delayed(remaining);
    }
  }

  void _showSystemNotification({
    required String title,
    required String message,
    AuthNotificationTone tone = AuthNotificationTone.error,
  }) {
    widget.onNotification(
      AuthNotificationData(title: title, message: message, tone: tone),
    );
  }

  void _showUsernameServerError(String message) {
    if (!mounted) return;

    setState(() {
      _usernameError = message;
      _isSubmitting = false;
      _isSuccess = false;
    });

    _usernameFocusNode.requestFocus();
  }

  void _showPasswordServerError(String message) {
    if (!mounted) return;

    setState(() {
      _passwordError = message;
      _isSubmitting = false;
      _isSuccess = false;
    });

    _passwordFocusNode.requestFocus();
  }

  Future<void> _handleApiException(ApiException error) async {
    if (!mounted) return;

    final code = error.code.toLowerCase();

    if (error.isRateLimited || code == 'too_many_requests') {
      setState(() {
        _isSubmitting = false;
        _isSuccess = false;
      });

      await _showRegistrationRateLimitDialog(
        Duration(seconds: error.retryAfterSeconds ?? 1),
      );

      return;
    }

    if (code == 'username_taken' || code == 'username_already_used') {
      _showUsernameServerError('Username is already taken.');
      return;
    }

    if (code == 'invalid_username' || code == 'username_invalid') {
      _showUsernameServerError('Username contains invalid characters.');
      return;
    }

    if (code == 'invalid_password' ||
        code == 'weak_password' ||
        code == 'password_policy_failed') {
      _showPasswordServerError(
        'Password does not meet the required security rules.',
      );
      return;
    }

    if (code == 'registration_session_expired' ||
        code == 'verification_proof_expired' ||
        code == 'email_verification_expired' ||
        error.isUnauthorized) {
      setState(() {
        _isSubmitting = false;
        _isSuccess = false;
      });

      await _showSessionExpiredDialog();
      return;
    }

    setState(() {
      _isSubmitting = false;
      _isSuccess = false;
    });

    if (error.isRequestTimeout) {
      _showSystemNotification(
        title: 'Request timed out',
        message: 'The server took too long to respond. Please try again.',
        tone: AuthNotificationTone.warning,
      );
      return;
    }

    if (error.isNetworkFailure) {
      _showSystemNotification(
        title: 'Connection problem',
        message:
            'Unable to reach the server. Check your connection and try again.',
        tone: AuthNotificationTone.error,
      );
      return;
    }

    _showSystemNotification(
      title: 'Registration unavailable',
      message:
          'Unable to create your account right now. Please try again later.',
      tone: AuthNotificationTone.error,
    );
  }

  Future<void> _handleCreateAccount() async {
    if (_isSubmitting || _isSuccess || !_canCreateAccount) {
      return;
    }

    if (!_validateFields()) {
      return;
    }

    final createAccount = widget.createAccount;
    final onAccountCreated = widget.onAccountCreated;

    if (createAccount == null || onAccountCreated == null) {
      _showSystemNotification(
        title: 'Registration unavailable',
        message:
            'Account creation is not connected yet. Please try again later.',
        tone: AuthNotificationTone.error,
      );
      return;
    }

    FocusScope.of(context).unfocus();

    final loadingClock = Stopwatch()..start();

    setState(() {
      _isSubmitting = true;
      _isSuccess = false;
    });

    try {
      await createAccount(
        email: _emailController.text,
        username: _usernameController.text,
        password: _passwordController.text,
      ).timeout(_requestTimeout);

      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      setState(() {
        _isSubmitting = false;
        _isSuccess = true;
      });

      await Future<void>.delayed(_successHoldDuration);

      if (!mounted) return;

      await onAccountCreated();
    } on TimeoutException {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      setState(() {
        _isSubmitting = false;
        _isSuccess = false;
      });

      _showSystemNotification(
        title: 'Request timed out',
        message: 'The server took too long to respond. Please try again.',
        tone: AuthNotificationTone.warning,
      );
    } on ApiException catch (error) {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      await _handleApiException(error);
    } catch (_) {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      setState(() {
        _isSubmitting = false;
        _isSuccess = false;
      });

      _showSystemNotification(
        title: 'Unexpected server error',
        message: 'Something went wrong while creating your account. Please try again later.',
        tone: AuthNotificationTone.error,
      );
    }
  }

  Future<bool> _showChangeEmailDialog() async {
    final action = await showAuthAnchoredDialog<bool>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.mark_email_unread_outlined,
          foregroundColor: colors.info,
          iconBackground: colors.infoContainer,
          title: 'Change Email?',
          description: 'You will need to verify your new email address before creating your account.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            semanticLabel: 'Close change email dialog',
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
            },
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('layer3-change-email-cancel'),
                  onPressed: () {
                    Navigator.of(dialogContext).pop(false);
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AuthFieldFrame.controlHeight,
                    ),
                    side: BorderSide(color: colors.borderSubtle),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                  ),
                  child: Text(
                    'CANCEL',
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('layer3-change-email-confirm'),
                  onPressed: () {
                    Navigator.of(dialogContext).pop(true);
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AuthFieldFrame.controlHeight,
                    ),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                  ),
                  child: Text(
                    'CHANGE EMAIL',
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    return action ?? false;
  }

  Future<void> _handleChangeEmail() async {
    if (_isSubmitting || _isSuccess) return;

    FocusScope.of(context).unfocus();

    final shouldChange = await _showChangeEmailDialog();

    if (!mounted || !shouldChange) return;

    await Future<void>.delayed(_dialogPause);

    if (!mounted) return;

    widget.onChangeEmail();
  }

  Future<void> _showDiscardDialog() async {
    final action = await showAuthAnchoredDialog<_RegistrationExitAction>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.warning_amber_rounded,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Discard Registration?',
          description:
              'Your registration progress will be lost if you leave now.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            semanticLabel: 'Close discard confirmation',
            onPressed: () {
              Navigator.of(dialogContext).pop(_RegistrationExitAction.cancel);
            },
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('layer3-discard-cancel'),
                  onPressed: () {
                    Navigator.of(dialogContext)
                        .pop(_RegistrationExitAction.cancel);
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AuthFieldFrame.controlHeight,
                    ),
                    side: BorderSide(color: colors.borderSubtle),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                  ),
                  child: Text(
                    'CANCEL',
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('layer3-discard-confirm'),
                  onPressed: () {
                    Navigator.of(dialogContext)
                        .pop(_RegistrationExitAction.discard);
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AuthFieldFrame.controlHeight,
                    ),
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                  ),
                  child: Text(
                    'DISCARD',
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: theme.colorScheme.onError,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted) return;

    if (action == _RegistrationExitAction.discard) {
      widget.onDiscard();
    }
  }

  Future<void> _showRegistrationRateLimitDialog(Duration retryAfter) async {
    if (_rateLimitDialogOpen) return;

    _rateLimitDialogOpen = true;

    try {
      await showAuthAnchoredDialog<void>(
        context: context,
        cardAnchorKey: widget.cardAnchorKey,
        builder: (dialogContext) {
          final colors = FixbackColors.of(dialogContext);

          return AuthAnchoredDialog(
            icon: Icons.lock_clock_rounded,
            foregroundColor: colors.warning,
            iconBackground: colors.warningContainer,
            title: 'Registration Temporarily Paused',
            description: 'Too many account creation attempts have been made. Please wait before trying again.',
            headerAction: AuthIconActionButton(
              icon: Icons.close_rounded,
              tooltip: 'Close rate-limit dialog',
              semanticLabel: 'Close rate-limit dialog',
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
            ),
            actions: AuthRateLimitCountdown(
              retryAfter: retryAfter,
              foregroundColor: colors.warning,
              containerColor: colors.warningContainer,
              onCompleted: () {
                if (!dialogContext.mounted) return;

                Navigator.of(dialogContext).pop();
              },
            ),
          );
        },
      );
    } finally {
      _rateLimitDialogOpen = false;
    }
  }

  Future<void> _showSessionExpiredDialog() async {
    await showAuthAnchoredDialog<void>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.mark_email_unread_outlined,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Verification Session Expired',
          description: 'Your verified email session has expired. Verify your email again to continue creating your account.',
          actions: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('layer3-session-expired-reverify'),
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(
                  AuthFieldFrame.controlHeight,
                ),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
                ),
              ),
              child: Text(
                'VERIFY AGAIN',
                style: FixbackTypography.labelLargeStyle.copyWith(
                  color: Theme.of(dialogContext).colorScheme.onPrimary,
                ),
              ),
            ),
          ),
        );
      },
    );

    if (!mounted) return;

    widget.onSessionExpired();
  }

  Widget _buildFieldFeedback({
    required String helper,
    required String? error,
    required String keyPrefix,
  }) {
    final colors = FixbackColors.of(context);
    final theme = Theme.of(context);

    final message = error ?? helper;

    final style = FixbackTypography.bodySmallStyle.copyWith(
      color: error != null ? theme.colorScheme.error : colors.textSecondary,
      fontWeight: error != null ? FontWeight.w700 : FontWeight.w400,
    );

    return Padding(
      padding: const EdgeInsets.only(top: FixbackSizes.space1),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return FadeTransition(opacity: animation, child: child);
        },
        child: Text(
          message,
          key: ValueKey('$keyPrefix-$message'),
          style: style,
        ),
      ),
    );
  }

  Widget _buildEmailField(BuildContext context) {
    final theme = Theme.of(context);

    return AuthFieldFrame(
      label: 'Email',
      placeholder: null,
      labelAction: TextButton(
        key: const ValueKey('layer3-change-email'),
        onPressed: _isSubmitting || _isSuccess ? null : _handleChangeEmail,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 24),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
        child: Text(
          'CHANGE',
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.45,
          ),
        ),
      ),
      inputBuilder: (context, decoration) {
        return TextField(
          key: const ValueKey('registration-verified-email'),
          controller: _emailController,
          readOnly: true,
          showCursor: false,
          enableInteractiveSelection: false,
          textAlignVertical: TextAlignVertical.center,
          style: FixbackTypography.bodyMediumStyle.copyWith(
            color: theme.colorScheme.onSurface,
          ),
          decoration: decoration,
        );
      },
    );
  }

  Widget _buildUsernameField(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthFieldFrame(
          label: 'Username',
          placeholder: 'Must be between 3–30 characters',
          inputBuilder: (context, decoration) {
            return TextField(
              key: const ValueKey('registration-username-input'),
              controller: _usernameController,
              focusNode: _usernameFocusNode,
              enabled: !_isSubmitting && !_isSuccess,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              textAlignVertical: TextAlignVertical.center,
              onChanged: _handleUsernameChanged,
              onSubmitted: (_) {
                if (!_isSubmitting) {
                  _passwordFocusNode.requestFocus();
                }
              },
              style: FixbackTypography.bodyMediumStyle.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              decoration: decoration,
            );
          },
        ),
        _buildFieldFeedback(
          helper: 'Choose a unique username for your public identity.',
          error: _usernameError,
          keyPrefix: 'username-feedback',
        ),
      ],
    );
  }

  Widget _buildPasswordField(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthFieldFrame(
          label: 'Password',
          placeholder: 'At least 8 characters',
          inputBuilder: (context, decoration) {
            return TextField(
              key: const ValueKey('registration-password-input'),
              controller: _passwordController,
              focusNode: _passwordFocusNode,
              enabled: !_isSubmitting && !_isSuccess,
              textInputAction: TextInputAction.next,
              obscureText: _passwordObscure,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              textAlignVertical: TextAlignVertical.center,
              onChanged: _handlePasswordChanged,
              onSubmitted: (_) {
                if (!_isSubmitting) {
                  _confirmPasswordFocusNode.requestFocus();
                }
              },
              style: FixbackTypography.bodyMediumStyle.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              decoration: decoration.copyWith(
                suffixIcon: IconButton(
                  onPressed: _isSubmitting || _isSuccess
                      ? null
                      : () {
                          setState(() {
                            _passwordObscure = !_passwordObscure;
                          });
                        },
                  tooltip: _passwordObscure ? 'Show password' : 'Hide password',
                  constraints: const BoxConstraints.tightFor(
                    width: AuthFieldFrame.iconControlSize,
                    height: AuthFieldFrame.iconControlSize,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    _passwordObscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: colors.textSecondary,
                    size: 20,
                  ),
                ),
                suffixIconConstraints: const BoxConstraints.tightFor(
                  width: AuthFieldFrame.iconControlSize,
                  height: AuthFieldFrame.iconControlSize,
                ),
              ),
            );
          },
        ),
        _buildFieldFeedback(
          helper: 'Include uppercase, lowercase, a number, and a symbol.',
          error: _passwordError,
          keyPrefix: 'password-feedback',
        ),
      ],
    );
  }

  Widget _buildConfirmPasswordField(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthFieldFrame(
          label: 'Confirm password',
          placeholder: 'Re-enter your password',
          inputBuilder: (context, decoration) {
            return TextField(
              key: const ValueKey('registration-confirm-password-input'),
              controller: _confirmPasswordController,
              focusNode: _confirmPasswordFocusNode,
              enabled: !_isSubmitting && !_isSuccess,
              textInputAction: TextInputAction.done,
              obscureText: _confirmPasswordObscure,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              textAlignVertical: TextAlignVertical.center,
              onChanged: _handleConfirmPasswordChanged,
              onSubmitted: (_) {
                if (_canCreateAccount) {
                  unawaited(_handleCreateAccount());
                }
              },
              style: FixbackTypography.bodyMediumStyle.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              decoration: decoration.copyWith(
                suffixIcon: IconButton(
                  onPressed: _isSubmitting || _isSuccess
                      ? null
                      : () {
                          setState(() {
                            _confirmPasswordObscure = !_confirmPasswordObscure;
                          });
                        },
                  tooltip: _confirmPasswordObscure
                      ? 'Show password'
                      : 'Hide password',
                  constraints: const BoxConstraints.tightFor(
                    width: AuthFieldFrame.iconControlSize,
                    height: AuthFieldFrame.iconControlSize,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    _confirmPasswordObscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: colors.textSecondary,
                    size: 20,
                  ),
                ),
                suffixIconConstraints: const BoxConstraints.tightFor(
                  width: AuthFieldFrame.iconControlSize,
                  height: AuthFieldFrame.iconControlSize,
                ),
              ),
            );
          },
        ),
        _buildFieldFeedback(
          helper: 'Enter the same password again.',
          error: _confirmPasswordError,
          keyPrefix: 'confirm-password-feedback',
        ),
      ],
    );
  }

  Widget _buildCreateAccountButton(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final idleForegroundColor = _canCreateAccount
        ? theme.colorScheme.onPrimary
        : colors.textSecondary;

    final disabledBackgroundColor = _canCreateAccount
        ? theme.colorScheme.primary
        : colors.surfaceContainer;

    final disabledForegroundColor = _canCreateAccount
        ? theme.colorScheme.onPrimary
        : colors.textSecondary;

    return SizedBox(
      height: AuthFieldFrame.controlHeight,
      width: double.infinity,
      child: AuthMorphingButton(
        buttonKey: const ValueKey('registration-create-account-button'),
        isLoading: _isSubmitting,
        isSuccess: _isSuccess,
        isEnabled: _canCreateAccount,
        onPressed: () => unawaited(_handleCreateAccount()),
        idleBackgroundColor: theme.colorScheme.primary,
        idleForegroundColor: idleForegroundColor,
        disabledIdleBackgroundColor: disabledBackgroundColor,
        disabledIdleForegroundColor: disabledForegroundColor,
        morphBackgroundColor: theme.colorScheme.primary,
        morphForegroundColor: theme.colorScheme.onPrimary,
        idleChild: Text(
          'CREATE ACCOUNT',
          style: FixbackTypography.labelLargeStyle.copyWith(
            color: idleForegroundColor,
            letterSpacing: 0.5,
          ),
        ),
        loadingChild: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: theme.colorScheme.onPrimary,
          ),
        ),
        successChild: AuthSuccessCheckmark(color: theme.colorScheme.onPrimary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('registration-layer-3-content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: AuthIconActionButton(
            key: const ValueKey('registration-layer3-discard'),
            icon: Icons.close_rounded,
            tooltip: 'Discard registration',
            semanticLabel: 'Discard registration',
            enabled: !_isSubmitting && !_isSuccess,
            onPressed: _showDiscardDialog,
          ),
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space2 : FixbackSizes.space3,
        ),

        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Create Your Account',
          subtitle: 'Set up your login credentials.',
        ),

        SizedBox(height: _sectionGap),

        const AuthRegistrationProgress(currentStep: 3, totalSteps: 3),

        SizedBox(height: _sectionGap),

        _buildEmailField(context),

        SizedBox(height: _sectionGap),

        _buildUsernameField(context),

        SizedBox(height: _sectionGap),

        _buildPasswordField(context),

        SizedBox(height: _sectionGap),

        _buildConfirmPasswordField(context),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space4 : FixbackSizes.space5,
        ),

        _buildCreateAccountButton(context),
      ],
    );
  }
}
