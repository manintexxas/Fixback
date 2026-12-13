import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class RegistrationLayer2OtpField extends StatelessWidget {
  const RegistrationLayer2OtpField({
    required this.controller,
    required this.focusNode,
    required this.displayedCode,
    required this.isVerified,
    required this.errorMessage,
    required this.showCaret,
    required this.shakeAnimation,
    required this.errorResetPulse,
    required this.onCellTap,
    required this.onPaste,
    required this.onChanged,
    required this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  final String displayedCode;

  final bool isVerified;
  final String? errorMessage;
  final bool showCaret;

  final Animation<double> shakeAnimation;
  final Animation<double> errorResetPulse;

  final ValueChanged<int> onCellTap;
  final VoidCallback onPaste;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  static const Duration _focusDuration = Duration(milliseconds: 130);

  static const Duration _digitDuration = Duration(milliseconds: 160);

  Widget _buildOtpCell(
    BuildContext context,
    int index,
    double width, {
    required bool isCaretCell,
    required double errorPulse,
  }) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final digit = index < displayedCode.length ? displayedCode[index] : '';

    final Color? semanticColor;

    if (isVerified) {
      semanticColor = colors.success;
    } else if (errorMessage != null) {
      semanticColor = theme.colorScheme.error;
    } else {
      semanticColor = null;
    }

    final baseSurface = Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: 0.065),
      colors.surfaceContainer,
    );

    final normalSemanticTint = semanticColor == null ? 0.0 : 0.055;

    final flashTint = errorMessage == null ? 0.0 : 0.085 * errorPulse;

    final cellSurface = semanticColor == null
        ? baseSurface
        : Color.alphaBlend(
            semanticColor.withValues(alpha: normalSemanticTint + flashTint),
            baseSurface,
          );

    final borderColor = semanticColor == null
        ? colors.borderSubtle
        : Color.lerp(
            colors.borderSubtle,
            semanticColor,
            0.52 + (errorPulse * 0.22),
          )!;

    final shadows = <BoxShadow>[
      if (isCaretCell)
        BoxShadow(
          color: theme.colorScheme.primary.withValues(alpha: 0.13),
          blurRadius: 8,
          spreadRadius: 0.35,
        ),
      if (errorMessage != null && errorPulse > 0)
        BoxShadow(
          color: theme.colorScheme.error.withValues(alpha: 0.14 * errorPulse),
          blurRadius: 9 * errorPulse,
          spreadRadius: 0.35 * errorPulse,
        ),
    ];

    return GestureDetector(
      key: ValueKey('registration-otp-cell-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onCellTap(index),
      onLongPress: onPaste,
      child: AnimatedContainer(
        duration: _focusDuration,
        curve: Curves.easeOutCubic,
        width: width,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: cellSurface,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: shadows,
        ),
        child: AnimatedSwitcher(
          duration: _digitDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final slide =
                Tween<Offset>(
                  begin: const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                );

            return FadeTransition(
              opacity: animation,
              child: SlideTransition(position: slide, child: child),
            );
          },
          child: digit.isEmpty
              ? const SizedBox.shrink(key: ValueKey('otp-empty-digit'))
              : Text(
                  digit,
                  key: ValueKey('otp-digit-$index-$digit'),
                  style: FixbackTypography.titleMediumStyle.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = FixbackSizes.space2;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cellWidth = (constraints.maxWidth - gap * 5) / 6;

        return AnimatedBuilder(
          animation: shakeAnimation,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(shakeAnimation.value, 0),
              child: child,
            );
          },
          child: AnimatedBuilder(
            animation: errorResetPulse,
            builder: (context, _) {
              return AnimatedBuilder(
                animation: focusNode,
                builder: (context, _) {
                  return AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      final selection = controller.selection;

                      final caretOffset = selection.isValid
                          ? selection.extentOffset
                          : controller.text.length;

                      final focusedIndex = caretOffset.clamp(0, 5).toInt();

                      final shouldShowCaret =
                          showCaret && focusNode.hasFocus && !isVerified;

                      final errorPulse = errorResetPulse.value;

                      final ringLeft = focusedIndex * (cellWidth + gap);

                      return SizedBox(
                        height: 56,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: TextField(
                                controller: controller,
                                focusNode: focusNode,
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.done,
                                textCapitalization: TextCapitalization.none,
                                autocorrect: false,
                                enableSuggestions: false,
                                enableInteractiveSelection: false,
                                showCursor: false,
                                autofillHints: const [
                                  AutofillHints.oneTimeCode,
                                ],
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(6),
                                ],
                                onChanged: onChanged,
                                onSubmitted: (_) => onSubmitted(),
                                style: const TextStyle(
                                  color: Colors.transparent,
                                  fontSize: 1,
                                  height: 1,
                                ),
                                cursorColor: Colors.transparent,
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  disabledBorder: InputBorder.none,
                                  isCollapsed: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),

                            Row(
                              children: List<Widget>.generate(6, (index) {
                                final isCaretCell =
                                    shouldShowCaret && focusedIndex == index;

                                return Padding(
                                  padding: EdgeInsets.only(
                                    right: index == 5 ? 0 : gap,
                                  ),
                                  child: _buildOtpCell(
                                    context,
                                    index,
                                    cellWidth,
                                    isCaretCell: isCaretCell,
                                    errorPulse: errorPulse,
                                  ),
                                );
                              }),
                            ),

                            if (shouldShowCaret)
                              AnimatedPositioned(
                                duration: _focusDuration,
                                curve: Curves.easeOutCubic,
                                left: ringLeft,
                                top: 0,
                                width: cellWidth,
                                height: 56,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        FixbackSizes.radiusMedium,
                                      ),
                                      border: Border.all(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.9),
                                        width: 1.6,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: 0.15),
                                          blurRadius: 9,
                                          spreadRadius: 0.4,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}
