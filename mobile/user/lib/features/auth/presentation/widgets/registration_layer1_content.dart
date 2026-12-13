import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_brand_header.dart';
import 'auth_email_field.dart';
import 'auth_field_frame.dart';
import 'auth_registration_progress.dart';

typedef RegistrationContinueCallback = void Function(String email);

class RegistrationLayer1Content extends StatefulWidget {
  const RegistrationLayer1Content({
    required this.onBack,
    required this.onContinue,
    this.isCompact = false,
    super.key,
  });

  final VoidCallback onBack;
  final RegistrationContinueCallback onContinue;
  final bool isCompact;

  @override
  State<RegistrationLayer1Content> createState() =>
      _RegistrationLayer1ContentState();
}

class _RegistrationLayer1ContentState extends State<RegistrationLayer1Content> {
  final TextEditingController _emailController = TextEditingController();

  final FocusNode _emailFocusNode = FocusNode();

  String? _emailError;

  bool get _canContinue {
    return _emailController.text.trim().isNotEmpty;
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

    if (email.contains(RegExp(r'\s'))) {
      return false;
    }

    if (email.split('@').length != 2) {
      return false;
    }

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

    if (labels.length < 2) {
      return false;
    }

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
    if (_emailError != null) {
      setState(() {
        _emailError = null;
      });
      return;
    }

    setState(() {});
  }

  void _handleContinue() {
    final email = _emailController.text.trim();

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

    widget.onContinue(email);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final verticalGap = widget.isCompact
        ? FixbackSizes.space3
        : FixbackSizes.space5;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: _RegistrationBackButton(onPressed: widget.onBack),
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space2 : FixbackSizes.space3,
        ),

        AuthBrandHeader(
          isCompact: widget.isCompact,
          title: 'Create your account',
          subtitle: 'Start by verifying your email address.',
        ),

        SizedBox(height: verticalGap),

        const AuthRegistrationProgress(currentStep: 1, totalSteps: 3),

        SizedBox(height: verticalGap),

        AuthEmailField(
          controller: _emailController,
          focusNode: _emailFocusNode,
          placeholder: 'your_name@example.com',
          inputKey: const ValueKey('registration-email-input'),
          textInputAction: TextInputAction.done,
          errorText: _emailError,
          onChanged: _handleEmailChanged,
          onFieldSubmitted: (_) {
            if (_canContinue) {
              _handleContinue();
            }
          },
        ),

        SizedBox(
          height: widget.isCompact ? FixbackSizes.space4 : FixbackSizes.space5,
        ),

        SizedBox(
          height: AuthFieldFrame.controlHeight,
          child: FilledButton(
            key: const ValueKey('registration-continue-button'),
            onPressed: _canContinue ? _handleContinue : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(AuthFieldFrame.controlHeight),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.zero,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
              ),
            ),
            child: Text(
              'CONTINUE',
              style: FixbackTypography.labelLargeStyle.copyWith(
                color: theme.colorScheme.onPrimary,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
      ],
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
