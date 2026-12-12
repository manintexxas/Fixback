import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'auth_field_frame.dart';

class AuthUsernameField extends StatelessWidget {
  const AuthUsernameField({
    required this.controller,
    required this.textInputAction,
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
      label: 'Username',
      placeholder: placeholder,
      resetPulse: resetPulse,
      inputBuilder: (context, decoration) {
        final theme = Theme.of(context);

        return TextField(
          key: inputKey,
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          textInputAction: textInputAction,
          autofillHints: autofillHints,
          autocorrect: false,
          enableSuggestions: true,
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
          decoration: decoration,
        );
      },
    );
  }
}
