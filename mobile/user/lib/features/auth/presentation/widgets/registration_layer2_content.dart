import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_anchored_dialog.dart';
import 'auth_brand_header.dart';
import 'auth_countdown_display.dart';
import 'auth_field_frame.dart';
import 'auth_icon_action_button.dart';
import 'auth_morphing_button.dart';
import 'auth_registration_progress.dart';
import 'registration_layer2_otp_field.dart';
import 'registration_otp_debug_fixture.dart';

enum _RegistrationExitAction { cancel, discard }

class RegistrationLayer2Content extends StatefulWidget {
  const RegistrationLayer2Content({
    required this.email,
    required this.onBack,
    required this.onDiscard,
    required this.onVerified,
    required this.onRequestTimeout,
    required this.cardAnchorKey,
    this.isCompact = false,
    super.key,
  });

  final String email;
  final VoidCallback onBack;
  final VoidCallback onDiscard;
  final VoidCallback onVerified;
  final VoidCallback onRequestTimeout;

  final GlobalKey cardAnchorKey;
  final bool isCompact;

  @override
  State<RegistrationLayer2Content> createState() =>
      _RegistrationLayer2ContentState();
}

class _RegistrationLayer2ContentState extends State<RegistrationLayer2Content>
    with TickerProviderStateMixin {
  static const Duration _shakeDuration = Duration(milliseconds: 230);

  static const Duration _errorPulseDuration = Duration(milliseconds: 220);

  static const Duration _successHold = Duration(milliseconds: 190);

  static const Duration _requestTimeout = Duration(seconds: 12);

  static const Duration _rateLimitDialogMinimum = Duration(seconds: 1);

  static const Duration _pasteStagger = Duration(milliseconds: 30);

  final TextEditingController _codeController = TextEditingController();

  final FocusNode _codeFocusNode = FocusNode();

  final List<Timer> _pasteTimers = [];

  late final AnimationController _shakeController;
  late final AnimationController _errorPulseController;

  late final Animation<double> _shakeAnimation;
  late final Animation<double> _errorResetPulse;

  Timer? _resendTimer;
  DateTime? _resendDeadline;

  String _lastCode = '';
  String _displayedCode = '';

  String? _errorMessage;
  String? _statusMessage;

  bool _isVerifying = false;
  bool _isResending = false;
  bool _isVerified = false;

  // Focus is allowed to exist before the user interacts,
  // but the visual caret stays hidden until user interaction.
  bool _showCaret = false;

  bool _rateLimitDialogOpen = false;

  int _pasteGeneration = 0;

  bool get _isBusy => _isVerifying || _isResending;

  bool get _canVerify {
    return _codeController.text.length == 6 && !_isBusy && !_isVerified;
  }

  bool get _canResend {
    return !_isBusy && !_isVerified && _remainingResendSeconds <= 0;
  }

  int get _remainingResendSeconds {
    final deadline = _resendDeadline;

    if (deadline == null) return 0;

    final remaining = deadline.difference(DateTime.now());

    if (remaining <= Duration.zero) return 0;

    return (remaining.inMilliseconds / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();

    _shakeController = AnimationController(
      vsync: this,
      duration: _shakeDuration,
    );

    _shakeAnimation =
        TweenSequence<double>([
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 0, end: -3.5),
            weight: 1,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: -3.5, end: 3.5),
            weight: 2,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 3.5, end: -2.5),
            weight: 2,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: -2.5, end: 1.5),
            weight: 2,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 1.5, end: 0),
            weight: 1,
          ),
        ]).animate(
          CurvedAnimation(
            parent: _shakeController,
            curve: Curves.easeInOutCubic,
          ),
        );

    _errorPulseController = AnimationController(
      vsync: this,
      duration: _errorPulseDuration,
      reverseDuration: _errorPulseDuration,
    );

    _errorResetPulse = CurvedAnimation(
      parent: _errorPulseController,
      curve: Curves.easeInOut,
    );

    _resendDeadline = DateTime.now().add(
      RegistrationOtpDebugFixture.initialCooldown,
    );

    _startResendTicker();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _codeFocusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _resendTimer?.cancel();

    for (final timer in _pasteTimers) {
      timer.cancel();
    }

    _codeController.dispose();
    _codeFocusNode.dispose();

    _shakeController.dispose();
    _errorPulseController.dispose();

    super.dispose();
  }

  void _startResendTicker() {
    _resendTimer?.cancel();
    _resendTimer = null;

    if (!mounted || _remainingResendSeconds <= 0) {
      return;
    }

    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final remaining = _remainingResendSeconds;

      setState(() {});

      if (remaining <= 0) {
        timer.cancel();
        _resendTimer = null;
      }
    });
  }

  String _maskEmail(String email) {
    final parts = email.trim().split('@');

    if (parts.length != 2) return email;

    final localPart = parts[0];
    final domain = parts[1];

    if (localPart.isEmpty) return '@$domain';
    if (localPart.length == 1) return '@$domain';

    final hiddenLength = math.min(6, math.max(3, localPart.length - 1)).toInt();

    final maskedLocal =
        '${localPart.substring(0, 1)}'
        '${List.filled(hiddenLength, '*').join()}';

    return '$maskedLocal@$domain';
  }

  int _countChangedDigits(String oldValue, String newValue) {
    final maxLength = math.max(oldValue.length, newValue.length);

    var changes = 0;

    for (var index = 0; index < maxLength; index++) {
      final oldDigit = index < oldValue.length ? oldValue[index] : null;

      final newDigit = index < newValue.length ? newValue[index] : null;

      if (oldDigit != newDigit) {
        changes++;
      }
    }

    return changes;
  }

  void _cancelPasteTimers() {
    _pasteGeneration++;

    for (final timer in _pasteTimers) {
      timer.cancel();
    }

    _pasteTimers.clear();
  }

  void _handleCodeChanged(String value, {bool revealCaret = true}) {
    final previous = _lastCode;
    final generation = ++_pasteGeneration;

    for (final timer in _pasteTimers) {
      timer.cancel();
    }

    _pasteTimers.clear();

    final changedDigits = _countChangedDigits(previous, value);

    final isBulkChange = changedDigits > 1;

    setState(() {
      _lastCode = value;
      _showCaret = revealCaret;

      _errorMessage = null;
      _statusMessage = null;

      if (!isBulkChange) {
        _displayedCode = value;
      } else {
        _displayedCode = '';
      }
    });

    if (!isBulkChange || value.isEmpty) {
      return;
    }

    for (var index = 0; index < value.length; index++) {
      final visibleLength = index + 1;

      final timer = Timer(_pasteStagger * visibleLength, () {
        if (!mounted || generation != _pasteGeneration) {
          return;
        }

        setState(() {
          _displayedCode = value.substring(0, visibleLength);
        });
      });

      _pasteTimers.add(timer);
    }
  }

  void _focusAt(int index) {
    if (_isVerified || _isBusy) return;

    _codeFocusNode.requestFocus();

    final targetOffset = _codeController.text.isEmpty
        ? 0
        : index.clamp(0, _codeController.text.length).toInt();

    _codeController.selection = TextSelection.collapsed(offset: targetOffset);

    setState(() {
      _showCaret = true;
    });
  }

  Future<void> _pasteCode() async {
    if (_isVerified || _isBusy) return;

    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);

    if (!mounted || clipboard?.text == null) return;

    final digits = clipboard!.text!.replaceAll(RegExp(r'[^0-9]'), '');

    if (digits.isEmpty) return;

    final value = digits.length > 6 ? digits.substring(0, 6) : digits;

    _codeController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
      composing: TextRange.empty,
    );

    _codeFocusNode.requestFocus();

    _handleCodeChanged(value);
  }

  void _clearCode({bool revealCaret = false}) {
    _cancelPasteTimers();

    _codeController.clear();

    _handleCodeChanged('', revealCaret: revealCaret);
  }

  void _triggerShake() {
    if (MediaQuery.of(context).disableAnimations) {
      return;
    }

    _shakeController.forward(from: 0);
  }

  Future<void> _playErrorResetPulse() async {
    if (!mounted || MediaQuery.of(context).disableAnimations) {
      return;
    }

    try {
      await _errorPulseController.forward(from: 0).orCancel;
      await _errorPulseController.reverse().orCancel;
    } on TickerCanceled {
      return;
    }
  }

  void _showOtpFailure(String message) {
    _clearCode();

    setState(() {
      _errorMessage = message;
      _statusMessage = null;
      _showCaret = false;
    });

    _triggerShake();

    unawaited(_playErrorResetPulse());
  }

  Future<void> _handleVerify() async {
    if (!_canVerify) return;

    final submittedCode = _codeController.text;

    FocusScope.of(context).unfocus();

    setState(() {
      _isVerifying = true;
      _showCaret = false;
      _errorMessage = null;
      _statusMessage = null;
    });

    late final RegistrationOtpDebugVerificationResult result;

    try {
      result = await RegistrationOtpDebugFixture.verify(submittedCode)
          .timeout(_requestTimeout);
    } on TimeoutException {
      if (!mounted) return;

      setState(() {
        _isVerifying = false;
        _showCaret = false;
      });

      widget.onRequestTimeout();
      return;
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isVerifying = false;
      });

      _showOtpFailure('We could not verify the code. Please try again.');

      return;
    }

    if (!mounted) return;

    setState(() {
      _isVerifying = false;
    });

    switch (result.status) {
      case RegistrationOtpDebugVerificationStatus.rateLimited:
        await _showVerificationRateLimitDialog(result.retryAfter);
        return;

      case RegistrationOtpDebugVerificationStatus.invalid:
        _showOtpFailure(
          'That code does not match. Check the code and try again.',
        );
        return;

      case RegistrationOtpDebugVerificationStatus.expired:
        _showOtpFailure(
          'This verification code has expired. Request a new code.',
        );
        return;

      case RegistrationOtpDebugVerificationStatus.verified:
        setState(() {
          _isVerified = true;
          _showCaret = false;
          _errorMessage = null;
          _statusMessage = null;
        });

        await Future<void>.delayed(_successHold);

        if (!mounted) return;

        widget.onVerified();
        return;
    }
  }

  Future<void> _handleResend() async {
    if (!_canResend) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _isResending = true;
      _showCaret = false;
      _errorMessage = null;
      _statusMessage = null;
    });

    late final RegistrationOtpDebugResendResult result;

    try {
      result = await RegistrationOtpDebugFixture.resend().timeout(
        _requestTimeout,
      );
    } on TimeoutException {
      if (!mounted) return;

      setState(() {
        _isResending = false;
      });

      widget.onRequestTimeout();
      return;
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isResending = false;
        _errorMessage = 'We could not resend the code. Please try again.';
      });

      return;
    }

    if (!mounted) return;

    if (result.rateLimited) {
      setState(() {
        _isResending = false;
        _resendDeadline = DateTime.now().add(result.retryAfter);
      });

      _startResendTicker();

      await _showResendRateLimitDialog(result.retryAfter);

      return;
    }

    // Resending clears the displayed OTP only.
    // Verification limiter state belongs to the registration session
    // and is deliberately not reset here.
    _clearCode();

    setState(() {
      _isResending = false;
      _showCaret = false;
      _errorMessage = null;
      _statusMessage = 'A new verification code has been sent.';
      _resendDeadline = DateTime.now().add(result.cooldown);
    });

    _startResendTicker();

    _codeFocusNode.requestFocus();
  }

  Future<void> _showCloseWarning() async {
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
          title: 'Leave registration?',
          description:
              'Your registration progress will be lost if you leave now.',
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('registration-layer2-cancel'),
                  onPressed: () {
                    Navigator.of(dialogContext)
                        .pop(_RegistrationExitAction.cancel);
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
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
                  key: const ValueKey('registration-layer2-discard'),
                  onPressed: () {
                    Navigator.of(dialogContext)
                        .pop(_RegistrationExitAction.discard);
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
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

  Future<void> _showResendRateLimitDialog(Duration retryAfter) async {
    if (_rateLimitDialogOpen) return;

    _rateLimitDialogOpen = true;

    final safeRetryAfter = retryAfter < _rateLimitDialogMinimum
        ? _rateLimitDialogMinimum
        : retryAfter;

    try {
      await showAuthAnchoredDialog<void>(
        context: context,
        cardAnchorKey: widget.cardAnchorKey,
        builder: (dialogContext) {
          final colors = FixbackColors.of(dialogContext);

          return AuthAnchoredDialog(
            icon: Icons.mark_email_unread_rounded,
            foregroundColor: colors.warning,
            iconBackground: colors.warningContainer,
            title: 'OTP delivery paused',
            description:
                'Too many verification codes have been requested. '
                'Please wait before requesting another code.',
            extra: AuthRateLimitCountdown(retryAfter: safeRetryAfter),
            actions: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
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
    } finally {
      _rateLimitDialogOpen = false;
    }
  }

  Future<void> _showVerificationRateLimitDialog(Duration retryAfter) async {
    if (_rateLimitDialogOpen) return;

    _rateLimitDialogOpen = true;

    final safeRetryAfter = retryAfter < _rateLimitDialogMinimum
        ? _rateLimitDialogMinimum
        : retryAfter;

    try {
      await showAuthAnchoredDialog<void>(
        context: context,
        cardAnchorKey: widget.cardAnchorKey,
        builder: (dialogContext) {
          final theme = Theme.of(dialogContext);
          final colors = FixbackColors.of(dialogContext);

          return AuthAnchoredDialog(
            icon: Icons.security_rounded,
            foregroundColor: theme.colorScheme.error,
            iconBackground: colors.errorContainer,
            title: 'Verification temporarily locked',
            description:
                'Too many incorrect verification attempts were detected. '
                'Verification is temporarily locked to protect your account.',
            extra: AuthRateLimitCountdown(retryAfter: safeRetryAfter),
            actions: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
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
    } finally {
      _rateLimitDialogOpen = false;
    }
  }

  Widget _buildFeedbackMessage({
    required String message,
    required bool isError,
    required Key key,
  }) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final semanticColor = isError ? theme.colorScheme.error : colors.success;

    final backgroundColor = Color.alphaBlend(
      semanticColor.withValues(alpha: 0.075),
      colors.surfaceContainer,
    );

    final icon = isError
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Center(
      key: key,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackSizes.space2,
          vertical: 4,
        ),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
          border: Border.all(
            color: semanticColor.withValues(alpha: 0.24),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: semanticColor, size: 15),
            const SizedBox(width: FixbackSizes.space1),
            Flexible(
              child: Text(
                message,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: FixbackTypography.bodySmallStyle.copyWith(
                  color: semanticColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedbackArea() {
    final Widget feedback;

    if (_errorMessage != null) {
      feedback = _buildFeedbackMessage(
        message: _errorMessage!,
        isError: true,
        key: ValueKey('otp-error-$_errorMessage'),
      );
    } else if (_statusMessage != null) {
      feedback = _buildFeedbackMessage(
        message: _statusMessage!,
        isError: false,
        key: ValueKey('otp-status-$_statusMessage'),
      );
    } else {
      feedback = const SizedBox.expand(key: ValueKey('otp-feedback-empty'));
    }

    return SizedBox(
      height: 40,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return FadeTransition(opacity: animation, child: child);
        },
        layoutBuilder: (currentChild, previousChildren) {
          return Stack(
            alignment: Alignment.center,
            fit: StackFit.expand,
            children: [...previousChildren, ?currentChild],
          );
        },
        child: feedback,
      ),
    );
  }

  Widget _buildResendControl(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final remaining = _remainingResendSeconds;

    if (_isResending) {
      return const SizedBox(
        height: 40,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_isVerifying) {
      return TextButton(
        onPressed: null,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
        ),
        child: Text(
          'RESEND CODE',
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.45,
          ),
        ),
      );
    }

    if (remaining > 0) {
      return TextButton(
        onPressed: null,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'RESEND IN ',
              style: FixbackTypography.labelSmallStyle.copyWith(
                color: colors.textSecondary,
                letterSpacing: 0.35,
              ),
            ),
            AuthRollingCountdownDigits(seconds: remaining),
          ],
        ),
      );
    }

    return TextButton(
      key: const ValueKey('registration-resend-code'),
      onPressed: _canResend ? _handleResend : null,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
        foregroundColor: theme.colorScheme.primary,
      ),
      child: Text(
        'RESEND CODE',
        style: FixbackTypography.labelSmallStyle.copyWith(
          color: _canResend ? theme.colorScheme.primary : colors.textSecondary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.45,
        ),
      ),
    );
  }

  Widget _buildVerifyButton(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return SizedBox(
      height: AuthFieldFrame.controlHeight,
      width: double.infinity,
      child: AuthMorphingButton(
        buttonKey: const ValueKey('registration-verify-button'),
        isLoading: _isVerifying,
        isSuccess: _isVerified,
        isEnabled: _canVerify,
        onPressed: () => unawaited(_handleVerify()),
        idleBackgroundColor: theme.colorScheme.primary,
        idleForegroundColor: _canVerify
            ? theme.colorScheme.onPrimary
            : colors.textSecondary,
        disabledIdleBackgroundColor: colors.surfaceContainer,
        disabledIdleForegroundColor: colors.textSecondary,
        morphBackgroundColor: theme.colorScheme.primary,
        morphForegroundColor: theme.colorScheme.onPrimary,
        idleChild: Text(
          'VERIFY',
          style: FixbackTypography.labelLargeStyle.copyWith(
            color: _canVerify
                ? theme.colorScheme.onPrimary
                : colors.textSecondary,
            letterSpacing: 0.5,
          ),
        ),
        loadingChild: SizedBox(
          width: 19,
          height: 19,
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
    final colors = FixbackColors.of(context);

    return Column(
      key: const ValueKey('registration-layer-2-content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            AuthIconActionButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back to email',
              semanticLabel: 'Back to email',
              enabled: !_isBusy,
              onPressed: widget.onBack,
            ),
            AuthIconActionButton(
              icon: Icons.close_rounded,
              tooltip: 'Discard registration',
              semanticLabel: 'Discard registration',
              enabled: !_isBusy,
              onPressed: _showCloseWarning,
            ),  
          ],
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space2 : FixbackSizes.space3,
        ),

        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Verify your email',
          subtitle: 'Enter the 6-digit code sent to',
        ),

        const SizedBox(height: FixbackSizes.space2),

        Text(
          _maskEmail(widget.email),
          textAlign: TextAlign.center,
          style: FixbackTypography.labelLargeStyle.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space4 : FixbackSizes.space5,
        ),

        const AuthRegistrationProgress(currentStep: 2, totalSteps: 3),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space4 : FixbackSizes.space5,
        ),

        RegistrationLayer2OtpField(
          controller: _codeController,
          focusNode: _codeFocusNode,
          displayedCode: _displayedCode,
          isVerified: _isVerified,
          errorMessage: _errorMessage,
          showCaret: _showCaret,
          shakeAnimation: _shakeAnimation,
          errorResetPulse: _errorResetPulse,
          onCellTap: _focusAt,
          onPaste: _pasteCode,
          onChanged: _handleCodeChanged,
          onSubmitted: () {
            if (_canVerify) {
              unawaited(_handleVerify());
            }
          },
        ),

        const SizedBox(height: FixbackSizes.space2),

        _buildFeedbackArea(),

        const SizedBox(height: FixbackSizes.space3),

        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Didn't receive a code?",
              textAlign: TextAlign.center,
              style: FixbackTypography.bodySmallStyle.copyWith(
                color: colors.textSecondary,
              ),
            ),
            _buildResendControl(context),
          ],
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space3 : FixbackSizes.space4,
        ),

        _buildVerifyButton(context),
      ],
    );
  }
}
