import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_anchored_dialog.dart';
import 'auth_brand_header.dart';
import 'auth_countdown_display.dart';
import 'auth_email_field.dart';
import 'auth_field_frame.dart';
import 'auth_icon_action_button.dart';
import 'auth_morphing_button.dart';
import 'auth_registration_progress.dart';
import 'registration_email_debug_fixture.dart';

typedef RegistrationContinueCallback = void Function(String email);

typedef RegistrationEmailConflictChecker =
    Future<RegistrationEmailCheckResult> Function(String email);

enum _AccountAlreadyExistsAction { exit, login, recovery }

class RegistrationLayer1Content extends StatefulWidget {
  const RegistrationLayer1Content({
    required this.onBack,
    required this.onContinue,
    required this.onForgotAccount,
    required this.onRequestTimeout,
    this.initialEmail = '',
    this.onEmailChanged,
    this.cardAnchorKey,
    this.checkEmailConflict,
    this.isCompact = false,
    super.key,
  });

  final VoidCallback onBack;
  final RegistrationContinueCallback onContinue;
  final VoidCallback onForgotAccount;
  final VoidCallback onRequestTimeout;

  final String initialEmail;
  final ValueChanged<String>? onEmailChanged;

  final GlobalKey? cardAnchorKey;
  final RegistrationEmailConflictChecker? checkEmailConflict;

  final bool isCompact;

  @override
  State<RegistrationLayer1Content> createState() =>
      _RegistrationLayer1ContentState();
}

class _RegistrationLayer1ContentState extends State<RegistrationLayer1Content> {
  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);

  static const Duration _successHoldDuration = Duration(milliseconds: 450);

  static const Duration _pauseAfterModalClose = Duration(milliseconds: 80);

  static const Duration _requestTimeout = Duration(seconds: 12);

  static const Duration _rateLimitDialogMinimum = Duration(seconds: 1);

  late final TextEditingController _emailController;

  final FocusNode _emailFocusNode = FocusNode();

  String? _emailError;

  bool _isProcessing = false;
  bool _isCheckingEmail = false;
  bool _isCheckSuccessful = false;

  bool get _isEmailValid {
    return _isValidEmailSyntax(_emailController.text.trim());
  }

  bool get _canContinue {
    return _isEmailValid && !_isProcessing;
  }

  double get _sectionGap {
    return widget.isCompact
        ? FixbackSizes.space5
        : FixbackSizes.space5 + FixbackSizes.space1;
  }

  @override
  void initState() {
    super.initState();

    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocusNode.dispose();

    super.dispose();
  }

  bool _isValidEmailSyntax(String value) {
    final email = value.trim();

    if (email.isEmpty || email.length > 254) return false;
    if (email.contains(RegExp(r'\s'))) return false;
    if (email.split('@').length != 2) return false;

    final atIndex = email.indexOf('@');

    final localPart = email.substring(0, atIndex);
    final domain = email.substring(atIndex + 1);

    if (localPart.isEmpty ||
        localPart.length > 64 ||
        domain.isEmpty ||
        domain.length > 253) {
      return false;
    }

    if (localPart.startsWith('.') ||
        localPart.endsWith('.') ||
        localPart.contains('..')) {
      return false;
    }

    final validLocalPart = RegExp(r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+$");

    if (!validLocalPart.hasMatch(localPart)) {
      return false;
    }

    final labels = domain.split('.');

    if (labels.length < 2) return false;

    for (final label in labels) {
      if (label.isEmpty || label.length > 63) {
        return false;
      }

      if (label.startsWith('-') || label.endsWith('-')) {
        return false;
      }

      if (!RegExp(r'^[A-Za-z0-9-]+$').hasMatch(label)) {
        return false;
      }
    }

    return labels.last.length >= 2;
  }

  void _handleEmailChanged(String value) {
    widget.onEmailChanged?.call(value);

    if (_emailError == null) return;

    setState(() {
      _emailError = null;
    });
  }

  Future<void> _waitForMinimumLoading(Stopwatch clock) async {
    final remaining = _minimumLoadingDuration - clock.elapsed;

    if (remaining > Duration.zero) {
      await Future<void>.delayed(remaining);
    }
  }

  void _restoreAfterRequest() {
    if (!mounted) return;

    setState(() {
      _isProcessing = false;
      _isCheckingEmail = false;
      _isCheckSuccessful = false;
    });
  }

  Future<void> _handleContinue() async {
    if (_isProcessing) return;

    final email = _emailController.text.trim().toLowerCase();

    if (!_isValidEmailSyntax(email)) {
      setState(() {
        _emailError = email.isEmpty
            ? 'Email address is required.'
            : 'Enter a valid email address.';
      });

      _emailFocusNode.requestFocus();
      return;
    }

    FocusScope.of(context).unfocus();

    final loadingClock = Stopwatch()..start();

    setState(() {
      _emailError = null;
      _isProcessing = true;
      _isCheckingEmail = true;
      _isCheckSuccessful = false;
    });

    final checker =
        widget.checkEmailConflict ?? RegistrationEmailDebugFixture.check;

    late final RegistrationEmailCheckResult result;

    try {
      result = await checker(email).timeout(_requestTimeout);
    } on TimeoutException {
      await _waitForMinimumLoading(loadingClock);

      _restoreAfterRequest();

      if (!mounted) return;

      widget.onRequestTimeout();
      return;
    } catch (_) {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      setState(() {
        _isProcessing = false;
        _isCheckingEmail = false;
        _isCheckSuccessful = false;
        _emailError = 'We could not check this email. Please try again.';
      });

      _emailFocusNode.requestFocus();
      return;
    }

    await _waitForMinimumLoading(loadingClock);

    if (!mounted) return;

    switch (result.status) {
      case RegistrationEmailCheckStatus.rateLimited:
        setState(() {
          _isCheckingEmail = false;
          _isCheckSuccessful = false;
        });

        await Future<void>.delayed(AuthMorphingButton.morphDuration);

        if (!mounted) return;

        await _showEmailRateLimitDialog(result.retryAfter);

        if (!mounted) return;

        setState(() {
          _isProcessing = false;
        });

        return;

      case RegistrationEmailCheckStatus.alreadyUsed:
        setState(() {
          _isCheckingEmail = false;
          _isCheckSuccessful = false;
        });

        await Future<void>.delayed(AuthMorphingButton.morphDuration);

        if (!mounted) return;

        final action = await _showAccountAlreadyExistsDialog();

        if (!mounted) return;

        if (action == _AccountAlreadyExistsAction.login) {
          await Future<void>.delayed(_pauseAfterModalClose);

          if (!mounted) return;

          widget.onBack();
          return;
        }

        if (action == _AccountAlreadyExistsAction.recovery) {
          await Future<void>.delayed(_pauseAfterModalClose);

          if (!mounted) return;

          widget.onForgotAccount();
          return;
        }

        setState(() {
          _isProcessing = false;
        });

        return;

      case RegistrationEmailCheckStatus.available:
        setState(() {
          _isCheckSuccessful = true;
        });

        await Future<void>.delayed(_successHoldDuration);

        if (!mounted) return;

        setState(() {
          _isCheckingEmail = false;
          _isCheckSuccessful = false;
        });

        await Future<void>.delayed(AuthMorphingButton.morphDuration);

        if (!mounted) return;

        setState(() {
          _isProcessing = false;
        });

        widget.onContinue(email);
        return;
    }
  }

  Future<void> _showEmailRateLimitDialog(Duration retryAfter) async {
    final safeRetryAfter = retryAfter < _rateLimitDialogMinimum
        ? _rateLimitDialogMinimum
        : retryAfter;

    await showAuthAnchoredDialog<void>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.mark_email_unread_rounded,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Email validation paused',
          description:
              'Too many email validation requests have been made. '
              'Please wait before checking this address again.',
          extra: AuthRateLimitCountdown(retryAfter: safeRetryAfter),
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
              child: const Text('GOT IT'),
            ),
          ),
        );
      },
    );
  }

  Future<_AccountAlreadyExistsAction?> _showAccountAlreadyExistsDialog() {
    return showAuthAnchoredDialog<_AccountAlreadyExistsAction>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.info_outline_rounded,
          foregroundColor: colors.info,
          iconBackground: colors.infoContainer,
          title: 'An account is already associated with this email address.',
          description: 'Choose how you would like to continue.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            semanticLabel: 'Close account information',
            onPressed: () {
              Navigator.of(dialogContext).pop(_AccountAlreadyExistsAction.exit);
            },
          ),
          extra: const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthDialogInformationOption(
                title: 'Login',
                description:
                    'Navigate to sign in using your existing FIXBACK '
                    'username and password.',
              ),
              SizedBox(height: FixbackSizes.space3),
              AuthDialogInformationOption(
                title: 'Recovery',
                description:
                    'Navigate to account recovery to retrieve your '
                    'username or reset your password.',
              ),
            ],
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('account-exists-login'),
                  onPressed: () {
                    Navigator.of(dialogContext)
                        .pop(_AccountAlreadyExistsAction.login);
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AuthFieldFrame.controlHeight,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: FixbackSizes.space2,
                    ),
                    side: BorderSide(color: colors.borderSubtle),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                  ),
                  child: Text(
                    'LOGIN',
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: theme.colorScheme.primary,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('account-exists-recovery'),
                  onPressed: () {
                    Navigator.of(dialogContext)
                        .pop(_AccountAlreadyExistsAction.recovery);
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(
                      AuthFieldFrame.controlHeight,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: FixbackSizes.space2,
                    ),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                  ),
                  child: Text(
                    'RECOVERY',
                    style: FixbackTypography.labelLargeStyle.copyWith(
                      color: theme.colorScheme.onPrimary,
                      letterSpacing: 0.4,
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

  Widget _buildContinueButton(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final isLoading = _isCheckingEmail && !_isCheckSuccessful;
    final isSuccess = _isCheckingEmail && _isCheckSuccessful;

    final idleForegroundColor = (_canContinue || _isProcessing)
        ? theme.colorScheme.onPrimary
        : colors.textSecondary;

    final disabledBackgroundColor = _isProcessing
        ? theme.colorScheme.primary
        : colors.surfaceContainer;

    final disabledForegroundColor = _isProcessing
        ? theme.colorScheme.onPrimary
        : colors.textSecondary;

    return SizedBox(
      height: AuthFieldFrame.controlHeight,
      width: double.infinity,
      child: AuthMorphingButton(
        buttonKey: const ValueKey('registration-continue-button'),
        isLoading: isLoading,
        isSuccess: isSuccess,
        isEnabled: _canContinue,
        onPressed: () => unawaited(_handleContinue()),
        idleBackgroundColor: theme.colorScheme.primary,
        idleForegroundColor: idleForegroundColor,
        disabledIdleBackgroundColor: disabledBackgroundColor,
        disabledIdleForegroundColor: disabledForegroundColor,
        morphBackgroundColor: theme.colorScheme.primary,
        morphForegroundColor: theme.colorScheme.onPrimary,
        idleChild: Text(
          'CONTINUE',
          style: FixbackTypography.labelLargeStyle.copyWith(
            color: idleForegroundColor,
            letterSpacing: 0.5,
          ),
        ),
        loadingChild: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: theme.colorScheme.onPrimary,
          ),
        ),
        successChild: Icon(
          Icons.check_rounded,
          color: theme.colorScheme.onPrimary,
          size: 23,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('registration-layer-1-content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: AuthIconActionButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Back to sign in',
            semanticLabel: 'Back to sign in',
            enabled: !_isProcessing,
            onPressed: widget.onBack,
          ),
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space3 : FixbackSizes.space4,
        ),

        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Create your account',
          subtitle: 'Start by verifying your email address.',
        ),

        SizedBox(height: _sectionGap),

        const AuthRegistrationProgress(currentStep: 1, totalSteps: 3),

        SizedBox(height: _sectionGap),

        AuthEmailField(
          controller: _emailController,
          focusNode: _emailFocusNode,
          placeholder: 'example@mail.com',
          inputKey: const ValueKey('registration-email-input'),
          textInputAction: TextInputAction.done,
          errorText: _emailError,
          enabled: !_isProcessing,
          onChanged: _handleEmailChanged,
          onFieldSubmitted: (_) {
            if (_canContinue) {
              unawaited(_handleContinue());
            }
          },
        ),

        const SizedBox(height: 24),

        _buildContinueButton(context),
      ],
    );
  }
}
