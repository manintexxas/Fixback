import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/auth/presentation/flows/login/widgets/login_form.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_brand_header.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({
    required this.isCompact,
    required this.formKey,
    required this.isLoading,
    required this.isSuccess,
    required this.isRateLimited,
    required this.remainingSeconds,
    this.initialRememberMe = false,
    this.onRememberMeChanged,
    required this.onLogin,
    required this.onLoginCompleted,
    required this.onSignUp,
    required this.onForgotAccount,
    required this.onGoogleSignIn,
    required this.onAppleSignIn,
    super.key,
  });

  final bool isCompact;

  final GlobalKey<LoginFormState> formKey;

  final bool isLoading;
  final bool isSuccess;
  final bool isRateLimited;
  final int remainingSeconds;
  final bool initialRememberMe;
  final ValueChanged<bool>? onRememberMeChanged;

  final LoginSubmitCallback onLogin;
  final VoidCallback onLoginCompleted;

  final VoidCallback onSignUp;
  final VoidCallback onForgotAccount;
  final VoidCallback onGoogleSignIn;
  final VoidCallback onAppleSignIn;

  ThemeData _buildActionTheme(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final primary = theme.colorScheme.primary;

    final overlayColor = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.pressed)) {
        return primary.withValues(alpha: 0.085);
      }

      if (states.contains(WidgetState.hovered)) {
        return primary.withValues(alpha: 0.045);
      }

      return Colors.transparent;
    });

    final actionShape = WidgetStateProperty.resolveWith<OutlinedBorder>((
      states,
    ) {
      final focused = states.contains(WidgetState.focused);

      return RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
        side: BorderSide(
          color: focused ? colors.borderSubtle : Colors.transparent,
          width: 1,
        ),
      );
    });

    return theme.copyWith(
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          overlayColor: overlayColor,
          splashFactory: NoSplash.splashFactory,
          shape: actionShape,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          opacity: isLoading ? 0.82 : 1,
          child: AuthBrandHeader(isCompact: isCompact),
        ),
        SizedBox(height: isCompact ? FixbackSizes.space2 : FixbackSizes.space3),
        Theme(
          data: _buildActionTheme(context),
          child: LoginForm(
            key: formKey,
            isLoading: isLoading,
            isSuccess: isSuccess,
            isRateLimited: isRateLimited,
            remainingSeconds: remainingSeconds,
            initialRememberMe: initialRememberMe,
            onRememberMeChanged: onRememberMeChanged,
            onLogin: onLogin,
            onLoginCompleted: onLoginCompleted,
            onSignUp: onSignUp,
            onForgotAccount: onForgotAccount,
            onGoogleSignIn: onGoogleSignIn,
            onAppleSignIn: onAppleSignIn,
          ),
        ),
      ],
    );
  }
}
