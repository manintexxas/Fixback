import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

typedef AuthFieldInputBuilder = Widget Function(
  BuildContext context,
  InputDecoration decoration,
);

class AuthFieldFrame extends StatelessWidget {
  const AuthFieldFrame({
    required this.label,
    required this.placeholder,
    required this.inputBuilder,
    this.labelAction,
    this.resetPulse,
    super.key,
  });

  static const double controlHeight = 44;
  static const double interactionHeight = 48;
  static const double iconControlSize = 40;

  final String label;
  final String? placeholder;
  final AuthFieldInputBuilder inputBuilder;
  final Widget? labelAction;
  final Animation<double>? resetPulse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final primary = theme.colorScheme.primary;

    final pulseAnimation =
        resetPulse ?? const AlwaysStoppedAnimation<double>(0);

    final fieldSurface = Color.alphaBlend(
      primary.withValues(alpha: 0.065),
      colors.surfaceContainer,
    );

    final pulseSurface = Color.alphaBlend(
      primary.withValues(alpha: 0.12),
      fieldSurface,
    );

    final restingBorderColor = Color.lerp(colors.borderSubtle, primary, 0.16)!;

    final radius = BorderRadius.circular(FixbackSizes.radiusMedium);

    const verticalInset = (interactionHeight - controlHeight) / 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: FixbackSizes.space1),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: FixbackTypography.labelLargeStyle.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (labelAction != null) labelAction!,
            ],
          ),
        ),
        SizedBox(
          height: interactionHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: verticalInset,
                right: 0,
                bottom: verticalInset,
                left: 0,
                child: AnimatedBuilder(
                  animation: pulseAnimation,
                  builder: (context, child) {
                    final pulse = pulseAnimation.value;

                    final backgroundColor = Color.lerp(
                      fieldSurface,
                      pulseSurface,
                      pulse,
                    )!;

                    final borderColor = Color.lerp(
                      restingBorderColor,
                      primary,
                      pulse,
                    )!;

                    final normalBorder = OutlineInputBorder(
                      borderRadius: radius,
                      borderSide: BorderSide(color: borderColor, width: 1.1),
                    );

                    final focusedBorder = OutlineInputBorder(
                      borderRadius: radius,
                      borderSide: BorderSide(color: primary, width: 1.4),
                    );

                    final decoration = InputDecoration(
                      hintText: placeholder,
                      hintStyle: FixbackTypography.bodyMediumStyle.copyWith(
                        color: colors.textSecondary.withValues(alpha: 0.56),
                      ),
                      isDense: false,
                      filled: true,
                      fillColor: backgroundColor,
                      constraints: const BoxConstraints(
                        minHeight: controlHeight,
                        maxHeight: controlHeight,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: FixbackSizes.space3,
                        vertical: 0,
                      ),
                      border: normalBorder,
                      enabledBorder: normalBorder,
                      focusedBorder: focusedBorder,
                      disabledBorder: normalBorder,
                    );

                    return inputBuilder(context, decoration);
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
