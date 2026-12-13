import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class RegistrationLayer2OtpField extends StatelessWidget {
  const RegistrationLayer2OtpField({
    required this.controller,
    required this.focusNode,
    required this.displayedCode,
    required this.focusedIndex,
    required this.isVerified,
    required this.errorMessage,
    required this.shakeAnimation,
    required this.successScale,
    required this.onCellTap,
    required this.onPaste,
    required this.onChanged,
    required this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  final String displayedCode;
  final int focusedIndex;

  final bool isVerified;
  final String? errorMessage;

  final Animation<double> shakeAnimation;
  final Animation<double> successScale;

  final ValueChanged<int> onCellTap;
  final VoidCallback onPaste;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  static const Duration _focusDuration = Duration(milliseconds: 190);
  static const Duration _digitDuration = Duration(milliseconds: 160);

  Widget _buildOtpCell(BuildContext context, int index, double width) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final digit = index < displayedCode.length ? displayedCode[index] : '';

    final Color borderColor;

    if (isVerified) {
      borderColor = colors.success;
    } else if (errorMessage != null) {
      borderColor = theme.colorScheme.error;
    } else {
      borderColor = colors.borderSubtle;
    }

    final fieldSurface = Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: 0.065),
      colors.surfaceContainer,
    );

    return GestureDetector(
      key: ValueKey('registration-otp-cell-$index'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onCellTap(index),
      onLongPress: onPaste,
      child: AnimatedContainer(
        duration: _focusDuration,
        curve: Curves.easeInOutCubic,
        width: width,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fieldSurface,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: AnimatedSwitcher(
          duration: _digitDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final slide =
                Tween<Offset>(
                  begin: const Offset(0, 0.22),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                );

            final scale = Tween<double>(begin: 0.78, end: 1).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
            );

            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: slide,
                child: ScaleTransition(scale: scale, child: child),
              ),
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
        final ringLeft = focusedIndex * (cellWidth + gap);

        return AnimatedBuilder(
          animation: shakeAnimation,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(shakeAnimation.value, 0),
              child: child,
            );
          },
          child: AnimatedBuilder(
            animation: successScale,
            builder: (context, child) {
              return Transform.scale(scale: successScale.value, child: child);
            },
            child: SizedBox(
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
                      autofillHints: const [AutofillHints.oneTimeCode],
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
                      return Padding(
                        padding: EdgeInsets.only(right: index == 5 ? 0 : gap),
                        child: _buildOtpCell(context, index, cellWidth),
                      );
                    }),
                  ),

                  if (focusNode.hasFocus && !isVerified)
                    AnimatedPositioned(
                      duration: _focusDuration,
                      curve: Curves.easeInOutCubic,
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
                              color: Theme.of(context).colorScheme.primary,
                              width: 1.7,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
