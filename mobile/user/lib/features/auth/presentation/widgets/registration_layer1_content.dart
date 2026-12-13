import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_brand_header.dart';
import 'auth_email_field.dart';
import 'auth_field_frame.dart';
import 'auth_registration_progress.dart';
import 'registration_email_debug_fixture.dart';

typedef RegistrationContinueCallback = void Function(String email);
typedef RegistrationEmailConflictChecker = Future<bool> Function(String email);

enum _AccountAlreadyExistsAction { exit, login, recovery }

class RegistrationLayer1Content extends StatefulWidget {
  const RegistrationLayer1Content({
    required this.onBack,
    required this.onContinue,
    required this.onForgotAccount,
    this.cardAnchorKey,
    this.checkEmailConflict,
    this.isCompact = false,
    super.key,
  });

  final VoidCallback onBack;
  final RegistrationContinueCallback onContinue;
  final VoidCallback onForgotAccount;

  final GlobalKey? cardAnchorKey;
  final RegistrationEmailConflictChecker? checkEmailConflict;

  final bool isCompact;

  @override
  State<RegistrationLayer1Content> createState() =>
      _RegistrationLayer1ContentState();
}

class _RegistrationLayer1ContentState extends State<RegistrationLayer1Content> {
  static const Duration _buttonMorphDuration = Duration(milliseconds: 250);

  static const Duration _minimumLoadingDuration = Duration(milliseconds: 400);

  static const Duration _successHoldDuration = Duration(milliseconds: 450);

  static const Duration _pauseAfterModalClose = Duration(milliseconds: 80);

  final TextEditingController _emailController = TextEditingController();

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

  double get _fieldActionGap {
    return widget.isCompact
        ? FixbackSizes.space5
        : FixbackSizes.space5 + FixbackSizes.space1;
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

    if (!validLocalPart.hasMatch(localPart)) return false;

    final labels = domain.split('.');

    if (labels.length < 2) return false;

    for (final label in labels) {
      if (label.isEmpty || label.length > 63) return false;
      if (label.startsWith('-') || label.endsWith('-')) return false;

      if (!RegExp(r'^[A-Za-z0-9-]+$').hasMatch(label)) {
        return false;
      }
    }

    return labels.last.length >= 2;
  }

  void _handleEmailChanged(String value) {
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

  Future<void> _handleContinue() async {
    if (_isProcessing) return;

    final email = _emailController.text.trim();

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

    late final bool alreadyExists;

    try {
      final checker =
          widget.checkEmailConflict ?? RegistrationEmailDebugFixture.check;

      alreadyExists = await checker(email);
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

    if (alreadyExists) {
      // Keep the process locked, but restore the button to full width.
      setState(() {
        _isCheckingEmail = false;
        _isCheckSuccessful = false;
      });

      await Future<void>.delayed(_buttonMorphDuration);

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

      // Exit only closes the modal. Layer 1 stays mounted.
      setState(() {
        _isProcessing = false;
      });

      return;
    }

    // Available email: show the success state.
    setState(() {
      _isCheckSuccessful = true;
    });

    await Future<void>.delayed(_successHoldDuration);

    if (!mounted) return;

    // Keep processing locked while the button expands again.
    setState(() {
      _isCheckingEmail = false;
      _isCheckSuccessful = false;
    });

    await Future<void>.delayed(_buttonMorphDuration);

    if (!mounted) return;

    setState(() {
      _isProcessing = false;
    });

    widget.onContinue(email);
  }

  Offset? _getCardCenterInOverlay() {
    final cardContext = widget.cardAnchorKey?.currentContext;

    final cardObject = cardContext?.findRenderObject();

    if (cardObject is! RenderBox || !cardObject.hasSize) {
      return null;
    }

    final overlayState = Overlay.of(context, rootOverlay: true);

    final overlayObject = overlayState.context.findRenderObject();

    if (overlayObject == null) {
      return null;
    }

    return cardObject.localToGlobal(
      cardObject.size.center(Offset.zero),
      ancestor: overlayObject,
    );
  }

  Future<_AccountAlreadyExistsAction?> _showAccountAlreadyExistsDialog() async {
    final cardCenter = _getCardCenterInOverlay();

    return Navigator.of(
      context,
      rootNavigator: true,
    ).push<_AccountAlreadyExistsAction>(
      PageRouteBuilder<_AccountAlreadyExistsAction>(
        opaque: false,
        barrierDismissible: false,
        barrierColor: Colors.black.withValues(alpha: 0.12),
        barrierLabel: 'Account already exists information',
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (dialogContext, animation, secondaryAnimation) {
          return Material(
            color: Colors.transparent,
            child: SizedBox.expand(
              child: CustomSingleChildLayout(
                delegate: _CardAnchorLayoutDelegate(anchorCenter: cardCenter),
                child: _AccountAlreadyExistsDialog(
                  onExit: () {
                    Navigator.of(dialogContext)
                        .pop(_AccountAlreadyExistsAction.exit);
                  },
                  onLogin: () {
                    Navigator.of(dialogContext)
                        .pop(_AccountAlreadyExistsAction.login);
                  },
                  onRecovery: () {
                    Navigator.of(dialogContext)
                        .pop(_AccountAlreadyExistsAction.recovery);
                  },
                ),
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

  Widget _buildContinueButton(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final disabledBackground = _isProcessing
        ? theme.colorScheme.primary
        : colors.surfaceContainer;

    final disabledForeground = _isProcessing
        ? theme.colorScheme.onPrimary
        : colors.textSecondary;

    return SizedBox(
      height: AuthFieldFrame.controlHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fullWidth = constraints.maxWidth;

          return Align(
            alignment: Alignment.center,
            child: AnimatedContainer(
              duration: _buttonMorphDuration,
              curve: Curves.easeInOutCubic,
              width: _isCheckingEmail
                  ? AuthFieldFrame.controlHeight
                  : fullWidth,
              height: AuthFieldFrame.controlHeight,
              child: FilledButton(
                key: const ValueKey('registration-continue-button'),
                onPressed: _canContinue
                    ? () => unawaited(_handleContinue())
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.primary,
                  foregroundColor: theme.colorScheme.onPrimary,
                  disabledBackgroundColor: disabledBackground,
                  disabledForegroundColor: disabledForeground,
                  minimumSize: const Size.fromHeight(
                    AuthFieldFrame.controlHeight,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.zero,
                  elevation: 0,
                  animationDuration: _buttonMorphDuration,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      _isCheckingEmail
                          ? AuthFieldFrame.controlHeight / 2
                          : FixbackSizes.radiusMedium,
                    ),
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: _isCheckingEmail
                      ? _isCheckSuccessful
                            ? Icon(
                                Icons.check_rounded,
                                key: const ValueKey(
                                  'registration-email-check-success',
                                ),
                                color: theme.colorScheme.onPrimary,
                                size: 23,
                              )
                            : SizedBox(
                                key: const ValueKey(
                                  'registration-email-check-loading',
                                ),
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: theme.colorScheme.onPrimary,
                                ),
                              )
                      : Text(
                          'CONTINUE',
                          key: const ValueKey('registration-continue-label'),
                          style: FixbackTypography.labelLargeStyle.copyWith(
                            color: (_canContinue || _isProcessing)
                                ? theme.colorScheme.onPrimary
                                : colors.textSecondary,
                            letterSpacing: 0.5,
                          ),
                        ),
                ),
              ),
            ),
          );
        },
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
          child: _RegistrationBackButton(
            onPressed: _isProcessing ? () {} : widget.onBack,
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
          placeholder: 'your_name@example.com',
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

        SizedBox(height: _fieldActionGap),

        _buildContinueButton(context),
      ],
    );
  }
}

class _CardAnchorLayoutDelegate extends SingleChildLayoutDelegate {
  const _CardAnchorLayoutDelegate({required this.anchorCenter});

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
  bool shouldRelayout(covariant _CardAnchorLayoutDelegate oldDelegate) {
    return oldDelegate.anchorCenter != anchorCenter;
  }
}

class _AccountAlreadyExistsDialog extends StatelessWidget {
  const _AccountAlreadyExistsDialog({
    required this.onExit,
    required this.onLogin,
    required this.onRecovery,
  });

  final VoidCallback onExit;
  final VoidCallback onLogin;
  final VoidCallback onRecovery;

  Widget _buildInformationOption({
    required String title,
    required String description,
  }) {
    return Semantics(
      container: true,
      label: '$title. $description',
      child: ExcludeSemantics(
        child: Builder(
          builder: (context) {
            final theme = Theme.of(context);
            final colors = FixbackColors.of(context);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: FixbackTypography.labelLargeStyle.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: FixbackSizes.space1),
                Text(
                  description,
                  style: FixbackTypography.bodySmallStyle.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildExitButton(BuildContext context) {
    final colors = FixbackColors.of(context);

    return SizedBox(
      width: 44,
      height: 44,
      child: Center(
        child: SizedBox(
          width: 38,
          height: 38,
          child: Material(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
            child: Semantics(
              button: true,
              label: 'Close account information',
              child: Tooltip(
                message: 'Close',
                child: InkWell(
                  key: const ValueKey('account-exists-exit-button'),
                  onTap: onExit,
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
                  child: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Semantics(
      container: true,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Account already exists information',
      child: FocusTraversalGroup(
        child: SizedBox(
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
                      Semantics(
                        image: true,
                        label: 'Information',
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: colors.infoContainer,
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.radiusSmall,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.info_outline_rounded,
                            color: colors.info,
                            size: FixbackSizes.iconMedium,
                          ),
                        ),
                      ),

                      const Spacer(),

                      _buildExitButton(context),
                    ],
                  ),

                  const SizedBox(height: FixbackSizes.space5),

                  Semantics(
                    header: true,
                    child: Text(
                      'An account is already associated with this email address.',
                      style: FixbackTypography.titleMediumStyle.copyWith(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),

                  const SizedBox(height: FixbackSizes.space2),

                  Text(
                    'Choose how you would like to continue:',
                    style: FixbackTypography.bodySmallStyle.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),

                  const SizedBox(height: FixbackSizes.space4),

                  _buildInformationOption(
                    title: 'Login',
                    description:
                        'Navigate to sign in using your existing FIXBACK '
                        'username and password.',
                  ),

                  const SizedBox(height: FixbackSizes.space3),

                  _buildInformationOption(
                    title: 'Recovery',
                    description:
                        'Navigate to account recovery to retrieve your '
                        'username or reset your password.',
                  ),

                  const SizedBox(height: FixbackSizes.space5),

                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('account-exists-login'),
                          onPressed: onLogin,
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
                          child: Semantics(
                            label: 'Login. Navigate to the sign-in page.',
                            child: Text(
                              'LOGIN',
                              style: FixbackTypography.labelLargeStyle.copyWith(
                                color: theme.colorScheme.primary,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(width: FixbackSizes.space2),

                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('account-exists-recovery'),
                          onPressed: onRecovery,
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
                          child: Semantics(
                            label: 'Recovery. Navigate to account recovery.',
                            child: Text(
                              'RECOVERY',
                              style: FixbackTypography.labelLargeStyle.copyWith(
                                color: theme.colorScheme.onPrimary,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RegistrationBackButton extends StatefulWidget {
  const _RegistrationBackButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<_RegistrationBackButton> createState() =>
      _RegistrationBackButtonState();
}

class _RegistrationBackButtonState extends State<_RegistrationBackButton> {
  bool _isHovered = false;
  bool _isPressed = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final Color backgroundColor;

    if (_isPressed) {
      backgroundColor = theme.colorScheme.primary.withValues(alpha: 0.09);
    } else if (_isHovered) {
      backgroundColor = colors.surfaceContainer.withValues(alpha: 0.55);
    } else {
      backgroundColor = Colors.transparent;
    }

    final iconColor = Color.lerp(
      colors.textSecondary,
      theme.colorScheme.primary,
      _isPressed
          ? 0.55
          : _isHovered
          ? 0.30
          : 0,
    )!;

    return Semantics(
      button: true,
      label: 'Back to sign in',
      child: Tooltip(
        message: 'Back to sign in',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onPressed,
            onHover: (value) {
              if (_isHovered != value) {
                setState(() {
                  _isHovered = value;
                });
              }
            },
            onHighlightChanged: (value) {
              if (_isPressed != value) {
                setState(() {
                  _isPressed = value;
                });
              }
            },
            onFocusChange: (value) {
              if (_isFocused != value) {
                setState(() {
                  _isFocused = value;
                });
              }
            },
            mouseCursor: SystemMouseCursors.click,
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              width: FixbackSizes.minimumTouchTarget,
              height: FixbackSizes.minimumTouchTarget,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                border: _isFocused
                    ? Border.all(color: colors.borderSubtle, width: 1)
                    : null,
              ),
              child: Icon(
                Icons.arrow_back_rounded,
                size: FixbackSizes.iconMedium,
                color: iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
