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

  static const Duration _feedbackDuration = Duration(milliseconds: 180);
  static const double _errorAreaHeight = 42;

  Widget _buildErrorFeedback(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final errorColor = theme.colorScheme.error;

    final backgroundColor = Color.alphaBlend(
      errorColor.withValues(alpha: 0.075),
      colors.surfaceContainer,
    );

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space2,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
        border: Border.all(
          color: errorColor.withValues(alpha: 0.24),
          width: 0.8,
        ),
      ),
      child: Text(
        errorText!,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: FixbackTypography.bodySmallStyle.copyWith(
          color: errorColor,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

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
              inputFormatters: [
                LengthLimitingTextInputFormatter(254),
                const _LowercaseEmailFormatter(),
              ],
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

        const SizedBox(height: 12),

        SizedBox(
          height: _errorAreaHeight,
          child: Center(
            child: AnimatedSwitcher(
              duration: _feedbackDuration,
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                return FadeTransition(opacity: animation, child: child);
              },
              child: errorText == null
                  ? const SizedBox.expand(
                      key: ValueKey('registration-email-error-empty'),
                    )
                  : Padding(
                      key: ValueKey('registration-email-error-$errorText'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: FixbackSizes.space1,
                      ),
                      child: _buildErrorFeedback(context),
                    ),
            ),
          ),
        ),

        const SizedBox(height: 8),

        if (helperText != null)
          Text(
            helperText!,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: FixbackTypography.bodySmallStyle.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
      ],
    );
  }
}

class _LowercaseEmailFormatter extends TextInputFormatter {
  const _LowercaseEmailFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) {
      return newValue;
    }

    final lowerText = newValue.text.toLowerCase();

    if (lowerText == newValue.text) {
      return newValue;
    }

    int mapOffset(int offset) {
      if (offset < 0) return lowerText.length;

      final safeOffset = offset.clamp(0, newValue.text.length).toInt();

      return newValue.text.substring(0, safeOffset).toLowerCase().length;
    }

    final selection = newValue.selection;

    return newValue.copyWith(
      text: lowerText,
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
