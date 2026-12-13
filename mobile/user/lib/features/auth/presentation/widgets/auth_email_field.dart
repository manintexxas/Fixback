import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_field_frame.dart';

class AuthEmailField extends StatelessWidget {
  const AuthEmailField({
    required this.controller,
    required this.textInputAction,
    this.placeholder,
    this.inputKey,
    this.focusNode,
    this.onChanged,
    this.onFieldSubmitted,
    this.enabled = true,
    this.errorText,
    this.helperText = 'We’ll send a verification code to this email address.',
    super.key,
  });

  final TextEditingController controller;
  final TextInputAction textInputAction;

  final String? placeholder;
  final Key? inputKey;

  final FocusNode? focusNode;

  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;

  final bool enabled;
  final String? errorText;
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AuthFieldFrame(
          label: 'Email address',
          placeholder: placeholder,
          inputBuilder: (context, decoration) {
            return TextField(
              key: inputKey,
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              keyboardType: TextInputType.emailAddress,
              textInputAction: textInputAction,
              textCapitalization: TextCapitalization.none,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.email],
              textAlign: TextAlign.start,
              textAlignVertical: TextAlignVertical.center,
              minLines: 1,
              maxLines: 1,
              expands: false,
              inputFormatters: [LengthLimitingTextInputFormatter(254)],
              onChanged: onChanged,
              onSubmitted: onFieldSubmitted,
              style: FixbackTypography.bodyMediumStyle.copyWith(
                color: enabled
                    ? theme.colorScheme.onSurface
                    : theme.disabledColor,
              ),
              decoration: decoration,
            );
          },
        ),

        const SizedBox(height: FixbackSizes.space1),

        if (errorText != null)
          Text(
            errorText!,
            key: const ValueKey('registration-email-error'),
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: theme.colorScheme.error,
            ),
          )
        else if (helperText != null)
          Text(
            helperText!,
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: colors.textSecondary,
            ),
          ),
      ],
    );
  }
}
