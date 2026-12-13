import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_brand_header.dart';
import 'auth_field_frame.dart';
import 'auth_registration_progress.dart';
import 'registration_otp_debug_fixture.dart';

enum _RegistrationExitAction { cancel, discard }

class RegistrationLayer2Content extends StatefulWidget {
  const RegistrationLayer2Content({
    required this.email,
    required this.onBack,
    required this.onDiscard,
    required this.onVerified,
    required this.cardAnchorKey,
    this.isCompact = false,
    super.key,
  });

  final String email;
  final VoidCallback onBack;
  final VoidCallback onDiscard;
  final VoidCallback onVerified;

  final GlobalKey cardAnchorKey;
  final bool isCompact;

  @override
  State<RegistrationLayer2Content> createState() =>
      _RegistrationLayer2ContentState();
}

class _RegistrationLayer2ContentState extends State<RegistrationLayer2Content>
    with TickerProviderStateMixin {
  static const Duration _focusDuration = Duration(milliseconds: 190);
  static const Duration _digitDuration = Duration(milliseconds: 160);
  static const Duration _pasteStagger = Duration(milliseconds: 30);
  static const Duration _shakeDuration = Duration(milliseconds: 280);
  static const Duration _successDuration = Duration(milliseconds: 300);
  static const Duration _successHold = Duration(milliseconds: 180);

  final TextEditingController _codeController = TextEditingController();
  final FocusNode _codeFocusNode = FocusNode();

  final List<Timer> _pasteTimers = [];

  late final AnimationController _shakeController;
  late final AnimationController _successController;

  late final Animation<double> _shakeAnimation;
  late final Animation<double> _successScale;

  Timer? _resendTimer;
  DateTime? _resendDeadline;

  String _lastCode = '';
  String _displayedCode = '';

  String? _errorMessage;
  String? _statusMessage;

  bool _isVerifying = false;
  bool _isResending = false;
  bool _isVerified = false;

  int _focusedIndex = 0;
  int _pasteGeneration = 0;

  bool get _canVerify {
    return _codeController.text.length == 6 && !_isVerifying && !_isVerified;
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
            tween: Tween<double>(begin: 0, end: -8),
            weight: 1,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: -8, end: 8),
            weight: 2,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 8, end: -6),
            weight: 2,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: -6, end: 4),
            weight: 2,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 4, end: 0),
            weight: 1,
          ),
        ]).animate(
          CurvedAnimation(parent: _shakeController, curve: Curves.easeInOut),
        );

    _successController = AnimationController(
      vsync: this,
      duration: _successDuration,
    );

    _successScale =
        TweenSequence<double>([
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 1, end: 1.045),
            weight: 45,
          ),
          TweenSequenceItem<double>(
            tween: Tween<double>(begin: 1.045, end: 1),
            weight: 55,
          ),
        ]).animate(
          CurvedAnimation(
            parent: _successController,
            curve: Curves.easeOutCubic,
          ),
        );

    _codeFocusNode.addListener(_handleFocusChanged);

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

    _codeFocusNode.removeListener(_handleFocusChanged);

    _codeController.dispose();
    _codeFocusNode.dispose();

    _shakeController.dispose();
    _successController.dispose();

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

  void _handleFocusChanged() {
    if (mounted) {
      setState(() {});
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

  void _handleCodeChanged(String value) {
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

      _errorMessage = null;
      _statusMessage = null;

      final cursorOffset = _codeController.selection.isValid
          ? _codeController.selection.extentOffset
          : value.length;

      _focusedIndex = cursorOffset.clamp(0, 5).toInt();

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
    if (_isVerified || _isVerifying) return;

    _codeFocusNode.requestFocus();

    final offset = index.clamp(0, _codeController.text.length).toInt();

    _codeController.selection = TextSelection.collapsed(offset: offset);

    setState(() {
      _focusedIndex = index.clamp(0, 5).toInt();
    });
  }

  Future<void> _pasteCode() async {
    if (_isVerified || _isVerifying) return;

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

  void _triggerShake() {
    if (MediaQuery.of(context).disableAnimations) return;

    _shakeController.forward(from: 0);
  }

  Future<void> _handleVerify() async {
    if (!_canVerify) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _isVerifying = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final result = await RegistrationOtpDebugFixture.verify(
        _codeController.text,
      );

      if (!mounted) return;

      setState(() {
        _isVerifying = false;
      });

      switch (result) {
        case RegistrationOtpDebugVerificationResult.invalid:
          setState(() {
            _errorMessage =
                'That code does not match. Check the code and try again.';
          });

          _triggerShake();
          return;

        case RegistrationOtpDebugVerificationResult.expired:
          setState(() {
            _errorMessage =
                'This verification code has expired. Request a new code.';
          });

          _triggerShake();
          return;

        case RegistrationOtpDebugVerificationResult.verified:
          setState(() {
            _isVerified = true;
            _errorMessage = null;
          });

          if (!MediaQuery.of(context).disableAnimations) {
            await _successController.forward(from: 0);
          }

          await Future<void>.delayed(_successHold);

          if (!mounted) return;

          widget.onVerified();
          return;
      }
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isVerifying = false;
        _errorMessage = 'We could not verify the code. Please try again.';
      });
    }
  }

  Future<void> _handleResend() async {
    if (_isResending || _isVerified || _remainingResendSeconds > 0) {
      return;
    }

    setState(() {
      _isResending = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final result = await RegistrationOtpDebugFixture.resend();

      if (!mounted) return;

      if (result.rateLimited) {
        setState(() {
          _isResending = false;

          _resendDeadline = DateTime.now().add(result.retryAfter);
        });

        _startResendTicker();

        await _showRateLimitDialog(result.retryAfter);
        return;
      }

      _codeController.clear();
      _handleCodeChanged('');

      setState(() {
        _isResending = false;
        _statusMessage = 'A new verification code has been sent.';

        _resendDeadline = DateTime.now().add(result.cooldown);
      });

      _startResendTicker();

      _codeFocusNode.requestFocus();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isResending = false;
        _statusMessage = 'We could not resend the code. Please try again.';
      });
    }
  }

  Offset? _getCardCenterInOverlay() {
    final cardContext = widget.cardAnchorKey.currentContext;
    final cardObject = cardContext?.findRenderObject();

    if (cardObject is! RenderBox || !cardObject.hasSize) {
      return null;
    }

    final overlayState = Overlay.of(context, rootOverlay: true);

    final overlayObject = overlayState.context.findRenderObject();

    if (overlayObject == null) return null;

    return cardObject.localToGlobal(
      cardObject.size.center(Offset.zero),
      ancestor: overlayObject,
    );
  }

  Future<T?> _pushAnchoredDialog<T>(
    Widget Function(BuildContext context) builder,
  ) {
    final cardCenter = _getCardCenterInOverlay();

    return Navigator.of(context, rootNavigator: true).push<T>(
      PageRouteBuilder<T>(
        opaque: false,
        barrierDismissible: false,
        barrierColor: Colors.black.withValues(alpha: 0.12),
        barrierLabel: 'Registration dialog',
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (dialogContext, animation, secondaryAnimation) {
          return Material(
            color: Colors.transparent,
            child: SizedBox.expand(
              child: CustomSingleChildLayout(
                delegate: _Layer2CardAnchorLayoutDelegate(
                  anchorCenter: cardCenter,
                ),
                child: builder(dialogContext),
              ),
            ),
          );
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curvedAnimation = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );

          final scaleAnimation = Tween<double>(
            begin: 0.96,
            end: 1,
          ).animate(curvedAnimation);

          return FadeTransition(
            opacity: curvedAnimation,
            child: ScaleTransition(scale: scaleAnimation, child: child),
          );
        },
      ),
    );
  }

  Future<void> _showCloseWarning() async {
    final action = await _pushAnchoredDialog<_RegistrationExitAction>((
      dialogContext,
    ) {
      final theme = Theme.of(context);
      final colors = FixbackColors.of(context);

      return _RegistrationLayer2Dialog(
        icon: Icons.warning_amber_rounded,
        iconColor: colors.warning,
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
    });

    if (!mounted) return;

    if (action == _RegistrationExitAction.discard) {
      widget.onDiscard();
    }
  }

  Future<void> _showRateLimitDialog(Duration retryAfter) async {
    await _pushAnchoredDialog<void>((dialogContext) {
      final colors = FixbackColors.of(context);

      return _RegistrationLayer2Dialog(
        icon: Icons.hourglass_top_rounded,
        iconColor: colors.warning,
        iconBackground: colors.warningContainer,
        title: 'Too many requests',
        description:
            'You have requested verification codes too frequently. '
            'Please wait before trying again.',
        extra: _RateLimitCountdown(retryAfter: retryAfter),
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
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
              ),
            ),
            child: const Text('GOT IT'),
          ),
        ),
      );
    });
  }

  Widget _buildNavigationButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    final colors = FixbackColors.of(context);

    return SizedBox(
      width: FixbackSizes.minimumTouchTarget,
      height: FixbackSizes.minimumTouchTarget,
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        splashRadius: 22,
        icon: Icon(
          icon,
          size: FixbackSizes.iconMedium,
          color: colors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildOtpCell(BuildContext context, int index, double width) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final digit = index < _displayedCode.length ? _displayedCode[index] : '';

    final Color borderColor;

    if (_isVerified) {
      borderColor = colors.success;
    } else if (_errorMessage != null) {
      borderColor = theme.colorScheme.error;
    } else {
      borderColor = colors.borderSubtle;
    }

    final fieldSurface = Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: 0.065),
      colors.surfaceContainer,
    );

    return GestureDetector(
      key: ValueKey('registration-otp-cell-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _focusAt(index),
      onLongPress: _pasteCode,
      child: AnimatedContainer(
        duration: _focusDuration,
        curve: Curves.easeInOutCubic,
        width: width,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fieldSurface,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: AnimatedSwitcher(
          duration: _digitDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final slide =
                Tween<Offset>(
                  begin: const Offset(0, 0.22),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                );

            final scale = Tween<double>(begin: 0.78, end: 1).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
            );

            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: slide,
                child: ScaleTransition(scale: scale, child: child),
              ),
            );
          },
          child: digit.isEmpty
              ? const SizedBox.shrink(key: ValueKey('otp-empty-digit'))
              : Text(
                  digit,
                  key: ValueKey('otp-digit-$index-$digit'),
                  style: FixbackTypography.titleMediumStyle.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildOtpInput(BuildContext context) {
    const gap = FixbackSizes.space2;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cellWidth = (constraints.maxWidth - gap * 5) / 6;

        final ringLeft = _focusedIndex * (cellWidth + gap);

        return AnimatedBuilder(
          animation: _shakeAnimation,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(_shakeAnimation.value, 0),
              child: child,
            );
          },
          child: AnimatedBuilder(
            animation: _successController,
            builder: (context, child) {
              return Transform.scale(scale: _successScale.value, child: child);
            },
            child: SizedBox(
              height: 56,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: TextField(
                      controller: _codeController,
                      focusNode: _codeFocusNode,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      enableSuggestions: false,
                      enableInteractiveSelection: false,
                      showCursor: false,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      onChanged: (value) => _handleCodeChanged(value),
                      onSubmitted: () {
                        if (_canVerify) {
                          unawaited(_handleVerify());
                        }
                      },
                      style: const TextStyle(
                        color: Colors.transparent,
                        fontSize: 1,
                        height: 1,
                      ),
                      cursorColor: Colors.transparent,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        isCollapsed: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  Row(
                    children: List<Widget>.generate(6, (index) {
                      return Padding(
                        padding: EdgeInsets.only(right: index == 5 ? 0 : gap),
                        child: _buildOtpCell(context, index, cellWidth),
                      );
                    }),
                  ),
                  if (_codeFocusNode.hasFocus && !_isVerified)
                    AnimatedPositioned(
                      duration: _focusDuration,
                      curve: Curves.easeInOutCubic,
                      left: ringLeft,
                      top: 0,
                      width: cellWidth,
                      height: 56,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.radiusMedium,
                            ),
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 1.7,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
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
            _RollingCountdownDigits(seconds: remaining),
          ],
        ),
      );
    }

    return TextButton(
      key: const ValueKey('registration-resend-code'),
      onPressed: _isVerified ? null : _handleResend,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 40),
        padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space2),
        foregroundColor: theme.colorScheme.primary,
      ),
      child: Text(
        'RESEND CODE',
        style: FixbackTypography.labelSmallStyle.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.45,
        ),
      ),
    );
  }

  Widget _buildVerifyButton(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final backgroundColor = _isVerified
        ? colors.success
        : theme.colorScheme.primary;

    final disabledBackground = _isVerifying
        ? theme.colorScheme.primary
        : _isVerified
        ? colors.success
        : colors.surfaceContainer;

    final disabledForeground = _isVerifying || _isVerified
        ? theme.colorScheme.onPrimary
        : colors.textSecondary;

    return SizedBox(
      height: AuthFieldFrame.controlHeight,
      width: double.infinity,
      child: FilledButton(
        key: const ValueKey('registration-verify-button'),
        onPressed: _canVerify ? () => unawaited(_handleVerify()) : null,
        style: FilledButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: theme.colorScheme.onPrimary,
          disabledBackgroundColor: disabledBackground,
          disabledForegroundColor: disabledForeground,
          minimumSize: const Size.fromHeight(AuthFieldFrame.controlHeight),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          ),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: _isVerifying
              ? SizedBox(
                  key: const ValueKey('registration-verify-loading'),
                  width: 19,
                  height: 19,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : _isVerified
              ? Row(
                  key: const ValueKey('registration-verify-success'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_rounded, size: 19),
                    const SizedBox(width: FixbackSizes.space2),
                    Text(
                      'VERIFIED',
                      style: FixbackTypography.labelLargeStyle.copyWith(
                        color: theme.colorScheme.onPrimary,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                )
              : Text(
                  'VERIFY',
                  key: const ValueKey('registration-verify-label'),
                  style: FixbackTypography.labelLargeStyle.copyWith(
                    color: _canVerify
                        ? theme.colorScheme.onPrimary
                        : colors.textSecondary,
                    letterSpacing: 0.5,
                  ),
                ),
        ),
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
            _buildNavigationButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back to email',
              onPressed: widget.onBack,
            ),
            _buildNavigationButton(
              icon: Icons.close_rounded,
              tooltip: 'Discard registration',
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

        _buildOtpInput(context),

        if (_errorMessage != null) ...[
          const SizedBox(height: FixbackSizes.space2),
          Text(
            _errorMessage!,
            key: const ValueKey('registration-otp-error'),
            textAlign: TextAlign.center,
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ] else if (_statusMessage != null) ...[
          const SizedBox(height: FixbackSizes.space2),
          Text(
            _statusMessage!,
            key: const ValueKey('registration-otp-status'),
            textAlign: TextAlign.center,
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: colors.success,
            ),
          ),
        ],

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

class _RollingCountdownDigits extends StatelessWidget {
  const _RollingCountdownDigits({required this.seconds});

  final int seconds;

  @override
  Widget build(BuildContext context) {
    final safeSeconds = seconds.clamp(0, 5999).toInt();

    final minutes = (safeSeconds ~/ 60).toString().padLeft(2, '0');

    final remainder = (safeSeconds % 60).toString().padLeft(2, '0');

    final value = '$minutes:$remainder';

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List<Widget>.generate(value.length, (index) {
        final character = value[index];

        return SizedBox(
          width: character == ':' ? 5 : 9,
          height: 18,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              return ClipRect(
                child: FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.65),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
              );
            },
            child: Text(
              character,
              key: ValueKey('$index-$character'),
              textAlign: TextAlign.center,
              style: FixbackTypography.labelSmallStyle.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _RateLimitCountdown extends StatefulWidget {
  const _RateLimitCountdown({required this.retryAfter});

  final Duration retryAfter;

  @override
  State<_RateLimitCountdown> createState() => _RateLimitCountdownState();
}

class _RateLimitCountdownState extends State<_RateLimitCountdown> {
  late final DateTime _deadline;

  Timer? _timer;

  int get _remainingSeconds {
    final remaining = _deadline.difference(DateTime.now());

    if (remaining <= Duration.zero) return 0;

    return (remaining.inMilliseconds / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();

    _deadline = DateTime.now().add(widget.retryAfter);

    if (_remainingSeconds > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }

        final remaining = _remainingSeconds;

        setState(() {});

        if (remaining <= 0) {
          timer.cancel();
          _timer = null;
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'TRY AGAIN IN ',
          style: FixbackTypography.labelSmallStyle.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
        _RollingCountdownDigits(seconds: _remainingSeconds),
      ],
    );
  }
}

class _RegistrationLayer2Dialog extends StatelessWidget {
  const _RegistrationLayer2Dialog({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.description,
    required this.actions,
    this.extra,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;

  final String title;
  final String description;

  final Widget actions;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return SizedBox(
      width: 340,
      child: Material(
        color: theme.colorScheme.surface,
        elevation: 12,
        shadowColor: colors.shadowStrong,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
          side: BorderSide(color: colors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(FixbackSizes.space5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: iconBackground,
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusSmall,
                      ),
                    ),
                    child: Icon(
                      icon,
                      color: iconColor,
                      size: FixbackSizes.iconMedium,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: FixbackSizes.space5),

              Text(
                title,
                style: FixbackTypography.titleMediumStyle.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),

              const SizedBox(height: FixbackSizes.space2),

              Text(
                description,
                style: FixbackTypography.bodySmallStyle.copyWith(
                  color: colors.textSecondary,
                ),
              ),

              if (extra != null) ...[
                const SizedBox(height: FixbackSizes.space3),
                extra!,
              ],

              const SizedBox(height: FixbackSizes.space5),

              actions,
            ],
          ),
        ),
      ),
    );
  }
}

class _Layer2CardAnchorLayoutDelegate extends SingleChildLayoutDelegate {
  const _Layer2CardAnchorLayoutDelegate({required this.anchorCenter});

  final Offset? anchorCenter;

  static const double _margin = FixbackSizes.space4;
  static const double _maximumWidth = 340;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final availableWidth = math.max(0.0, constraints.maxWidth - (_margin * 2));

    final availableHeight = math.max(
      0.0,
      constraints.maxHeight - (_margin * 2),
    );

    return BoxConstraints(
      maxWidth: math.min(_maximumWidth, availableWidth),
      maxHeight: availableHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final center = anchorCenter ?? size.center(Offset.zero);

    final minimumLeft = math.min(
      _margin,
      math.max(0.0, size.width - childSize.width),
    );

    final maximumLeft = math.max(
      minimumLeft,
      size.width - childSize.width - _margin,
    );

    final minimumTop = math.min(
      _margin,
      math.max(0.0, size.height - childSize.height),
    );

    final maximumTop = math.max(
      minimumTop,
      size.height - childSize.height - _margin,
    );

    final left = (center.dx - childSize.width / 2)
        .clamp(minimumLeft, maximumLeft)
        .toDouble();

    final top = (center.dy - childSize.height / 2)
        .clamp(minimumTop, maximumTop)
        .toDouble();

    return Offset(left, top);
  }

  @override
  bool shouldRelayout(covariant _Layer2CardAnchorLayoutDelegate oldDelegate) {
    return oldDelegate.anchorCenter != anchorCenter;
  }
}
