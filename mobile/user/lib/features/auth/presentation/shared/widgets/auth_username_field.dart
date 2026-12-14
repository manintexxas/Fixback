import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/auth/presentation/shared/widgets/auth_field_frame.dart';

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
          inputFormatters: const [_LowercaseUsernameFormatter()],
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

class _LowercaseUsernameFormatter extends TextInputFormatter {
  const _LowercaseUsernameFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) {
      return newValue;
    }

    final normalizedText = newValue.text
        .replaceAll(RegExp(r'\s+'), '')
        .toLowerCase();

    if (normalizedText == newValue.text) {
      return newValue;
    }

    int mapOffset(int offset) {
      if (offset < 0) {
        return normalizedText.length;
      }

      final safeOffset = offset.clamp(0, newValue.text.length).toInt();

      return newValue.text
          .substring(0, safeOffset)
          .replaceAll(RegExp(r'\s+'), '')
          .toLowerCase()
          .length;
    }

    final selection = newValue.selection;

    return newValue.copyWith(
      text: normalizedText,
      selection: TextSelection(
        baseOffset: mapOffset(selection.baseOffset),
        extentOffset: mapOffset(selection.extentOffset),
        affinity: selection.affinity,
        isDirectional: selection.isDirectional,
      ),
      composing: TextRange.empty,
    );
  }
}
