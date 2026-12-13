import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class RegistrationLayer2OtpField extends StatefulWidget {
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

  static const Duration successAnimationDuration = Duration(milliseconds: 420);

  @override
  State<RegistrationLayer2OtpField> createState() =>
      _RegistrationLayer2OtpFieldState();
}

class _RegistrationLayer2OtpFieldState extends State<RegistrationLayer2OtpField>
    with SingleTickerProviderStateMixin {
  static const Duration _focusDuration = Duration(milliseconds: 130);

  static const Duration _digitDuration = Duration(milliseconds: 160);

  late final AnimationController _successController;

  bool _normalizingSelection = false;

  @override
  void initState() {
    super.initState();

    widget.controller.addListener(_enforceSelectionAtEnd);

    _successController = AnimationController(
      vsync: this,
      duration: RegistrationLayer2OtpField.successAnimationDuration,
    );

    if (widget.isVerified) {
      _successController.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant RegistrationLayer2OtpField oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_enforceSelectionAtEnd);
      widget.controller.addListener(_enforceSelectionAtEnd);

      _enforceSelectionAtEnd();
    }

    if (!oldWidget.isVerified && widget.isVerified) {
      if (MediaQuery.of(context).disableAnimations) {
        _successController.value = 1;
      } else {
        _successController.forward(from: 0);
      }
    } else if (oldWidget.isVerified && !widget.isVerified) {
      _successController.reset();
    }
  }

  void _enforceSelectionAtEnd() {
    if (_normalizingSelection) return;

    final currentValue = widget.controller.value;
    final currentSelection = currentValue.selection;
    final endOffset = currentValue.text.length;

    final alreadyAtEnd =
        currentSelection.isValid &&
        currentSelection.isCollapsed &&
        currentSelection.extentOffset == endOffset;

    if (alreadyAtEnd) return;

    _normalizingSelection = true;

    try {
      widget.controller.value = currentValue.copyWith(
        selection: TextSelection.collapsed(offset: endOffset),
      );
    } finally {
      _normalizingSelection = false;
    }
  }

  double _staggeredSuccessProgress(int index, double animationValue) {
    const staggerInterval = 0.075;

    final start = index * staggerInterval;

    final progress = ((animationValue - start) / (1 - start))
        .clamp(0.0, 1.0)
        .toDouble();

    return Curves.easeOutCubic.transform(progress);
  }

  Widget _buildOtpCell(
    BuildContext context,
    int index,
    double width, {
    required bool isCaretCell,
    required double errorPulse,
    required double successProgress,
  }) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final digit = index < widget.displayedCode.length
        ? widget.displayedCode[index]
        : '';

    final Color? semanticColor;

    if (widget.isVerified) {
      semanticColor = colors.success;
    } else if (widget.errorMessage != null) {
      semanticColor = theme.colorScheme.error;
    } else {
      semanticColor = null;
    }

    final baseSurface = Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: 0.065),
      colors.surfaceContainer,
    );

    final normalSemanticTint = widget.isVerified
        ? 0.04 + (0.04 * successProgress)
        : semanticColor == null
        ? 0.0
        : 0.055;

    final flashTint = widget.errorMessage == null ? 0.0 : 0.085 * errorPulse;

    final cellSurface = semanticColor == null
        ? baseSurface
        : Color.alphaBlend(
            semanticColor.withValues(alpha: normalSemanticTint + flashTint),
            baseSurface,
          );

    final borderProgress = widget.isVerified
        ? 0.45 + (0.4 * successProgress)
        : 0.52 + (errorPulse * 0.22);

    final borderColor = semanticColor == null
        ? colors.borderSubtle
        : Color.lerp(colors.borderSubtle, semanticColor, borderProgress)!;

    final shadows = <BoxShadow>[
      if (isCaretCell)
        BoxShadow(
          color: theme.colorScheme.primary.withValues(alpha: 0.13),
          blurRadius: 8,
          spreadRadius: 0.35,
        ),

      if (widget.isVerified && successProgress > 0)
        BoxShadow(
          color: colors.success.withValues(alpha: 0.12 * successProgress),
          blurRadius: 8 * successProgress,
          spreadRadius: 0.3 * successProgress,
        ),

      if (widget.errorMessage != null && errorPulse > 0)
        BoxShadow(
          color: theme.colorScheme.error.withValues(alpha: 0.14 * errorPulse),
          blurRadius: 9 * errorPulse,
          spreadRadius: 0.35 * errorPulse,
        ),
    ];

    final scale = widget.isVerified ? 0.96 + (0.04 * successProgress) : 1.0;

    return Transform.scale(
      scale: scale,
      alignment: Alignment.center,
      child: AnimatedContainer(
        key: ValueKey('registration-otp-cell-$index'),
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
  void dispose() {
    widget.controller.removeListener(_enforceSelectionAtEnd);

    _successController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gap = FixbackSizes.space2;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cellWidth = (constraints.maxWidth - gap * 5) / 6;

        return AnimatedBuilder(
          animation: widget.shakeAnimation,
          builder: (context, child) {
            return Transform.translate(
              offset: Offset(widget.shakeAnimation.value, 0),
              child: child,
            );
          },
          child: AnimatedBuilder(
            animation: widget.errorResetPulse,
            builder: (context, _) {
              return AnimatedBuilder(
                animation: widget.focusNode,
                builder: (context, _) {
                  return AnimatedBuilder(
                    animation: widget.controller,
                    builder: (context, _) {
                      return AnimatedBuilder(
                        animation: _successController,
                        builder: (context, _) {
                          final selection = widget.controller.selection;

                          final caretOffset = selection.isValid
                              ? selection.extentOffset
                              : widget.controller.text.length;

                          final focusedIndex = caretOffset.clamp(0, 5).toInt();

                          final shouldShowCaret =
                              widget.showCaret &&
                              widget.focusNode.hasFocus &&
                              !widget.isVerified;

                          final errorPulse = widget.errorResetPulse.value;

                          final successAnimation = _successController.value;

                          final ringLeft = focusedIndex * (cellWidth + gap);

                          return GestureDetector(
                            key: const ValueKey(
                              'registration-otp-input-surface',
                            ),
                            behavior: HitTestBehavior.opaque,

                            // All six cells and the gaps share one
                            // interaction target.
                            // The parent always moves selection to the end.
                            onTap: () => widget.onCellTap(0),
                            onLongPress: widget.onPaste,

                            child: SizedBox(
                              height: 56,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: TextField(
                                        controller: widget.controller,
                                        focusNode: widget.focusNode,
                                        keyboardType: TextInputType.number,
                                        textInputAction: TextInputAction.done,
                                        textCapitalization:
                                            TextCapitalization.none,
                                        autocorrect: false,
                                        enableSuggestions: false,
                                        enableInteractiveSelection: false,
                                        showCursor: false,
                                        autofillHints: const [
                                          AutofillHints.oneTimeCode,
                                        ],
                                        inputFormatters: [
                                          FilteringTextInputFormatter
                                              .digitsOnly,
                                          LengthLimitingTextInputFormatter(6),
                                        ],
                                        onChanged: widget.onChanged,
                                        onSubmitted: (_) {
                                          widget.onSubmitted();
                                        },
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
                                  ),

                                  Row(
                                    children: List<Widget>.generate(6, (index) {
                                      final isCaretCell =
                                          shouldShowCaret &&
                                          focusedIndex == index;

                                      final successProgress =
                                          _staggeredSuccessProgress(
                                            index,
                                            successAnimation,
                                          );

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
                                          successProgress: successProgress,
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
                            ),
                          );
                        },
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
