import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/auth/presentation/shared/widgets/auth_field_frame.dart';

class AuthPasswordField extends StatelessWidget {
  const AuthPasswordField({
    required this.controller,
    required this.textInputAction,
    required this.obscureText,
    required this.onToggleObscure,
    this.placeholder,
    this.inputKey,
    this.focusNode,
    this.onChanged,
    this.onFieldSubmitted,
    this.autofillHints,
    this.enabled = true,
    this.resetPulse,
    super.key,
  });

  final TextEditingController controller;
  final TextInputAction textInputAction;

  final bool obscureText;
  final VoidCallback onToggleObscure;

  final String? placeholder;
  final Key? inputKey;
  final FocusNode? focusNode;

  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;

  final Iterable<String>? autofillHints;
  final bool enabled;

  final Animation<double>? resetPulse;

  @override
  Widget build(BuildContext context) {
    return AuthFieldFrame(
      label: 'Password',
      placeholder: placeholder,
      resetPulse: resetPulse,
      inputBuilder: (context, decoration) {
        final theme = Theme.of(context);
        final colors = FixbackColors.of(context);

        return TextField(
          key: inputKey,
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          textInputAction: textInputAction,
          obscureText: obscureText,
          autofillHints: autofillHints,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textAlign: TextAlign.start,
          textAlignVertical: TextAlignVertical.center,
          minLines: 1,
          maxLines: 1,
          expands: false,
          onChanged: onChanged,
          onSubmitted: onFieldSubmitted,
          style: FixbackTypography.bodyMediumStyle.copyWith(
            color: enabled ? theme.colorScheme.onSurface : theme.disabledColor,
          ),
          decoration: decoration.copyWith(
            suffixIcon: IconButton(
              onPressed: enabled ? onToggleObscure : null,
              tooltip: obscureText ? 'Show password' : 'Hide password',
              constraints: const BoxConstraints.tightFor(
                width: AuthFieldFrame.iconControlSize,
                height: AuthFieldFrame.iconControlSize,
              ),
              padding: EdgeInsets.zero,
              icon: Icon(
                obscureText
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: enabled ? colors.textSecondary : theme.disabledColor,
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
}
