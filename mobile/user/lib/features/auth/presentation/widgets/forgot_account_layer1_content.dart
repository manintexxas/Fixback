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
import 'forgot_account_debug_fixture.dart';

typedef ForgotAccountChecker = Future<ForgotAccountCheckResult> Function(
  String email,
);

typedef ForgotAccountCallback = void Function(String email);

enum _AccountNotFoundAction { close, createAccount }

class ForgotAccountLayer1Content extends StatefulWidget {
  const ForgotAccountLayer1Content({
    required this.onBack,
    required this.onContinue,
    required this.onCreateAccount,
    required this.onRequestTimeout,
    this.initialEmail = '',
    this.onEmailChanged,
    this.checkAccount,
    this.cardAnchorKey,
    this.isCompact = false,
    super.key,
  });

  final VoidCallback onBack;

  final ForgotAccountCallback onContinue;
  final ForgotAccountCallback onCreateAccount;

  final VoidCallback onRequestTimeout;

  final String initialEmail;
  final ValueChanged<String>? onEmailChanged;

  final ForgotAccountChecker? checkAccount;

  final GlobalKey? cardAnchorKey;

  final bool isCompact;

  @override
  State<ForgotAccountLayer1Content> createState() =>
      _ForgotAccountLayer1ContentState();
}

class _ForgotAccountLayer1ContentState
    extends State<ForgotAccountLayer1Content> {
  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);

  static const Duration _successHoldDuration = Duration(milliseconds: 450);

  static const Duration _pauseAfterModalClose = Duration(milliseconds: 80);

  static const Duration _requestTimeout = Duration(seconds: 12);

  late final TextEditingController _emailController;

  final FocusNode _emailFocusNode = FocusNode();

  String? _emailError;

  bool _hasAttemptedContinue = false;

  bool _isProcessing = false;
  bool _isCheckingAccount = false;
  bool _isCheckSuccessful = false;

  bool get _canContinue {
    return _isValidEmailSyntax(_emailController.text) && !_isProcessing;
  }

  double get _sectionGap {
    return widget.isCompact
        ? FixbackSizes.space4
        : FixbackSizes.space4 + FixbackSizes.space1;
  }

  @override
  void initState() {
    super.initState();

    _emailController = TextEditingController(
      text: widget.initialEmail.toLowerCase(),
    );
  }

  @override
  void didUpdateWidget(covariant ForgotAccountLayer1Content oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialEmail != widget.initialEmail) {
      final email = widget.initialEmail.toLowerCase();

      _emailController.value = TextEditingValue(
        text: email,
        selection: TextSelection.collapsed(offset: email.length),
      );
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocusNode.dispose();

    super.dispose();
  }

  bool _isValidEmailSyntax(String value) {
    final email = value.trim();

    if (email.isEmpty || email.length > 254) {
      return false;
    }

    final atIndex = email.indexOf('@');

    if (atIndex <= 0 || atIndex != email.lastIndexOf('@')) {
      return false;
    }

    final localPart = email.substring(0, atIndex);
    final domain = email.substring(atIndex + 1);

    if (localPart.length > 64 || domain.isEmpty || domain.length > 253) {
      return false;
    }

    if (localPart.startsWith('.') ||
        localPart.endsWith('.') ||
        localPart.contains('..')) {
      return false;
    }

    if (email.contains(RegExp(r'\s'))) {
      return false;
    }

    final domainLabels = domain.split('.');

    if (domainLabels.length < 2) {
      return false;
    }

    return domainLabels.every((label) {
      if (label.isEmpty || label.length > 63) {
        return false;
      }

      if (label.startsWith('-') || label.endsWith('-')) {
        return false;
      }

      return RegExp(r'^[A-Za-z0-9-]+$').hasMatch(label);
    });
  }

  void _handleEmailChanged(String value) {
    widget.onEmailChanged?.call(value);

    if (!mounted) return;

    setState(() {
      if (!_hasAttemptedContinue) {
        _emailError = null;
      } else if (value.trim().isEmpty) {
        _emailError = null;
      } else if (_isValidEmailSyntax(value)) {
        _emailError = null;
      } else {
        _emailError = 'Enter a valid email address.';
      }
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
      _isCheckingAccount = false;
      _isCheckSuccessful = false;
    });
  }

  void _showEmailError(String message) {
    if (!mounted) return;

    setState(() {
      _isProcessing = false;
      _isCheckingAccount = false;
      _isCheckSuccessful = false;
      _emailError = message;
    });

    _emailFocusNode.requestFocus();
  }

  Future<void> _handleContinue() async {
    if (_isProcessing) return;

    final email = _emailController.text.trim().toLowerCase();

    setState(() {
      _hasAttemptedContinue = true;
    });

    if (email.isEmpty) {
      setState(() {
        _emailError = 'Email address is required.';
      });

      _emailFocusNode.requestFocus();
      return;
    }

    if (!_isValidEmailSyntax(email)) {
      setState(() {
        _emailError = 'Enter a valid email address.';
      });

      _emailFocusNode.requestFocus();
      return;
    }

    FocusScope.of(context).unfocus();

    final loadingClock = Stopwatch()..start();

    setState(() {
      _emailError = null;
      _isProcessing = true;
      _isCheckingAccount = true;
      _isCheckSuccessful = false;
    });

    final checker = widget.checkAccount ?? ForgotAccountDebugFixture.check;

    late final ForgotAccountCheckResult result;

    try {
      result = await checker(email).timeout(_requestTimeout);
    } on TimeoutException {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      _restoreAfterRequest();
      widget.onRequestTimeout();
      return;
    } catch (_) {
      await _waitForMinimumLoading(loadingClock);

      if (!mounted) return;

      _showEmailError('We could not check this account. Please try again.');

      return;
    }

    await _waitForMinimumLoading(loadingClock);

    if (!mounted) return;

    switch (result.status) {
      case ForgotAccountCheckStatus.rateLimited:
        setState(() {
          _isCheckingAccount = false;
          _isCheckSuccessful = false;
        });

        await Future<void>.delayed(AuthMorphingButton.morphDuration);

        if (!mounted) return;

        await _showRateLimitDialog(result.retryAfter);

        if (!mounted) return;

        setState(() {
          _isProcessing = false;
        });

        return;

      case ForgotAccountCheckStatus.accountNotFound:
        setState(() {
          _isCheckingAccount = false;
          _isCheckSuccessful = false;
        });

        await Future<void>.delayed(AuthMorphingButton.morphDuration);

        if (!mounted) return;

        final action = await _showAccountNotFoundDialog();

        if (!mounted) return;

        if (action == _AccountNotFoundAction.createAccount) {
          await Future<void>.delayed(_pauseAfterModalClose);

          if (!mounted) return;

          widget.onCreateAccount(email);
          return;
        }

        setState(() {
          _isProcessing = false;
        });

        return;

      case ForgotAccountCheckStatus.accountFound:
        setState(() {
          _isCheckSuccessful = true;
        });

        await Future<void>.delayed(_successHoldDuration);

        if (!mounted) return;

        setState(() {
          _isCheckingAccount = false;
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

  Future<void> _showRateLimitDialog(Duration retryAfter) async {
    await showAuthAnchoredDialog<void>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.security_rounded,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Account Lookup Paused',
          description:
              'Too many account lookup requests have been made. '
              'Please wait before trying again.',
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
  }

  Future<_AccountNotFoundAction?> _showAccountNotFoundDialog() {
    return showAuthAnchoredDialog<_AccountNotFoundAction>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);
        final theme = Theme.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.person_search_rounded,
          foregroundColor: colors.info,
          iconBackground: colors.infoContainer,
          title: 'Account Not Found',
          description:
              'No FIXBACK account is associated with this email address. '
              'You can create a new account using this email.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close',
            semanticLabel: 'Close account not found dialog',
            onPressed: () {
              Navigator.of(dialogContext).pop(_AccountNotFoundAction.close);
            },
          ),
          actions: SizedBox(
            width: double.infinity,
            height: AuthFieldFrame.controlHeight,
            child: FilledButton(
              key: const ValueKey('forgot-account-create-account'),
              onPressed: () {
                Navigator.of(dialogContext)
                    .pop(_AccountNotFoundAction.createAccount);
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
                'CREATE ACCOUNT',
                style: FixbackTypography.labelLargeStyle.copyWith(
                  color: theme.colorScheme.onPrimary,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContinueButton(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final isLoading = _isCheckingAccount && !_isCheckSuccessful;

    final isSuccess = _isCheckingAccount && _isCheckSuccessful;

    final idleForegroundColor = _canContinue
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
        buttonKey: const ValueKey('forgot-account-continue-button'),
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
      key: const ValueKey('forgot-account-layer-1-content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: AuthIconActionButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Back',
            semanticLabel: 'Back to previous page',
            enabled: !_isProcessing,
            onPressed: widget.onBack,
          ),
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space3 : FixbackSizes.space4,
        ),

        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Recover Your Account',
          subtitle: 'Enter the email address linked to your FIXBACK account.',
        ),

        SizedBox(height: _sectionGap),

        const AuthRegistrationProgress(currentStep: 1, totalSteps: 3),

        SizedBox(height: _sectionGap),

        AuthEmailField(
          controller: _emailController,
          focusNode: _emailFocusNode,
          placeholder: 'example@mail.com',
          inputKey: const ValueKey('forgot-account-email-input'),
          textInputAction: TextInputAction.done,
          errorText: _emailError,
          enabled: !_isProcessing,
          onChanged: _handleEmailChanged,
          onFieldSubmitted: (_) {
            unawaited(_handleContinue());
          },
        ),

        const SizedBox(height: 16),

        _buildContinueButton(context),
      ],
    );
  }
}
