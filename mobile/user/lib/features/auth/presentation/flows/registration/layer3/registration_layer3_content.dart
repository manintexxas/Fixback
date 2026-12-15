import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/presentation/shared/validation/auth_validators.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_anchored_dialog.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_brand_header.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_countdown_display.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_field_frame.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_icon_action_button.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_morphing_button.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_flow_progress.dart';

typedef RegistrationAccountCreator = Future<void> Function({
  required String email,
  required String registrationGrant,
  required String username,
  required String password,
});

class RegistrationLayer3Content extends StatefulWidget {
  const RegistrationLayer3Content({
    required this.email,
    required this.registrationGrant,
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
  final String registrationGrant;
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

enum _RegistrationSection { username, password }

class _RegistrationLayer3ContentState extends State<RegistrationLayer3Content>
    with SingleTickerProviderStateMixin {
  static const Duration _requestTimeout = Duration(seconds: 12);
  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);
  static const Duration _successHoldDuration = Duration(milliseconds: 900);
  static const Duration _dialogPause = Duration(milliseconds: 80);
  static const Duration _fieldErrorPulseDuration = Duration(milliseconds: 320);
  static const Duration _usernameTakenFlashDuration = Duration(
    milliseconds: 360,
  );
  static const Duration _accordionDuration = Duration(milliseconds: 280);
  static const Duration _statusAnimationDuration = Duration(milliseconds: 220);

  static const Duration _validationDebounceDuration = Duration(
    milliseconds: 350,
  );

  Timer? _usernameValidationTimer;
  Timer? _passwordValidationTimer;

  bool _isUsernameValidationPending = false;
  bool _isPasswordValidationPending = false;

  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _confirmPasswordController;

  final FocusNode _usernameFocusNode = FocusNode();
  final FocusNode _passwordFocusNode = FocusNode();
  final FocusNode _confirmPasswordFocusNode = FocusNode();

  late final AnimationController _fieldErrorPulseController;
  late final Animation<double> _fieldErrorPulse;

  // Username is always the initial active section.
  // The active section can never become null.
  _RegistrationSection _activeSection = _RegistrationSection.username;

  bool _usernameServerInvalid = false;
  bool _passwordServerInvalid = false;
  bool _usernameTakenFeedback = false;

  bool _passwordObscure = true;

  bool _isSubmitting = false;
  bool _isSuccess = false;

  bool _rateLimitDialogOpen = false;

  int _usernameFeedbackGeneration = 0;

  bool get _isBusy => _isSubmitting || _isSuccess;

  static String _normalizeUsername(String value) {
    return value.replaceAll(RegExp(r'\s+'), '').toLowerCase();
  }

  String get _normalizedUsername {
    return _normalizeUsername(_usernameController.text);
  }

  bool get _hasUsernameInput => _normalizedUsername.isNotEmpty;

  bool get _hasPasswordInput => _passwordController.text.isNotEmpty;

  bool get _hasConfirmPasswordInput =>
      _confirmPasswordController.text.isNotEmpty;

  bool get _isUsernameLocallyValid {
    return AuthValidators.isUsernameLengthValid(_normalizedUsername);
  }

  bool get _isUsernameCurrentlyValid {
    return _hasUsernameInput &&
        _isUsernameLocallyValid &&
        !_usernameServerInvalid &&
        !_usernameTakenFeedback;
  }

  bool get _isPasswordRulesValid {
    return AuthValidators.isPasswordPolicyValid(_passwordController.text);
  }

  bool get _isPasswordCurrentlyValid {
    return _isPasswordRulesValid && !_passwordServerInvalid;
  }

  bool get _isConfirmPasswordCurrentlyValid {
    return _isPasswordCurrentlyValid &&
        _hasConfirmPasswordInput &&
        _confirmPasswordController.text == _passwordController.text;
  }

  bool get _isPasswordSectionValid {
    return _isPasswordCurrentlyValid && _isConfirmPasswordCurrentlyValid;
  }

  bool get _canEnterPassword {
    return _isUsernameCurrentlyValid && !_isBusy;
  }

  bool get _canEnterConfirmPassword {
    return _canEnterPassword && _isPasswordCurrentlyValid && !_isBusy;
  }

  bool get _canCreateAccount {
    return _isUsernameCurrentlyValid && _isPasswordSectionValid && !_isBusy;
  }

  double get _sectionGap {
    return widget.isCompact ? FixbackSizes.space2 : FixbackSizes.space3;
  }

  @override
  void initState() {
    super.initState();

    final normalizedUsername = _normalizeUsername(widget.initialUsername);

    _usernameController = TextEditingController(text: normalizedUsername);
    _passwordController = TextEditingController();
    _confirmPasswordController = TextEditingController();

    _fieldErrorPulseController = AnimationController(
      vsync: this,
      duration: _fieldErrorPulseDuration,
    );

    _fieldErrorPulse =
        TweenSequence<double>([
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 0, end: 1),
            weight: 1,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 1, end: 0),
            weight: 1,
          ),
        ]).animate(
          CurvedAnimation(
            parent: _fieldErrorPulseController,
            curve: Curves.easeInOutCubic,
          ),
        );

    if (_isUsernameCurrentlyValid) {
      _activeSection = _RegistrationSection.password;
    }
  }

  @override
  void didUpdateWidget(covariant RegistrationLayer3Content oldWidget) {
    super.didUpdateWidget(oldWidget);

    final normalizedUsername = _normalizeUsername(widget.initialUsername);

    if (oldWidget.initialUsername != widget.initialUsername &&
        _usernameController.text != normalizedUsername) {
      _usernameController.value = TextEditingValue(
        text: normalizedUsername,
        selection: TextSelection.collapsed(offset: normalizedUsername.length),
      );
    }
  }

  @override
  void dispose() {
    _usernameFeedbackGeneration++;

    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();

    _fieldErrorPulseController.dispose();

    _usernameValidationTimer?.cancel();
    _passwordValidationTimer?.cancel();

    super.dispose();
  }

  void _triggerFieldErrorPulse() {
    if (!mounted || MediaQuery.of(context).disableAnimations) {
      return;
    }

    _fieldErrorPulseController.forward(from: 0);
  }

  void _scheduleUsernameValidation(String value) {
    _usernameValidationTimer?.cancel();

    _isUsernameValidationPending = value.isNotEmpty;

    if (!_isUsernameValidationPending) {
      return;
    }

    _usernameValidationTimer = Timer(_validationDebounceDuration, () {
      if (!mounted) return;

      setState(() {
        _isUsernameValidationPending = false;

        // Setelah username valid dan input berhenti,
        // pindahkan accordion ke Password.
        if (_isUsernameCurrentlyValid &&
            _activeSection == _RegistrationSection.username) {
          _activeSection = _RegistrationSection.password;
        }
      });
    });
  }

  void _schedulePasswordValidation() {
    _passwordValidationTimer?.cancel();

    final hasInput = _hasPasswordInput || _hasConfirmPasswordInput;

    _isPasswordValidationPending = hasInput;

    if (!hasInput) {
      return;
    }

    _passwordValidationTimer = Timer(_validationDebounceDuration, () {
      if (!mounted) return;

      setState(() {
        _isPasswordValidationPending = false;
      });
    });
  }

  void _handleUsernameChanged(String value) {
    final normalizedUsername = _normalizeUsername(value);

    widget.onUsernameChanged(normalizedUsername);

    setState(() {
      _usernameServerInvalid = false;

      _scheduleUsernameValidation(normalizedUsername);

      if (!_isUsernameCurrentlyValid) {
        _activeSection = _RegistrationSection.username;

        _confirmPasswordFocusNode.unfocus();
        _passwordFocusNode.unfocus();
      }
    });

    if (!_isUsernameCurrentlyValid) {
      _usernameFocusNode.requestFocus();
    }
  }

  void _handlePasswordChanged(String value) {
    final passwordIsValid = AuthValidators.isPasswordPolicyValid(value);

    final shouldClearConfirmation =
        !passwordIsValid && _confirmPasswordController.text.isNotEmpty;

    setState(() {
      _passwordServerInvalid = false;

      if (shouldClearConfirmation) {
        _confirmPasswordController.clear();
      }

      _schedulePasswordValidation();
    });

    if (!passwordIsValid && _confirmPasswordFocusNode.hasFocus) {
      _confirmPasswordFocusNode.unfocus();
      _passwordFocusNode.requestFocus();
    }
  }

  void _handleConfirmPasswordChanged(String value) {
    setState(() {
      _schedulePasswordValidation();
    });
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

  Future<void> _handleUsernameTaken() async {
    if (!mounted) return;

    final generation = ++_usernameFeedbackGeneration;

    setState(() {
      _isSubmitting = false;
      _isSuccess = false;
      _usernameServerInvalid = true;
      _usernameTakenFeedback = true;
      _activeSection = _RegistrationSection.username;
    });

    _triggerFieldErrorPulse();

    _showSystemNotification(
      title: 'Username unavailable',
      message: 'This username is already in use. Please choose another.',
      tone: AuthNotificationTone.warning,
    );

    await Future<void>.delayed(_usernameTakenFlashDuration);

    if (!mounted || generation != _usernameFeedbackGeneration) {
      return;
    }

    setState(() {
      _usernameController.clear();
      _usernameServerInvalid = false;
      _usernameTakenFeedback = false;
    });

    widget.onUsernameChanged('');

    _usernameFocusNode.requestFocus();
  }

  Future<void> _handleUsernameRejected() async {
    if (!mounted) return;

    setState(() {
      _isSubmitting = false;
      _isSuccess = false;
      _usernameServerInvalid = true;
      _activeSection = _RegistrationSection.username;
    });

    _triggerFieldErrorPulse();

    _showSystemNotification(
      title: 'Invalid username',
      message: 'This username cannot be used. Please choose another.',
      tone: AuthNotificationTone.warning,
    );

    _usernameFocusNode.requestFocus();
  }

  Future<void> _handlePasswordRejected() async {
    if (!mounted) return;

    setState(() {
      _isSubmitting = false;
      _isSuccess = false;
      _passwordServerInvalid = true;
      _confirmPasswordController.clear();
      _activeSection = _RegistrationSection.password;
    });

    _confirmPasswordFocusNode.unfocus();

    _triggerFieldErrorPulse();

    _showSystemNotification(
      title: 'Invalid password',
      message: 'This password was rejected. Please choose another password.',
      tone: AuthNotificationTone.warning,
    );

    _passwordFocusNode.requestFocus();
  }

  Future<void> _waitForMinimumLoading(Stopwatch clock) async {
    final remaining = _minimumLoadingDuration - clock.elapsed;

    if (remaining > Duration.zero) {
      await Future<void>.delayed(remaining);
    }
  }

  void _restoreSubmissionState() {
    if (!mounted) return;

    setState(() {
      _isSubmitting = false;
      _isSuccess = false;
    });
  }

  Future<void> _handleApiException(ApiException error) async {
    if (!mounted) return;

    final code = error.code.toLowerCase();

    if (error.isRateLimited || code == 'too_many_requests') {
      _restoreSubmissionState();

      final seconds = (error.retryAfterSeconds ?? 1).clamp(1, 86400).toInt();

      await _showRegistrationRateLimitDialog(Duration(seconds: seconds));
      return;
    }

    if (code == 'username_taken' ||
        code == 'username_already_used' ||
        code == 'username_unavailable' ||
        code == 'username_exists') {
      await _handleUsernameTaken();
      return;
    }

    if (code == 'invalid_username' || code == 'username_invalid') {
      await _handleUsernameRejected();
      return;
    }

    if (code == 'invalid_password' ||
        code == 'weak_password' ||
        code == 'password_policy_failed') {
      await _handlePasswordRejected();
      return;
    }

    if (code == 'registration_session_expired' ||
        code == 'verification_proof_expired' ||
        code == 'email_verification_expired' ||
        error.isUnauthorized) {
      _restoreSubmissionState();
      await _showSessionExpiredDialog();
      return;
    }

    _restoreSubmissionState();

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
    if (_isBusy || !_canCreateAccount) {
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
        email: widget.email,
        registrationGrant: widget.registrationGrant,
        username: _normalizedUsername,
        password: _passwordController.text,
      ).timeout(_requestTimeout);
    } on TimeoutException {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      _restoreSubmissionState();

      _showSystemNotification(
        title: 'Request timed out',
        message: 'The server took too long to respond. Please try again.',
        tone: AuthNotificationTone.warning,
      );

      return;
    } on ApiException catch (error) {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      await _handleApiException(error);
      return;
    } catch (_) {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      _restoreSubmissionState();

      _showSystemNotification(
        title: 'Unexpected server error',
        message: 'Something went wrong while creating your account. Please try again later.',
        tone: AuthNotificationTone.error,
      );

      return;
    }

    await _waitForMinimumLoading(loadingClock);

    if (!mounted) return;

    setState(() {
      _isSubmitting = false;
      _isSuccess = true;
    });

    _showSystemNotification(
      title: 'Account created',
      message: 'Your FIXBACK account has been created successfully.',
      tone: AuthNotificationTone.success,
    );

    await Future<void>.delayed(_successHoldDuration);

    if (!mounted) return;

    try {
      await onAccountCreated();
    } catch (_) {
      if (!mounted) return;

      _showSystemNotification(
        title: 'Account created',
        message: 'Your account is ready, but automatic sign-in could not be completed. Please sign in manually.',
        tone: AuthNotificationTone.warning,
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
          description: "You'll return to email registration to verify your new address. Your username will be saved, but you'll need to enter your passwords again.",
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
                    'CHANGE',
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
    if (_isBusy) return;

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

  Widget _buildRequirementText(String text) {
    final colors = FixbackColors.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: FixbackSizes.space2),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: FixbackTypography.bodySmallStyle.copyWith(
          color: colors.textSecondary,
        ),
      ),
    );
  }

  IconData? _sectionStatusIcon(_RegistrationSection section) {
    switch (section) {
      case _RegistrationSection.username:
        if (!_hasUsernameInput) return null;

        return _isUsernameCurrentlyValid
            ? Icons.check_circle_outline_rounded
            : Icons.highlight_off_rounded;

      case _RegistrationSection.password:
        if (!_isUsernameCurrentlyValid) {
          return Icons.lock_outline_rounded;
        }

        if (!_hasPasswordInput && !_hasConfirmPasswordInput) {
          return null;
        }

        return _isPasswordSectionValid
            ? Icons.check_circle_outline_rounded
            : Icons.highlight_off_rounded;
    }
  }

  bool _isSectionValidationPending(_RegistrationSection section) {
    switch (section) {
      case _RegistrationSection.username:
        return _isUsernameValidationPending;

      case _RegistrationSection.password:
        return _isUsernameCurrentlyValid && _isPasswordValidationPending;
    }
  }

  bool _isSectionEnabled(_RegistrationSection section) {
    switch (section) {
      case _RegistrationSection.username:
        return !_isBusy;

      case _RegistrationSection.password:
        return _isUsernameCurrentlyValid && !_isBusy;
    }
  }

  void _toggleSection(_RegistrationSection section) {
    if (_isBusy || !_isSectionEnabled(section)) {
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      if (section == _activeSection) {
        // The active section cannot collapse into an empty state.
        // Username remains active while Password is still locked.
        if (section == _RegistrationSection.password) {
          _activeSection = _RegistrationSection.username;
        }
      } else {
        _activeSection = section;
      }
    });
  }

  Widget _buildAccordion({
    required _RegistrationSection section,
    required String title,
    required Widget content,
  }) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final expanded = _activeSection == section;
    final enabled = _isSectionEnabled(section);
    final statusIcon = _sectionStatusIcon(section);

    final isValidating = _isSectionValidationPending(section);

    return AnimatedContainer(
      duration: _accordionDuration,
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(
          alpha: expanded ? 0.58 : 0.28,
        ),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(
          color: expanded
              ? theme.colorScheme.primary.withValues(alpha: 0.28)
              : colors.borderSubtle,
          width: 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: enabled ? () => _toggleSection(section) : null,
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            splashFactory: NoSplash.splashFactory,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space3,
                vertical: FixbackSizes.space3,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: FixbackTypography.labelLargeStyle.copyWith(
                        color: enabled
                            ? theme.colorScheme.onSurface
                            : colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: _statusAnimationDuration,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) {
                          return FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(
                              scale: Tween<double>(
                                begin: 0.78,
                                end: 1,
                              ).animate(animation),
                              child: child,
                            ),
                          );
                        },
                        child: isValidating
                            ? SizedBox(
                                key: ValueKey(
                                  'status-pending-${section.index}',
                                ),
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: theme.colorScheme.primary,
                                ),
                              )
                            : statusIcon == null
                            ? const SizedBox.shrink(
                                key: ValueKey('status-empty'),
                              )
                            : Icon(
                                statusIcon,
                                key: ValueKey(statusIcon),
                                color: theme.colorScheme.primary,
                                size: 16,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: _accordionDuration,
                    curve: Curves.easeInOutCubic,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: enabled
                          ? colors.textSecondary
                          : colors.textSecondary.withValues(alpha: 0.45),
                      size: FixbackSizes.iconMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ClipRect(
            child: AnimatedSize(
              duration: _accordionDuration,
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topCenter,
              child: expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(
                        FixbackSizes.space3,
                        0,
                        FixbackSizes.space3,
                        FixbackSizes.space3,
                      ),
                      child: content,
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmailInfo(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final descriptionStyle = FixbackTypography.bodySmallStyle.copyWith(
      color: colors.textSecondary,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FixbackSizes.space1),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Using ${widget.email}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: descriptionStyle,
            ),
          ),
          TextButton(
            key: const ValueKey('layer3-change-email'),
            onPressed: _isBusy ? null : _handleChangeEmail,
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: const EdgeInsets.only(left: FixbackSizes.space1),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              'Change',
              style: FixbackTypography.labelSmallStyle.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUsernameField(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final username = _usernameController.text;

    final Color? semanticBorderColor;

    if (username.isEmpty) {
      semanticBorderColor = null;
    } else if (_isUsernameCurrentlyValid) {
      semanticBorderColor = colors.success;
    } else {
      semanticBorderColor = theme.colorScheme.error;
    }

    return AuthFieldFrame(
      label: 'Username',
      placeholder: 'Enter your username',
      semanticBorderColor: semanticBorderColor,
      resetPulse: _usernameServerInvalid || _usernameTakenFeedback
          ? _fieldErrorPulse
          : null,
      inputBuilder: (context, decoration) {
        return TextField(
          key: const ValueKey('registration-username-input'),
          controller: _usernameController,
          focusNode: _usernameFocusNode,
          enabled: !_isBusy && !_usernameTakenFeedback,
          inputFormatters: const [_LowercaseUsernameFormatter()],
          textInputAction: TextInputAction.next,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textAlignVertical: TextAlignVertical.center,
          onChanged: _handleUsernameChanged,
          onSubmitted: (_) {
            if (_canEnterPassword) {
              setState(() {
                _activeSection = _RegistrationSection.password;
              });
              _passwordFocusNode.requestFocus();
            }
          },
          style: FixbackTypography.bodyMediumStyle.copyWith(
            color: theme.colorScheme.onSurface,
          ),
          decoration: decoration,
        );
      },
    );
  }

  Widget _buildPasswordField(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final password = _passwordController.text;

    final Color? semanticBorderColor;

    if (!_isUsernameCurrentlyValid || password.isEmpty) {
      semanticBorderColor = null;
    } else if (_isPasswordCurrentlyValid) {
      semanticBorderColor = colors.success;
    } else {
      semanticBorderColor = theme.colorScheme.error;
    }

    return AuthFieldFrame(
      label: 'Password',
      placeholder: 'Create a password',
      semanticBorderColor: semanticBorderColor,
      resetPulse: _passwordServerInvalid ? _fieldErrorPulse : null,
      inputBuilder: (context, decoration) {
        return TextField(
          key: const ValueKey('registration-password-input'),
          controller: _passwordController,
          focusNode: _passwordFocusNode,
          enabled: _canEnterPassword,
          textInputAction: TextInputAction.next,
          obscureText: _passwordObscure,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textAlignVertical: TextAlignVertical.center,
          onChanged: _handlePasswordChanged,
          onSubmitted: (_) {
            if (_canEnterConfirmPassword) {
              _confirmPasswordFocusNode.requestFocus();
            }
          },
          style: FixbackTypography.bodyMediumStyle.copyWith(
            color: theme.colorScheme.onSurface,
          ),
          decoration: decoration.copyWith(
            suffixIcon: IconButton(
              onPressed: _isBusy || !_canEnterPassword
                  ? null
                  : () {
                      setState(() {
                        _passwordObscure = !_passwordObscure;
                      });
                    },
              tooltip: _passwordObscure ? 'Show passwords' : 'Hide passwords',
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
    );
  }

  Widget _buildConfirmPasswordField(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final confirmation = _confirmPasswordController.text;

    final Color? semanticBorderColor;

    if (!_canEnterConfirmPassword || confirmation.isEmpty) {
      semanticBorderColor = null;
    } else if (_isConfirmPasswordCurrentlyValid) {
      semanticBorderColor = colors.success;
    } else {
      semanticBorderColor = theme.colorScheme.error;
    }

    return AuthFieldFrame(
      label: 'Confirm password',
      placeholder: 'Re-enter your password',
      semanticBorderColor: semanticBorderColor,
      inputBuilder: (context, decoration) {
        return TextField(
          key: const ValueKey('registration-confirm-password-input'),
          controller: _confirmPasswordController,
          focusNode: _confirmPasswordFocusNode,
          enabled: _canEnterConfirmPassword,
          textInputAction: TextInputAction.done,
          obscureText: _passwordObscure,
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
          decoration: decoration,
        );
      },
    );
  }

  Widget _buildUsernameSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildRequirementText(
          'Lowercase · 3–30 characters · Must be available.',
        ),
        _buildUsernameField(context),
      ],
    );
  }

  Widget _buildPasswordSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildRequirementText(
          '8+ characters · Uppercase · Lowercase · Number · Symbol.',
        ),
        _buildPasswordField(context),
        const SizedBox(height: FixbackSizes.space2),
        _buildConfirmPasswordField(context),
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
            enabled: !_isBusy,
            onPressed: _showDiscardDialog,
          ),
        ),
        SizedBox(
          height: widget.isCompact ? FixbackSizes.space1 : FixbackSizes.space2,
        ),
        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Create Your Account',
          subtitle: 'Set up your login credentials.',
        ),
        SizedBox(height: _sectionGap),
        const AuthFlowProgress(currentStep: 3, totalSteps: 3),
        SizedBox(height: _sectionGap),

        _buildEmailInfo(context),

        SizedBox(height: _sectionGap),

        _buildAccordion(
          section: _RegistrationSection.username,
          title: 'Choose Username',
          content: _buildUsernameSection(context),
        ),

        SizedBox(height: _sectionGap),

        _buildAccordion(
          section: _RegistrationSection.password,
          title: 'Create Password',
          content: _buildPasswordSection(context),
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space3 : FixbackSizes.space4,
        ),

        _buildCreateAccountButton(context),
      ],
    );
  }
}

class _LowercaseUsernameFormatter extends TextInputFormatter {
  const _LowercaseUsernameFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final normalizedText = newValue.text
        .replaceAll(RegExp(r'\s+'), '')
        .toLowerCase();

    if (normalizedText == newValue.text) {
      return newValue;
    }

    int normalizeOffset(int offset) {
      final safeOffset = offset.clamp(0, newValue.text.length).toInt();

      return newValue.text
          .substring(0, safeOffset)
          .replaceAll(RegExp(r'\s+'), '')
          .toLowerCase()
          .length;
    }

    final selection = newValue.selection;

    final normalizedSelection = selection.isValid
        ? TextSelection(
            baseOffset: normalizeOffset(selection.baseOffset),
            extentOffset: normalizeOffset(selection.extentOffset),
            affinity: selection.affinity,
            isDirectional: selection.isDirectional,
          )
        : TextSelection.collapsed(offset: normalizedText.length);

    return newValue.copyWith(
      text: normalizedText,
      selection: normalizedSelection,
      composing: TextRange.empty,
    );
  }
}
