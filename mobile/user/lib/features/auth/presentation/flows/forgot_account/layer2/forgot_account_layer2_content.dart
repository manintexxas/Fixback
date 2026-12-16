import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/auth/data/recovery_models.dart';

import 'package:user/features/auth/presentation/shared/widgets/auth_anchored_dialog.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_brand_header.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_countdown_display.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_field_frame.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_icon_action_button.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_morphing_button.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_flow_progress.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_otp_field.dart';

enum _RecoveryExitAction { cancel, exit }

typedef ForgotAccountLayer2Callback = void Function(
  String email,
  String recoveryGrant,
);

typedef ForgotAccountOtpVerifier = Future<AuthOtpVerificationResult> Function(
  String email,
  String code,
);

typedef ForgotAccountOtpResender = Future<AuthOtpResendResult> Function(
  String email,
);

typedef ForgotAccountOtpStateLoader = Future<AuthOtpResendResult> Function(
  String email,
);

class ForgotAccountLayer2Content extends StatefulWidget {
  const ForgotAccountLayer2Content({
    required this.email,
    this.initialCooldown = Duration.zero,
    this.initialDeliveryPending = false,
    this.initialDeliveryFailed = false,
    this.initialDeliveryRetryAfter = Duration.zero,
    required this.onBack,
    required this.onExit,
    required this.onVerified,
    required this.onRequestTimeout,
    required this.cardAnchorKey,
    required this.verifyOtp,
    required this.loadOtpState,
    required this.resendOtp,
    this.onRequestFailure,
    this.isCompact = false,
    super.key,
  });

  final String email;
  final Duration initialCooldown;
  final bool initialDeliveryPending;
  final bool initialDeliveryFailed;
  final Duration initialDeliveryRetryAfter;

  final VoidCallback onBack;
  final VoidCallback onExit;

  final ForgotAccountLayer2Callback onVerified;
  final VoidCallback onRequestTimeout;
  final VoidCallback? onRequestFailure;

  final GlobalKey cardAnchorKey;
  final ForgotAccountOtpVerifier verifyOtp;
  final ForgotAccountOtpStateLoader loadOtpState;
  final ForgotAccountOtpResender resendOtp;
  final bool isCompact;

  @override
  State<ForgotAccountLayer2Content> createState() =>
      _ForgotAccountLayer2ContentState();
}

class _ForgotAccountLayer2ContentState extends State<ForgotAccountLayer2Content>
    with TickerProviderStateMixin {
  static const Duration _shakeDuration = Duration(milliseconds: 230);

  static const Duration _errorPulseDuration = Duration(milliseconds: 220);

  static const Duration _successHold = Duration(milliseconds: 480);

  static const Duration _requestTimeout = Duration(seconds: 12);

  static const Duration _pasteStagger = Duration(milliseconds: 30);

  final TextEditingController _codeController = TextEditingController();

  final FocusNode _codeFocusNode = FocusNode();

  final List<Timer> _pasteTimers = [];

  late final AnimationController _shakeController;
  late final AnimationController _errorPulseController;

  late final Animation<double> _shakeAnimation;
  late final Animation<double> _errorResetPulse;

  Timer? _resendTimer;
  Timer? _deliveryStatusTimer;
  bool _isPollingDeliveryStatus = false;
  bool _deliveryPending = false;
  bool _deliveryFailed = false;
  DateTime? _resendDeadline;
  DateTime? _deliveryRetryDeadline;
  DateTime? _resendRateLimitDeadline;
  DateTime? _verificationRateLimitDeadline;
  bool _resendLimitReached = false;
  bool _challengeLocked = false;

  String _lastCode = '';
  String _displayedCode = '';

  String? _errorMessage;
  String? _statusMessage;

  bool _isVerifying = false;
  bool _isResending = false;
  bool _isVerified = false;

  bool _showCaret = false;

  int _pasteGeneration = 0;

  // The success state is also busy while the success transition is held.
  // This prevents Back/Exit from interrupting the verification transition.
  bool get _isBusy {
    return _isVerifying || _isResending || _isVerified;
  }

  bool get _canVerify {
    return !_isBusy &&
        !_isVerified &&
        (_remainingVerificationRateLimitSeconds > 0 ||
            (_codeController.text.length == 6 && !_challengeLocked));
  }

  bool get _canResend {
    final deliveryRetryReady =
        _deliveryFailed && _remainingDeliveryRetrySeconds <= 0;
    final resendLimitActive = _remainingResendRateLimitSeconds > 0;

    return !_isBusy &&
        !_isVerified &&
        !_deliveryPending &&
        (deliveryRetryReady ||
            resendLimitActive ||
            (!_resendLimitReached &&
                _remainingResendSeconds <= 0 &&
                _remainingDeliveryRetrySeconds <= 0));
  }

  int get _remainingResendSeconds {
    final deadline = _resendDeadline;
    if (deadline == null) return 0;
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) return 0;
    return (remaining.inMilliseconds / 1000).ceil();
  }

  int get _remainingDeliveryRetrySeconds {
    final deadline = _deliveryRetryDeadline;
    if (deadline == null) return 0;
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) return 0;
    return (remaining.inMilliseconds / 1000).ceil();
  }

  int get _remainingResendRateLimitSeconds {
    final deadline = _resendRateLimitDeadline;
    if (deadline == null) return 0;
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) return 0;
    return (remaining.inMilliseconds / 1000).ceil();
  }

  int get _remainingVerificationRateLimitSeconds {
    final deadline = _verificationRateLimitDeadline;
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

    _deliveryPending = widget.initialDeliveryPending;
    _deliveryFailed = widget.initialDeliveryFailed;
    _resendDeadline = widget.initialDeliveryPending ||
            widget.initialCooldown <= Duration.zero
        ? null
        : DateTime.now().add(widget.initialCooldown);
    _deliveryRetryDeadline = widget.initialDeliveryFailed &&
            widget.initialDeliveryRetryAfter > Duration.zero
        ? DateTime.now().add(widget.initialDeliveryRetryAfter)
        : null;
    if (widget.initialDeliveryPending) {
      _statusMessage = 'Your recovery code is being prepared for delivery.';
    } else if (widget.initialDeliveryFailed) {
      _statusMessage =
          'Email delivery failed. You can retry when delivery becomes available.';
    }

    _startResendTicker();
    _startDeliveryStatusPolling();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _codeFocusNode.requestFocus();
        unawaited(_refreshDeliveryStatus(force: true));
      }
    });
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _deliveryStatusTimer?.cancel();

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

    if (!mounted ||
        (_remainingResendSeconds <= 0 &&
            _remainingDeliveryRetrySeconds <= 0 &&
            _remainingResendRateLimitSeconds <= 0 &&
            _remainingVerificationRateLimitSeconds <= 0)) {
      return;
    }

    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final retryExpired =
          _deliveryRetryDeadline != null &&
          _remainingDeliveryRetrySeconds <= 0;
      final resendLimitExpired =
          _resendRateLimitDeadline != null &&
          _remainingResendRateLimitSeconds <= 0;
      final verificationLimitExpired =
          _verificationRateLimitDeadline != null &&
          _remainingVerificationRateLimitSeconds <= 0;

      setState(() {
        if (retryExpired) {
          _deliveryRetryDeadline = null;
          _statusMessage = 'Email delivery failed. You can retry now.';
        }
        if (resendLimitExpired) {
          _resendRateLimitDeadline = null;
          _resendLimitReached = false;
          _statusMessage = 'You can request another code now.';
        }
        if (verificationLimitExpired) {
          _verificationRateLimitDeadline = null;
          _statusMessage = _challengeLocked
              ? 'Request a new code to continue verification.'
              : 'You can try verification again now.';
        }
      });

      if (_remainingResendSeconds <= 0 &&
          _remainingDeliveryRetrySeconds <= 0 &&
          _remainingResendRateLimitSeconds <= 0 &&
          _remainingVerificationRateLimitSeconds <= 0) {
        timer.cancel();
        _resendTimer = null;
      }
    });
  }



  void _startDeliveryStatusPolling() {
    _deliveryStatusTimer?.cancel();
    _deliveryStatusTimer = null;
    if (!mounted || !_deliveryPending) return;

    _deliveryStatusTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_refreshDeliveryStatus()),
    );
  }

  Future<void> _refreshDeliveryStatus({bool force = false}) async {
    if (!mounted || (!force && !_deliveryPending) || _isPollingDeliveryStatus) {
      return;
    }
    _isPollingDeliveryStatus = true;
    try {
      final state = await widget.loadOtpState(widget.email).timeout(_requestTimeout);
      if (!mounted) return;

      final now = DateTime.now();
      if (state.rateLimited) {
        final retryAfter = state.retryAfter > Duration.zero
            ? state.retryAfter
            : const Duration(seconds: 60);
        setState(() {
          _resendRateLimitDeadline = now.add(retryAfter);
          _resendLimitReached = true;
        });
        _startResendTicker();
        return;
      }

      setState(() {
        _deliveryPending = state.deliveryPending;
        _deliveryFailed = state.deliveryFailed;
        _resendLimitReached = state.resendLimitReached;
        _challengeLocked = state.challengeLocked;
        _resendRateLimitDeadline = state.resendRateLimitAfter > Duration.zero
            ? now.add(state.resendRateLimitAfter)
            : null;
        _verificationRateLimitDeadline =
            state.verificationRetryAfter > Duration.zero
                ? now.add(state.verificationRetryAfter)
                : null;
        _resendDeadline = state.deliveryPending || state.deliveryFailed ||
                state.cooldown <= Duration.zero
            ? null
            : now.add(state.cooldown);
        _deliveryRetryDeadline = state.deliveryFailed &&
                state.deliveryRetryAfter > Duration.zero
            ? now.add(state.deliveryRetryAfter)
            : null;

        if (state.deliveryPending) {
          _statusMessage = 'Your recovery code is being prepared for delivery.';
        } else if (state.deliveryFailed) {
          _statusMessage = 'Email delivery failed. You can retry when delivery becomes available.';
        } else if (state.verificationRetryAfter > Duration.zero) {
          _statusMessage = 'Verification is temporarily limited. Resend remains independent.';
        } else if (state.challengeLocked) {
          _statusMessage = 'Verification is locked for this code. Request a new code to continue.';
        } else if (state.resendRateLimitAfter > Duration.zero ||
            state.resendLimitReached) {
          _statusMessage = 'You have reached the resend limit for now.';
        } else {
          _statusMessage = 'Your recovery code has been sent.';
        }
      });

      if (!_deliveryPending) {
        _deliveryStatusTimer?.cancel();
        _deliveryStatusTimer = null;
      } else {
        _startDeliveryStatusPolling();
      }
      _startResendTicker();
    } catch (_) {
      // Keep the most recent server-derived deadlines until the next refresh.
    } finally {
      _isPollingDeliveryStatus = false;
    }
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

    final selection = _codeController.selection;

    if (selection.isValid && selection.extentOffset != value.length) {
      _codeController.selection = TextSelection.collapsed(offset: value.length);
    }

    final changedDigits = _countChangedDigits(previous, value);

    final isBulkChange = changedDigits > 1;

    setState(() {
      _lastCode = value;
      _showCaret = revealCaret;

      _errorMessage = null;
      _statusMessage = _deliveryPending ? 'Your recovery code is being prepared for delivery.' : null;

      _displayedCode = isBulkChange ? '' : value;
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

  void _focusAt(int _) {
    if (_isVerified || _isBusy) return;

    _codeFocusNode.requestFocus();

    final targetOffset = _codeController.text.length;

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

  void _showOtpRequestError(String message) {
    setState(() {
      _errorMessage = message;
      _statusMessage = null;
      _showCaret = false;
    });
  }

  Future<void> _showOtpRateLimitDialog({required bool verification}) async {
    final deadline = verification
        ? _verificationRateLimitDeadline
        : _resendRateLimitDeadline;
    final retryAfter = deadline?.difference(DateTime.now()) ?? Duration.zero;
    if (retryAfter <= Duration.zero) return;

    await showAuthAnchoredDialog<void>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);
        return AuthAnchoredDialog(
          icon: Icons.lock_clock_rounded,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: verification
              ? 'Verification temporarily limited'
              : 'Resend temporarily limited',
          description: verification
              ? 'Too many incorrect verification attempts. You can try again when this countdown ends.'
              : 'Too many code requests. You can request another code when this countdown ends.',
          actions: AuthRateLimitCountdown(
            retryAfter: retryAfter,
            foregroundColor: colors.warning,
            containerColor: colors.warningContainer,
            onCompleted: () {
              Navigator.of(dialogContext, rootNavigator: true).pop();
            },
          ),
        );
      },
    );
  }

  Future<void> _handleVerify() async {
    if (_isBusy || _isVerified) return;
    if (_remainingVerificationRateLimitSeconds > 0) {
      await _showOtpRateLimitDialog(verification: true);
      return;
    }
    if (!_canVerify) return;

    final submittedCode = _codeController.text;

    FocusScope.of(context).unfocus();

    setState(() {
      _isVerifying = true;
      _showCaret = false;
      _errorMessage = null;
      _statusMessage = null;
    });

    late final AuthOtpVerificationResult result;

    try {
      result = await widget.verifyOtp(widget.email, submittedCode).timeout(_requestTimeout);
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

      if (widget.onRequestFailure != null) {
        widget.onRequestFailure!.call();
      } else {
        _showOtpRequestError('We could not verify the code. Please try again.');
      }
      return;
    }

    if (!mounted) return;

    setState(() {
      _isVerifying = false;
    });

    switch (result.status) {
      case AuthOtpVerificationStatus.rateLimited:
        final retryAfter = result.retryAfter > Duration.zero
            ? result.retryAfter
            : const Duration(seconds: 60);
        setState(() {
          _verificationRateLimitDeadline = DateTime.now().add(retryAfter);
          _errorMessage = null;
          _statusMessage =
              'Too many incorrect verification attempts. Please try again when the countdown ends.';
        });
        _startResendTicker();
        await _refreshDeliveryStatus(force: true);
        await _showOtpRateLimitDialog(verification: true);
        return;

      case AuthOtpVerificationStatus.invalid:
        _showOtpFailure(
          'That code does not match. Check the code and try again.',
        );
        return;

      case AuthOtpVerificationStatus.expired:
        _showOtpFailure(
          'This verification code has expired. Request a new code.',
        );
        return;

      case AuthOtpVerificationStatus.deliveryPending:
        _showOtpRequestError(
          'Your verification code is still being delivered. Check your email shortly and try again.',
        );
        return;

      case AuthOtpVerificationStatus.verified:
        setState(() {
          _isVerified = true;
          _showCaret = false;
          _errorMessage = null;
          _statusMessage = null;
        });

        await Future<void>.delayed(_successHold);

        // The widget may have been removed while the success
        // transition was running.
        if (!mounted) return;

        final recoveryGrant = result.recoveryGrant;

        if (recoveryGrant == null || recoveryGrant.trim().isEmpty) {
          setState(() {
            _isVerified = false;
            _showCaret = false;
          });

          _clearCode();

          _showOtpRequestError(
            'We could not start account recovery. '
            'Request a new code and try again.',
          );

          return;
        }

        widget.onVerified(widget.email, recoveryGrant);
    }
  }

  Future<void> _handleResend() async {
    if (_isBusy || _isVerified) return;
    final deliveryRetryReady =
        _deliveryFailed && _remainingDeliveryRetrySeconds <= 0;
    if (_remainingResendRateLimitSeconds > 0 && !deliveryRetryReady) {
      await _showOtpRateLimitDialog(verification: false);
      return;
    }
    if (!_canResend) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _isResending = true;
      _showCaret = false;
      _errorMessage = null;
      _statusMessage = null;
    });

    late final AuthOtpResendResult result;

    try {
      result = await widget.resendOtp(widget.email).timeout(_requestTimeout);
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
      });

      if (widget.onRequestFailure != null) {
        widget.onRequestFailure!.call();
      } else {
        _showOtpRequestError('We could not resend the code. Please try again.');
      }
      return;
    }

    if (!mounted) return;

    if (result.rateLimited) {
      final retryAfter = result.retryAfter > Duration.zero
          ? result.retryAfter
          : const Duration(seconds: 60);
      setState(() {
        _isResending = false;
        _resendRateLimitDeadline = DateTime.now().add(retryAfter);
        _resendLimitReached = true;
        _statusMessage = 'Too many code requests. Please wait before trying again.';
      });
      _startResendTicker();
      await _showOtpRateLimitDialog(verification: false);
      return;
    }

    if (result.challengeLocked) {
      setState(() {
        _isResending = false;
        _challengeLocked = true;
        _verificationRateLimitDeadline =
            result.verificationRetryAfter > Duration.zero
                ? DateTime.now().add(result.verificationRetryAfter)
                : _verificationRateLimitDeadline;
        _statusMessage = 'Verification is temporarily limited. Resend remains independent.';
      });
      _startResendTicker();
      if (_remainingVerificationRateLimitSeconds > 0) {
        await _showOtpRateLimitDialog(verification: true);
      }
      return;
    }

    _clearCode();
    final now = DateTime.now();

    setState(() {
      _isResending = false;
      _showCaret = false;
      _errorMessage = null;
      _deliveryPending = result.deliveryPending;
      _deliveryFailed = result.deliveryFailed;
      _resendLimitReached = result.resendLimitReached;
      _challengeLocked = false;
      _resendRateLimitDeadline = result.resendRateLimitAfter > Duration.zero
          ? now.add(result.resendRateLimitAfter)
          : null;
      _verificationRateLimitDeadline = result.verificationRetryAfter > Duration.zero
          ? now.add(result.verificationRetryAfter)
          : null;
      if (result.deliveryPending) {
        _statusMessage = 'Your recovery code is being prepared for delivery.';
        _resendDeadline = null;
        _deliveryRetryDeadline = null;
      } else if (result.deliveryFailed) {
        _statusMessage =
            'Email delivery failed. You can retry when delivery becomes available.';
        _resendDeadline = null;
        _deliveryRetryDeadline = result.deliveryRetryAfter > Duration.zero
            ? DateTime.now().add(result.deliveryRetryAfter)
            : null;
      } else {
        _statusMessage = 'A new recovery code has been sent.';
        _resendDeadline = result.cooldown > Duration.zero
            ? DateTime.now().add(result.cooldown)
            : null;
        _deliveryRetryDeadline = null;
      }
    });

    if (_deliveryPending) {
      _startDeliveryStatusPolling();
    } else {
      _deliveryStatusTimer?.cancel();
      _deliveryStatusTimer = null;
    }
    _startResendTicker();

    _codeFocusNode.requestFocus();
  }

  Future<void> _showExitWarning() async {
    final action = await showAuthAnchoredDialog<_RecoveryExitAction>(
      context: context,
      cardAnchorKey: widget.cardAnchorKey,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = FixbackColors.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.warning_amber_rounded,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Leave account recovery?',
          description:
              'Your verification progress will be lost if you leave now.',
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('forgot-account-layer2-cancel'),
                  onPressed: () {
                    Navigator.of(dialogContext).pop(_RecoveryExitAction.cancel);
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
                  key: const ValueKey('forgot-account-layer2-exit'),
                  onPressed: () {
                    Navigator.of(dialogContext).pop(_RecoveryExitAction.exit);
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
                    'EXIT',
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

    if (action == _RecoveryExitAction.exit) {
      widget.onExit();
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

    return Center(
      key: key,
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
    );
  }

  Widget _buildFeedbackArea() {
    final Widget feedback;

    if (_errorMessage != null) {
      feedback = _buildFeedbackMessage(
        message: _errorMessage!,
        isError: true,
        key: ValueKey('forgot-account-otp-error-$_errorMessage'),
      );
    } else if (_statusMessage != null) {
      feedback = _buildFeedbackMessage(
        message: _statusMessage!,
        isError: false,
        key: ValueKey('forgot-account-otp-status-$_statusMessage'),
      );
    } else {
      feedback = const SizedBox.expand(
        key: ValueKey('forgot-account-otp-feedback-empty'),
      );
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
    final resendLimitRemaining = _remainingResendRateLimitSeconds;
    final retryRemaining = _remainingDeliveryRetrySeconds;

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

    if (_isVerifying || _isVerified) {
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

    if (_deliveryPending) {
      return TextButton(
        onPressed: null,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
        ),
        child: Text(
          'SENDING CODE',
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.45,
          ),
        ),
      );
    }

    // Active resend limit stays tappable: the handler opens its modal locally.
    if (resendLimitRemaining > 0 && !_deliveryFailed) {
      return TextButton(
        key: const ValueKey('forgot-account-resend-code'),
        onPressed: _handleResend,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
          foregroundColor: colors.warning,
        ),
        child: Text(
          'RESEND CODE',
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: colors.warning,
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
        child: AuthCountdownLabel(
          label: 'RESEND IN',
          seconds: remaining,
          timerColor: colors.info,
        ),
      );
    }

    if (retryRemaining > 0) {
      return TextButton(
        onPressed: null,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
        ),
        child: AuthCountdownLabel(
          label: 'RETRY IN',
          seconds: retryRemaining,
          timerColor: colors.warning,
        ),
      );
    }

    final canResend = _canResend;
    return TextButton(
      key: const ValueKey('forgot-account-resend-code'),
      onPressed: canResend ? _handleResend : null,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
        foregroundColor: theme.colorScheme.primary,
      ),
      child: Text(
        _deliveryFailed ? 'RETRY DELIVERY' : 'RESEND CODE',
        style: FixbackTypography.labelSmallStyle.copyWith(
          color: canResend ? theme.colorScheme.primary : colors.textSecondary,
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
        buttonKey: const ValueKey('forgot-account-verify-button'),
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
      key: const ValueKey('forgot-account-layer-2-content'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            AuthIconActionButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back to email',
              semanticLabel: 'Back to recovery email',
              enabled: !_isBusy,
              onPressed: widget.onBack,
            ),
            AuthIconActionButton(
              icon: Icons.close_rounded,
              tooltip: 'Exit account recovery',
              semanticLabel: 'Exit account recovery',
              enabled: !_isBusy,
              onPressed: _showExitWarning,
            ),
          ],
        ),
        SizedBox(
          height: widget.isCompact ? FixbackSizes.space2 : FixbackSizes.space3,
        ),
        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Verify your account',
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
        const AuthFlowProgress(currentStep: 2, totalSteps: 3),
        SizedBox(
          height: widget.isCompact ? FixbackSizes.space4 : FixbackSizes.space5,
        ),
        AuthOtpField(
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
