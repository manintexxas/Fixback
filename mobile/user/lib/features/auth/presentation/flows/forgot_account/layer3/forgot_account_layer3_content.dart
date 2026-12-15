import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/data/recovery_models.dart';
import 'package:user/features/auth/presentation/shared/validation/auth_validators.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_anchored_dialog.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_brand_header.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_countdown_display.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_field_frame.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_icon_action_button.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_morphing_button.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_flow_progress.dart';

typedef ForgotAccountUsernameLoader = Future<RecoveryUsernameState> Function(
  String recoveryGrant,
);

typedef ForgotAccountCredentialUpdater = Future<void> Function({
  required String recoveryGrant,
  String? newUsername,
  String? newPassword,
});

class ForgotAccountLayer3Content extends StatefulWidget {
  const ForgotAccountLayer3Content({
    required this.recoveryGrant,
    required this.loadCurrentUsername,
    required this.updateCredential,
    required this.onExit,
    required this.onCompleted,
    required this.onNotification,
    required this.cardAnchorKey,
    this.isCompact = false,
    super.key,
  });

  final String recoveryGrant;
  final ForgotAccountUsernameLoader loadCurrentUsername;
  final ForgotAccountCredentialUpdater updateCredential;

  final VoidCallback onExit;
  final VoidCallback onCompleted;

  final ValueChanged<AuthNotificationData> onNotification;

  final GlobalKey cardAnchorKey;
  final bool isCompact;

  @override
  State<ForgotAccountLayer3Content> createState() =>
      _ForgotAccountLayer3ContentState();
}

enum _RecoverySection { username, password }

enum _RecoveryRejectedField { username, password }

class _ForgotAccountLayer3ContentState extends State<ForgotAccountLayer3Content>
    with SingleTickerProviderStateMixin {
  static const Duration _requestTimeout = Duration(seconds: 12);

  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);

  static const Duration _successHoldDuration = Duration(milliseconds: 900);

  static const Duration _dialogPause = Duration(milliseconds: 80);

  static const Duration _fieldErrorFlashDuration = Duration(milliseconds: 360);

  static const Duration _accordionDuration = Duration(milliseconds: 280);

  static const Duration _validationDebounceDuration = Duration(
    milliseconds: 350,
  );

  Timer? _usernameValidationTimer;
  Timer? _passwordValidationTimer;
  Timer? _usernameCooldownTimer;

  bool _isUsernameValidationPending = false;
  bool _isPasswordValidationPending = false;

  late final TextEditingController _currentUsernameController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _confirmPasswordController;

  final FocusNode _usernameFocusNode = FocusNode();
  final FocusNode _passwordFocusNode = FocusNode();
  final FocusNode _confirmPasswordFocusNode = FocusNode();

  late final AnimationController _fieldErrorPulseController;
  late final Animation<double> _fieldErrorPulse;

  _RecoverySection? _activeSection;

  _RecoveryRejectedField? _rejectedField;

  String? _currentUsername;
  bool _usernameChangeRestricted = false;
  DateTime? _usernameChangeAvailableAt;
  Duration _serverClockOffset = Duration.zero;

  bool _isLoadingUsername = true;
  bool _hasLoadFailed = false;

  bool _isSubmitting = false;
  bool _isSuccess = false;

  bool _isShowingFieldRejection = false;

  bool _isPasswordObscure = true;
  bool _rateLimitDialogOpen = false;

  int _fieldErrorGeneration = 0;
  int _usernameLoadGeneration = 0;

  bool get _isBusy {
    return _isSubmitting || _isSuccess || _isShowingFieldRejection;
  }

  String get _normalizedCurrentUsername {
    return (_currentUsername ?? '').toLowerCase();
  }

  String get _normalizedNewUsername {
    return _usernameController.text.toLowerCase();
  }

  bool get _hasUsernameInput {
    // Cooldown disables the username operation entirely. A hidden or stale
    // username value must never keep Save Changes enabled or enter the payload.
    return !_usernameChangeRestricted && _usernameController.text.isNotEmpty;
  }

  bool get _hasPasswordInput {
    return _passwordController.text.isNotEmpty;
  }

  bool get _hasConfirmPasswordInput {
    return _confirmPasswordController.text.isNotEmpty;
  }

  bool get _hasPasswordInputAttempt {
    return _hasPasswordInput || _hasConfirmPasswordInput;
  }

  bool get _hasUnsavedChanges {
    return _hasUsernameInput || _hasPasswordInputAttempt;
  }

  // Matches the registration username length contract.
  // The new username must also differ from the current username.
  bool get _isUsernameValid {
    final value = _normalizedNewUsername;

    return value.length >= 3 &&
        value.length <= 30 &&
        value != _normalizedCurrentUsername;
  }

  bool get _isPasswordValid {
    return AuthValidators.isPasswordPolicyValid(_passwordController.text);
  }

  bool get _isConfirmPasswordValid {
    return _isPasswordValid &&
        _hasConfirmPasswordInput &&
        _confirmPasswordController.text == _passwordController.text;
  }

  bool get _isPasswordUpdateComplete {
    return _hasPasswordInput &&
        _hasConfirmPasswordInput &&
        _isPasswordValid &&
        _isConfirmPasswordValid;
  }

  bool get _hasUsernameError {
    return _hasUsernameInput && !_isUsernameValid;
  }

  bool get _hasPasswordError {
    if (!_hasPasswordInputAttempt) return false;

    if (!_isPasswordValid) return true;

    if (_hasConfirmPasswordInput && !_isConfirmPasswordValid) {
      return true;
    }

    return false;
  }

  bool get _hasIncompletePasswordUpdate {
    return _hasPasswordInputAttempt && !_isPasswordUpdateComplete;
  }

  IconData? get _usernameAccordionStatusIcon {
    if (!_hasUsernameInput) {
      return null;
    }

    return _isUsernameValid
        ? Icons.check_circle_outline_rounded
        : Icons.highlight_off_rounded;
  }

  IconData? get _passwordAccordionStatusIcon {
    if (!_hasPasswordInputAttempt) {
      return null;
    }

    return _isPasswordUpdateComplete
        ? Icons.check_circle_outline_rounded
        : Icons.highlight_off_rounded;
  }

  // Both sections are validated together.
  // An invalid or incomplete input blocks the entire submission.
  bool get _canSave {
    if (_isBusy ||
        _isLoadingUsername ||
        _hasLoadFailed ||
        _isUsernameValidationPending ||
        _isPasswordValidationPending) {
      return false;
    }

    if (_hasUsernameError || _hasPasswordError) {
      return false;
    }

    if (_hasIncompletePasswordUpdate) {
      return false;
    }

    final hasValidUsernameUpdate =
        !_usernameChangeRestricted && _hasUsernameInput && _isUsernameValid;

    final hasValidPasswordUpdate = _isPasswordUpdateComplete;

    return hasValidUsernameUpdate || hasValidPasswordUpdate;
  }

  double get _sectionGap {
    return widget.isCompact ? FixbackSizes.space2 : FixbackSizes.space3;
  }

  @override
  void initState() {
    super.initState();

    _currentUsernameController = TextEditingController();
    _usernameController = TextEditingController();
    _passwordController = TextEditingController();
    _confirmPasswordController = TextEditingController();

    _fieldErrorPulseController = AnimationController(
      vsync: this,
      duration: _fieldErrorFlashDuration,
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

    unawaited(_loadCurrentUsername());
  }

  @override
  void dispose() {
    // Invalidate any pending async operation before disposing state.
    _usernameLoadGeneration++;
    _fieldErrorGeneration++;

    _currentUsernameController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();

    _fieldErrorPulseController.dispose();

    _usernameValidationTimer?.cancel();
    _passwordValidationTimer?.cancel();
    _usernameCooldownTimer?.cancel();

    super.dispose();
  }

  Future<void> _loadCurrentUsername({bool isRetry = false}) async {
    if (!mounted) return;

    final requestGeneration = ++_usernameLoadGeneration;

    if (isRetry) {
      setState(() {
        _isLoadingUsername = true;
      });
    }

    try {
      final accountState = await widget
          .loadCurrentUsername(widget.recoveryGrant)
          .timeout(_requestTimeout);

      if (!mounted || requestGeneration != _usernameLoadGeneration) {
        return;
      }

      final normalized = accountState.username.trim().toLowerCase();

      if (normalized.isEmpty) {
        throw StateError('The current username was empty.');
      }

      final now = DateTime.now().toUtc();
      setState(() {
        _currentUsername = normalized;
        _currentUsernameController.text = normalized;
        _usernameChangeRestricted = accountState.usernameChangeRestricted;
        _usernameChangeAvailableAt = accountState.usernameChangeAvailableAt;
        _serverClockOffset = accountState.serverNow.toUtc().difference(now);
        _isLoadingUsername = false;
        _hasLoadFailed = false;
      });
      _startUsernameCooldownTicker();
    } on TimeoutException {
      if (!mounted || requestGeneration != _usernameLoadGeneration) {
        return;
      }

      setState(() {
        _isLoadingUsername = false;
        _hasLoadFailed = true;
      });

      _showNotification(
        title: 'Request timed out',
        message:
            'The server took too long to load your account. '
            'Please try again.',
        tone: AuthNotificationTone.warning,
      );
    } on ApiException catch (error) {
      if (!mounted || requestGeneration != _usernameLoadGeneration) {
        return;
      }

      setState(() {
        _isLoadingUsername = false;
        _hasLoadFailed = true;
      });

      await _handleLoadException(error);
    } catch (_) {
      if (!mounted || requestGeneration != _usernameLoadGeneration) {
        return;
      }

      setState(() {
        _isLoadingUsername = false;
        _hasLoadFailed = true;
      });

      _showNotification(
        title: 'Account unavailable',
        message: 'We could not load your account details. Please try again.',
        tone: AuthNotificationTone.error,
      );
    }
  }

  void _retryCurrentUsername() {
    if (_isLoadingUsername || !_hasLoadFailed) {
      return;
    }

    // Reuse the same recovery grant. OTP is not restarted.
    unawaited(_loadCurrentUsername(isRetry: true));
  }

  DateTime get _serverAdjustedNow =>
      DateTime.now().toUtc().add(_serverClockOffset);

  Duration get _usernameCooldownRemaining {
    final availableAt = _usernameChangeAvailableAt;
    if (availableAt == null) return Duration.zero;
    final remaining = availableAt.difference(_serverAdjustedNow);
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  void _startUsernameCooldownTicker() {
    _usernameCooldownTimer?.cancel();
    _usernameCooldownTimer = null;

    if (!_usernameChangeRestricted ||
        _usernameChangeAvailableAt == null) {
      return;
    }

    _usernameCooldownTimer = Timer.periodic(
      const Duration(minutes: 1),
      (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        if (_usernameCooldownRemaining <= Duration.zero) {
          timer.cancel();
          _usernameCooldownTimer = null;
          // The backend decides whether the window has actually elapsed.
          unawaited(_loadCurrentUsername(isRetry: true));
          return;
        }

        // A minute-level text refresh uses no motion, respecting Reduce Motion.
        setState(() {});
      },
    );
  }

  String _formatCooldownRemaining() {
    final totalMinutes = _usernameCooldownRemaining.inMinutes;
    final totalHours = (totalMinutes / 60).ceil();
    if (totalHours <= 0) return 'less than 1 hour';
    final days = totalHours ~/ 24;
    final hours = totalHours % 24;
    if (days == 0) return '$hours ${hours == 1 ? 'hour' : 'hours'}';
    if (hours == 0) return '$days ${days == 1 ? 'day' : 'days'}';
    return '$days ${days == 1 ? 'day' : 'days'} '
        '$hours ${hours == 1 ? 'hour' : 'hours'}';
  }

  String _formatUsernameAvailableAt(DateTime value) {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    final local = value.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${months[local.month - 1]} ${local.day}, ${local.year} at $hour:$minute';
  }

  Widget _buildUsernameCooldownInfo(BuildContext context) {
    final colors = FixbackColors.of(context);
    final availableAt = _usernameChangeAvailableAt;
    if (availableAt == null) return const SizedBox.shrink();

    return Container(
      key: const ValueKey('forgot-account-username-cooldown'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space3,
        vertical: FixbackSizes.space3,
      ),
      decoration: BoxDecoration(
        color: colors.infoContainer.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Username recently changed',
            style: FixbackTypography.labelLargeStyle.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: FixbackSizes.space1),
          Text(
            'For account security, usernames can only be changed once every 14 days. You can make another change on ${_formatUsernameAvailableAt(availableAt)}.',
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: FixbackSizes.space2),
          Text(
            'Available again in ${_formatCooldownRemaining()}.',
            key: const ValueKey('forgot-account-username-cooldown-remaining'),
            style: FixbackTypography.labelMediumStyle.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  void _showNotification({
    required String title,
    required String message,
    AuthNotificationTone tone = AuthNotificationTone.error,
  }) {
    widget.onNotification(
      AuthNotificationData(title: title, message: message, tone: tone),
    );
  }

  Future<void> _handleLoadException(ApiException error) async {
    final code = error.code.toLowerCase();

    if (error.isUnauthorized ||
        code == 'recovery_grant_expired' ||
        code == 'recovery_session_expired') {
      await _showRecoveryExpiredDialog();
      return;
    }

    if (error.isRequestTimeout) {
      _showNotification(
        title: 'Request timed out',
        message: 'The server took too long to respond. Please try again.',
        tone: AuthNotificationTone.warning,
      );
      return;
    }

    if (error.isNetworkFailure) {
      _showNotification(
        title: 'Connection problem',
        message:
            'Unable to reach the server. Check your connection and try again.',
        tone: AuthNotificationTone.error,
      );
      return;
    }

    _showNotification(
      title: 'Account unavailable',
      message:
          'We could not load your account details. Please try again later.',
      tone: AuthNotificationTone.error,
    );
  }

  void _triggerFieldErrorPulse() {
    if (!mounted || MediaQuery.of(context).disableAnimations) {
      return;
    }

    _fieldErrorPulseController.forward(from: 0);
  }

  // Accordion state only controls visibility.
  // It must never clear or invalidate the other section's input.
  void _toggleSection(_RecoverySection section) {
    if (_isBusy || _isLoadingUsername || _hasLoadFailed) {
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _activeSection = _activeSection == section ? null : section;
    });
  }

  void _scheduleUsernameValidation() {
    _usernameValidationTimer?.cancel();

    _isUsernameValidationPending = _hasUsernameInput;

    if (!_isUsernameValidationPending) {
      return;
    }

    _usernameValidationTimer = Timer(_validationDebounceDuration, () {
      if (!mounted) return;

      setState(() {
        _isUsernameValidationPending = false;
      });
    });
  }

  void _schedulePasswordValidation() {
    _passwordValidationTimer?.cancel();

    _isPasswordValidationPending = _hasPasswordInputAttempt;

    if (!_isPasswordValidationPending) {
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
    setState(() {
      _scheduleUsernameValidation();

      if (_rejectedField == _RecoveryRejectedField.username) {
        _rejectedField = null;
      }
    });
  }

  void _handlePasswordChanged(String value) {
    setState(() {
      _schedulePasswordValidation();

      if (_rejectedField == _RecoveryRejectedField.password) {
        _rejectedField = null;
      }
    });
  }

  void _handleConfirmPasswordChanged(String value) {
    setState(() {
      _schedulePasswordValidation();
    });
  }

  Future<void> _showFieldRejected({
    required _RecoveryRejectedField field,
    required String title,
    required String message,
  }) async {
    if (!mounted) return;

    final generation = ++_fieldErrorGeneration;

    final section = field == _RecoveryRejectedField.username
        ? _RecoverySection.username
        : _RecoverySection.password;

    final needsExpansion = _activeSection != section;

    setState(() {
      _isSuccess = false;
      _isShowingFieldRejection = true;
      _rejectedField = field;

      // Open the relevant section before focusing its field.
      _activeSection = section;
    });

    if (needsExpansion) {
      await Future<void>.delayed(_accordionDuration);
    }

    if (!mounted || generation != _fieldErrorGeneration) {
      return;
    }

    _triggerFieldErrorPulse();

    await Future<void>.delayed(_fieldErrorFlashDuration);

    if (!mounted || generation != _fieldErrorGeneration) {
      return;
    }

    setState(() {
      if (field == _RecoveryRejectedField.username) {
        _usernameController.clear();
      } else {
        _passwordController.clear();
        _confirmPasswordController.clear();
      }

      _rejectedField = null;
      _isShowingFieldRejection = false;
      _isSubmitting = false;
    });

    if (field == _RecoveryRejectedField.username) {
      _usernameFocusNode.requestFocus();
    } else {
      _confirmPasswordFocusNode.unfocus();
      _passwordFocusNode.requestFocus();
    }

    // Notification appears after the rejected field has been cleared.
    _showNotification(
      title: title,
      message: message,
      tone: AuthNotificationTone.warning,
    );
  }

  Future<void> _handleApiException(ApiException error) async {
    final code = error.code.toLowerCase();

    if (error.isRateLimited || code == 'too_many_requests') {
      _restoreSubmissionState();

      final seconds = (error.retryAfterSeconds ?? 1).clamp(1, 86400).toInt();

      await _showRateLimitDialog(Duration(seconds: seconds));

      return;
    }

    if (code == 'username_change_cooldown') {
      _restoreSubmissionState();
      _usernameController.clear();
      await _loadCurrentUsername(isRetry: true);
      _showNotification(
        title: 'Username change unavailable',
        message: 'You can change your username again after the 14-day cooldown.',
        tone: AuthNotificationTone.warning,
      );
      return;
    }

    if (code == 'username_taken' ||
        code == 'username_already_used' ||
        code == 'username_unavailable' ||
        code == 'username_exists') {
      await _showFieldRejected(
        field: _RecoveryRejectedField.username,
        title: 'Username unavailable',
        message: 'This username is already in use. Please choose another.',
      );
      return;
    }

    if (code == 'invalid_username' || code == 'username_invalid') {
      await _showFieldRejected(
        field: _RecoveryRejectedField.username,
        title: 'Invalid username',
        message: 'This username cannot be used. Please choose another.',
      );
      return;
    }

    if (code == 'invalid_password' ||
        code == 'weak_password' ||
        code == 'password_policy_failed') {
      await _showFieldRejected(
        field: _RecoveryRejectedField.password,
        title: 'Invalid password',
        message: 'This password was rejected. Please choose another password.',
      );
      return;
    }

    if (error.isUnauthorized ||
        code == 'recovery_grant_expired' ||
        code == 'recovery_session_expired') {
      _restoreSubmissionState();
      await _showRecoveryExpiredDialog();
      return;
    }

    _restoreSubmissionState();

    if (error.isRequestTimeout) {
      _showNotification(
        title: 'Request timed out',
        message: 'The server took too long to respond. Please try again.',
        tone: AuthNotificationTone.warning,
      );
      return;
    }

    if (error.isNetworkFailure) {
      _showNotification(
        title: 'Connection problem',
        message:
            'Unable to reach the server. Check your connection and try again.',
        tone: AuthNotificationTone.error,
      );
      return;
    }

    _showNotification(
      title: 'Account update unavailable',
      message:
          'Unable to update your account right now. Please try again later.',
      tone: AuthNotificationTone.error,
    );
  }

  void _restoreSubmissionState() {
    if (!mounted) return;

    setState(() {
      _isSubmitting = false;
      _isSuccess = false;
      _isShowingFieldRejection = false;
    });
  }

  Future<void> _waitForMinimumLoading(Stopwatch clock) async {
    final remaining = _minimumLoadingDuration - clock.elapsed;

    if (remaining > Duration.zero) {
      await Future<void>.delayed(remaining);
    }
  }

  Future<void> _handleSave() async {
    if (!_canSave) return;

    FocusScope.of(context).unfocus();

    final confirmed = await _showConfirmChangesDialog(
      includesUsernameChange: !_usernameChangeRestricted && _hasUsernameInput,
    );

    if (!mounted || confirmed != true) {
      return;
    }

    await Future<void>.delayed(_dialogPause);

    if (!mounted || !_canSave) {
      return;
    }

    // Submit every valid change, regardless of the currently expanded menu.
    final newUsername = !_usernameChangeRestricted && _hasUsernameInput
        ? _normalizedNewUsername
        : null;

    final newPassword = _hasPasswordInput ? _passwordController.text : null;

    final loadingClock = Stopwatch()..start();

    setState(() {
      _isSubmitting = true;
      _isSuccess = false;
    });

    try {
      await widget
          .updateCredential(
            recoveryGrant: widget.recoveryGrant,
            newUsername: newUsername,
            newPassword: newPassword,
          )
          .timeout(_requestTimeout);
    } on TimeoutException {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      _restoreSubmissionState();

      _showNotification(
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

      _showNotification(
        title: 'Unexpected server error',
        message:
            'Something went wrong while updating your account. '
            'Please try again later.',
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

    _showNotification(
      title: 'Account updated',
      message: 'Your account credentials have been updated successfully.',
      tone: AuthNotificationTone.success,
    );

    await Future<void>.delayed(_successHoldDuration);

    if (!mounted) return;

    widget.onCompleted();
  }

  Future<bool?> _showConfirmChangesDialog({
    required bool includesUsernameChange,
  }) {
    return _showChoiceDialog(
      icon: Icons.manage_accounts_outlined,
      title: 'Confirm Changes',
      description: includesUsernameChange
          ? 'Username changes are limited to once every 14 days. The 14-day period starts after this change is successfully saved.'
          : 'Are you sure you want to apply these account changes?',
      confirmLabel: 'CONFIRM',
      cancelLabel: 'CANCEL',
      confirmIsDestructive: false,
    );
  }

  Future<void> _showExitDialog() async {
    if (!_hasUnsavedChanges) {
      widget.onExit();
      return;
    }

    final result = await _showChoiceDialog(
      icon: Icons.warning_amber_rounded,
      title: 'Leave Account Recovery?',
      description: 'Your unsaved changes will be lost if you leave now.',
      confirmLabel: 'DISCARD',
      cancelLabel: 'CANCEL',
      confirmIsDestructive: true,
    );

    if (!mounted || result != true) {
      return;
    }

    widget.onExit();
  }

  Future<bool?> _showChoiceDialog({
    required IconData icon,
    required String title,
    required String description,
    required String confirmLabel,
    required String cancelLabel,
    required bool confirmIsDestructive,
  }) {
    return showAuthAnchoredDialog<bool>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = FixbackColors.of(dialogContext);

        final foreground = confirmIsDestructive
            ? colors.warning
            : theme.colorScheme.primary;

        final background = confirmIsDestructive
            ? colors.warningContainer
            : colors.infoContainer;

        return AuthAnchoredDialog(
          icon: icon,
          foregroundColor: foreground,
          iconBackground: background,
          title: title,
          description: description,
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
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
                    cancelLabel,
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop(true);
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AuthFieldFrame.controlHeight,
                    ),
                    backgroundColor: confirmIsDestructive
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                    foregroundColor: confirmIsDestructive
                        ? theme.colorScheme.onError
                        : theme.colorScheme.onPrimary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                  ),
                  child: Text(
                    confirmLabel,
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: confirmIsDestructive
                          ? theme.colorScheme.onError
                          : theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showRateLimitDialog(Duration retryAfter) async {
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
            title: 'Account Update Temporarily Paused',
            description:
                'Too many account update attempts have been made. '
                'Please wait before trying again.',
            actions: AuthRateLimitCountdown(
              retryAfter: retryAfter,
              foregroundColor: colors.warning,
              containerColor: colors.warningContainer,
              onCompleted: () {
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              },
            ),
          );
        },
      );
    } finally {
      _rateLimitDialogOpen = false;
    }
  }

  Future<void> _showRecoveryExpiredDialog() async {
    await showAuthAnchoredDialog<void>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.timer_off_outlined,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Recovery Session Expired',
          description:
              'Your recovery session has expired. '
              'Start account recovery again to continue.',
          actions: SizedBox(
            width: double.infinity,
            child: FilledButton(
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
                'START OVER',
                style: FixbackTypography.labelLargeStyle.copyWith(
                  color: theme.colorScheme.onPrimary,
                ),
              ),
            ),
          ),
        );
      },
    );

    if (!mounted) return;

    widget.onExit();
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

  Widget _buildAccordion({
    required _RecoverySection section,
    required String title,
    required Widget content,
    required IconData? statusIcon,
    required bool isValidating,
  }) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final expanded = _activeSection == section;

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
            onTap: _isBusy || _isLoadingUsername || _hasLoadFailed
                ? null
                : () => _toggleSection(section),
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
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) {
                          final curvedAnimation = CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          );

                          return FadeTransition(
                            opacity: curvedAnimation,
                            child: ScaleTransition(
                              scale: Tween<double>(
                                begin: 0.82,
                                end: 1,
                              ).animate(curvedAnimation),
                              child: child,
                            ),
                          );
                        },
                        child: isValidating
                            ? SizedBox(
                                key: ValueKey(
                                  'recovery-status-pending-${section.index}',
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
                                key: ValueKey('recovery-status-empty'),
                              )
                            : Icon(
                                statusIcon,
                                key: ValueKey<int>(statusIcon.codePoint),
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
                      color: colors.textSecondary,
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

  Widget _buildCurrentUsernameField(BuildContext context) {
    final colors = FixbackColors.of(context);

    return AuthFieldFrame(
      label: 'Current Username',
      placeholder: null,
      inputBuilder: (context, decoration) {
        return TextField(
          key: const ValueKey('forgot-account-current-username-input'),
          controller: _currentUsernameController,
          readOnly: true,
          enableInteractiveSelection: false,
          textAlignVertical: TextAlignVertical.center,
          style: FixbackTypography.bodyMediumStyle.copyWith(
            color: colors.textSecondary,
          ),
          decoration: decoration.copyWith(
            filled: true,
            fillColor: colors.surfaceContainer.withValues(alpha: 0.45),
            hintText: _isLoadingUsername ? 'Loading username...' : null,
            suffixIcon: _isLoadingUsername
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Icon(
                    Icons.lock_outline_rounded,
                    color: colors.textSecondary,
                    size: 18,
                  ),
            suffixIconConstraints: const BoxConstraints.tightFor(
              width: 42,
              height: 44,
            ),
          ),
        );
      },
    );
  }

  Widget _buildUsernameLoadError(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Container(
      key: const ValueKey('forgot-account-username-load-error'),
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space3,
        vertical: FixbackSizes.space2,
      ),
      decoration: BoxDecoration(
        color: colors.warningContainer.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'We could not load your current username. '
              'Check your connection and retry.',
              style: FixbackTypography.bodySmallStyle.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('forgot-account-load-username-retry'),
            onPressed: _isLoadingUsername ? null : _retryCurrentUsername,
            child: _isLoadingUsername
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('RETRY'),
          ),
        ],
      ),
    );
  }

  Widget _buildUsernameField(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final value = _usernameController.text;

    final Color? semanticBorderColor;

    if (_rejectedField == _RecoveryRejectedField.username) {
      semanticBorderColor = theme.colorScheme.error;
    } else if (value.isEmpty) {
      semanticBorderColor = null;
    } else if (_isUsernameValid) {
      semanticBorderColor = colors.success;
    } else {
      semanticBorderColor = theme.colorScheme.error;
    }

    return AuthFieldFrame(
      label: 'New Username',
      placeholder: 'e.g. endruw',
      semanticBorderColor: semanticBorderColor,
      resetPulse: _rejectedField == _RecoveryRejectedField.username
          ? _fieldErrorPulse
          : null,
      inputBuilder: (context, decoration) {
        return TextField(
          key: const ValueKey('forgot-account-new-username-input'),
          controller: _usernameController,
          focusNode: _usernameFocusNode,
          enabled: !_isBusy && !_isLoadingUsername && !_hasLoadFailed,
          inputFormatters: const [_RecoveryLowercaseFormatter()],
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textAlignVertical: TextAlignVertical.center,
          onChanged: _handleUsernameChanged,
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

    if (_rejectedField == _RecoveryRejectedField.password) {
      semanticBorderColor = theme.colorScheme.error;
    } else if (password.isEmpty) {
      semanticBorderColor = null;
    } else if (_isPasswordValid) {
      semanticBorderColor = colors.success;
    } else {
      semanticBorderColor = theme.colorScheme.error;
    }

    return AuthFieldFrame(
      label: 'New Password',
      placeholder: 'Create a password',
      semanticBorderColor: semanticBorderColor,
      resetPulse: _rejectedField == _RecoveryRejectedField.password
          ? _fieldErrorPulse
          : null,
      inputBuilder: (context, decoration) {
        return TextField(
          key: const ValueKey('forgot-account-new-password-input'),
          controller: _passwordController,
          focusNode: _passwordFocusNode,
          enabled: !_isBusy,
          textInputAction: TextInputAction.next,
          obscureText: _isPasswordObscure,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textAlignVertical: TextAlignVertical.center,
          onChanged: _handlePasswordChanged,
          onSubmitted: (_) {
            _confirmPasswordFocusNode.requestFocus();
          },
          style: FixbackTypography.bodyMediumStyle.copyWith(
            color: theme.colorScheme.onSurface,
          ),
          decoration: decoration.copyWith(
            suffixIcon: IconButton(
              onPressed: _isBusy
                  ? null
                  : () {
                      setState(() {
                        _isPasswordObscure = !_isPasswordObscure;
                      });
                    },
              tooltip: _isPasswordObscure ? 'Show passwords' : 'Hide passwords',
              constraints: const BoxConstraints.tightFor(
                width: AuthFieldFrame.iconControlSize,
                height: AuthFieldFrame.iconControlSize,
              ),
              padding: EdgeInsets.zero,
              icon: Icon(
                _isPasswordObscure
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

    final value = _confirmPasswordController.text;

    final Color? semanticBorderColor;

    if (_rejectedField == _RecoveryRejectedField.password) {
      semanticBorderColor = theme.colorScheme.error;
    } else if (value.isEmpty) {
      semanticBorderColor = null;
    } else if (_isConfirmPasswordValid) {
      semanticBorderColor = colors.success;
    } else {
      semanticBorderColor = theme.colorScheme.error;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AuthFieldFrame(
          label: 'Confirm Password',
          placeholder: 'Re-enter your password',
          semanticBorderColor: semanticBorderColor,
          resetPulse: _rejectedField == _RecoveryRejectedField.password
              ? _fieldErrorPulse
              : null,
          inputBuilder: (context, decoration) {
            return TextField(
              key: const ValueKey('forgot-account-confirm-password-input'),
              controller: _confirmPasswordController,
              focusNode: _confirmPasswordFocusNode,
              enabled: !_isBusy,
              textInputAction: TextInputAction.done,
              obscureText: _isPasswordObscure,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              textAlignVertical: TextAlignVertical.center,
              onChanged: _handleConfirmPasswordChanged,
              onSubmitted: (_) {
                if (_canSave) {
                  unawaited(_handleSave());
                }
              },
              style: FixbackTypography.bodyMediumStyle.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              decoration: decoration,
            );
          },
        ),
        const SizedBox(height: FixbackSizes.space1),
      ],
    );
  }

  Widget _buildSaveButton(BuildContext context) {
    final theme = Theme.of(context);

    final idleForeground = theme.colorScheme.onPrimary;

    return SizedBox(
      height: AuthFieldFrame.controlHeight,
      width: double.infinity,
      child: AuthMorphingButton(
        buttonKey: const ValueKey('forgot-account-save-changes-button'),
        isLoading: _isSubmitting,
        isSuccess: _isSuccess,
        isEnabled: _canSave,
        onPressed: () => unawaited(_handleSave()),
        idleBackgroundColor: theme.colorScheme.primary,
        idleForegroundColor: idleForeground,
        disabledIdleBackgroundColor: theme.colorScheme.primary.withValues(alpha: 0.45),
        disabledIdleForegroundColor: theme.colorScheme.onPrimary,
        morphBackgroundColor: theme.colorScheme.primary,
        morphForegroundColor: theme.colorScheme.onPrimary,
        idleChild: Text(
          'SAVE CHANGES',
          style: FixbackTypography.labelLargeStyle.copyWith(
            color: idleForeground,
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
      key: const ValueKey('forgot-account-layer-3-content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: AuthIconActionButton(
            key: const ValueKey('forgot-account-layer3-exit'),
            icon: Icons.close_rounded,
            tooltip: 'Exit account recovery',
            semanticLabel: 'Exit account recovery',
            enabled: !_isBusy,
            onPressed: _showExitDialog,
          ),
        ),
        SizedBox(
          height: widget.isCompact ? FixbackSizes.space1 : FixbackSizes.space2,
        ),
        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Update Your Account',
          subtitle: "Choose what you'd like to update.",
        ),
        SizedBox(height: _sectionGap),
        const AuthFlowProgress(currentStep: 3, totalSteps: 3),
        SizedBox(height: _sectionGap),
        if (_hasLoadFailed) ...[
          _buildUsernameLoadError(context),
          SizedBox(height: _sectionGap),
        ],

        // Username accordion.
        _buildAccordion(
          section: _RecoverySection.username,
          title: 'Change Username',
          statusIcon: _usernameAccordionStatusIcon,
          isValidating: _isUsernameValidationPending,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildRequirementText(
                'Lowercase · Different from current username · Must be available',
              ),
              _buildCurrentUsernameField(context),
              const SizedBox(height: FixbackSizes.space2),
              if (_usernameChangeRestricted)
                _buildUsernameCooldownInfo(context)
              else
                _buildUsernameField(context),
            ],
          ),
        ),

        SizedBox(height: _sectionGap),

        // Password accordion.
        _buildAccordion(
          section: _RecoverySection.password,
          title: 'Change Password',
          statusIcon: _passwordAccordionStatusIcon,
          isValidating: _isPasswordValidationPending,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildRequirementText(
                '8+ characters · uppercase · lowercase · number · symbol · passwords must match',
              ),
              _buildPasswordField(context),
              const SizedBox(height: FixbackSizes.space2),
              _buildConfirmPasswordField(context),
            ],
          ),
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space3 : FixbackSizes.space4,
        ),

        _buildSaveButton(context),
      ],
    );
  }
}

class _RecoveryLowercaseFormatter extends TextInputFormatter {
  const _RecoveryLowercaseFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) {
      return newValue;
    }

    final normalizedText = newValue.text
        .replaceAll(RegExp(r'\s+'), '')
        .toLowerCase();

    if (normalizedText == newValue.text) {
      return newValue;
    }

    int mapOffset(int offset) {
      if (offset < 0) {
        return normalizedText.length;
      }

      final safeOffset = offset.clamp(0, newValue.text.length).toInt();

      return newValue.text
          .substring(0, safeOffset)
          .replaceAll(RegExp(r'\s+'), '')
          .toLowerCase()
          .length;
    }

    final selection = newValue.selection;

    return newValue.copyWith(
      text: normalizedText,
      selection: TextSelection(
        baseOffset: mapOffset(selection.baseOffset),
        extentOffset: mapOffset(selection.extentOffset),
        affinity: selection.affinity,
        isDirectional: selection.isDirectional,
      ),
      composing: TextRange.empty,
    );
  }
}
