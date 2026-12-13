import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../widgets/auth_ambient_background.dart';
import '../widgets/auth_brand_header.dart';
import '../widgets/auth_email_field.dart';
import '../widgets/auth_field_frame.dart';
import '../widgets/auth_floating_notfication.dart';
import '../widgets/auth_registration_progress.dart';


class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final TextEditingController _emailController = TextEditingController();
  final FocusNode _emailFocusNode = FocusNode();

  AuthNotificationData? _notification;

  bool _notificationVisible = false;

  String? _emailError;

  Timer? _autoDismissTimer;
  Timer? _removeNotificationTimer;

  bool get _canContinue => _emailController.text.trim().isNotEmpty;

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _removeNotificationTimer?.cancel();

    _emailController.dispose();
    _emailFocusNode.dispose();

    super.dispose();
  }

  void _showNotification({
    required String title,
    required String message,
    AuthNotificationTone tone = AuthNotificationTone.info,
  }) {
    _autoDismissTimer?.cancel();
    _removeNotificationTimer?.cancel();

    setState(() {
      _notification = AuthNotificationData(
        title: title,
        message: message,
        tone: tone,
      );

      _notificationVisible = true;
    });

    _autoDismissTimer = Timer(const Duration(seconds: 4), _dismissNotification);
  }

  void _dismissNotification() {
    _autoDismissTimer?.cancel();

    if (!_notificationVisible) return;

    setState(() {
      _notificationVisible = false;
    });

    _removeNotificationTimer?.cancel();

    _removeNotificationTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _notificationVisible) return;

      setState(() {
        _notification = null;
      });
    });
  }

  bool _isValidEmailSyntax(String value) {
    final email = value.trim();

    if (email.isEmpty || email.length > 254) return false;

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

    if (email.contains(RegExp(r'\s'))) return false;

    final domainLabels = domain.split('.');

    if (domainLabels.length < 2) return false;

    return domainLabels.every((label) {
      if (label.isEmpty || label.length > 63) return false;

      if (label.startsWith('-') || label.endsWith('-')) {
        return false;
      }

      return RegExp(r'^[A-Za-z0-9-]+$').hasMatch(label);
    });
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

    // Frontend-only stage.
    // SMTP and email availability checks are not connected yet.
    _showNotification(
      title: 'Email verification is not connected yet',
      message:
          'Your email format is valid. Email availability and verification '
          'will be connected after the registration interface is complete.',
      tone: AuthNotificationTone.info,
    );
  }

  void _handleBack() {
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AuthAmbientBackground(),

          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxHeight < 680;

                final horizontalPadding = constraints.maxWidth < 360
                    ? FixbackSizes.space3
                    : FixbackSizes.space4;

                final verticalPadding = isCompact
                    ? FixbackSizes.space2
                    : FixbackSizes.space4;

                final minimumContentHeight =
                    (constraints.maxHeight - verticalPadding * 2)
                        .clamp(0.0, double.infinity)
                        .toDouble();

                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: verticalPadding,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: minimumContentHeight,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: SizedBox(
                            width: double.infinity,
                            child: _RegisterCard(
                              isCompact: isCompact,
                              emailController: _emailController,
                              emailFocusNode: _emailFocusNode,
                              emailError: _emailError,
                              canContinue: _canContinue,
                              onBack: _handleBack,
                              onEmailChanged: _handleEmailChanged,
                              onContinue: _handleContinue,
                            ),
                          ),
                        ),

                        SizedBox(
                          height: isCompact
                              ? FixbackSizes.space6
                              : FixbackSizes.space7,
                        ),

                        Text(
                          '© 2026 FIXBACK',
                          textAlign: TextAlign.center,
                          style: FixbackTypography.labelSmallStyle.copyWith(
                            color: colors.textSecondary,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          if (_notification != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: FixbackSizes.space3,
                        vertical: FixbackSizes.space2,
                      ),
                      child: AuthFloatingNotification(
                        key: ValueKey(_notification),
                        data: _notification!,
                        visible: _notificationVisible,
                        onDismiss: _dismissNotification,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RegisterCard extends StatelessWidget {
  const _RegisterCard({
    required this.isCompact,
    required this.emailController,
    required this.emailFocusNode,
    required this.emailError,
    required this.canContinue,
    required this.onBack,
    required this.onEmailChanged,
    required this.onContinue,
  });

  final bool isCompact;

  final TextEditingController emailController;
  final FocusNode emailFocusNode;

  final String? emailError;

  final bool canContinue;

  final VoidCallback onBack;
  final ValueChanged<String> onEmailChanged;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(FixbackSizes.space4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        border: Border.all(color: colors.borderSubtle, width: 1),
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            blurRadius: 24,
            spreadRadius: -7,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('registration-back-button'),
              onPressed: onBack,
              style: TextButton.styleFrom(
                foregroundColor: colors.textSecondary,
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: Text(
                'Back',
                style: FixbackTypography.labelMediumStyle.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),

          SizedBox(
            height: isCompact ? FixbackSizes.space2 : FixbackSizes.space3,
          ),

          AuthBrandHeader(
            isCompact: isCompact,
            title: 'Create your account',
            subtitle: 'Start by verifying your email address.',
          ),

          SizedBox(
            height: isCompact ? FixbackSizes.space4 : FixbackSizes.space5,
          ),

          const AuthRegistrationProgress(currentStep: 1, totalSteps: 3),

          SizedBox(
            height: isCompact ? FixbackSizes.space4 : FixbackSizes.space5,
          ),

          AuthEmailField(
            controller: emailController,
            focusNode: emailFocusNode,
            inputKey: const ValueKey('registration-email-input'),
            placeholder: 'Enter your email address',
            textInputAction: TextInputAction.done,
            errorText: emailError,
            onChanged: onEmailChanged,
            onFieldSubmitted: (_) => onContinue(),
          ),

          const SizedBox(height: FixbackSizes.space5),

          SizedBox(
            height: AuthFieldFrame.controlHeight,
            child: FilledButton(
              key: const ValueKey('registration-continue-button'),
              onPressed: canContinue ? onContinue : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(
                  AuthFieldFrame.controlHeight,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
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
      ),
    );
  }
}
