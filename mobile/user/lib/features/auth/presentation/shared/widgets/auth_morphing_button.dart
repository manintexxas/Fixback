import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/auth/presentation/shared/widgets/auth_field_frame.dart';

class AuthMorphingButton extends StatelessWidget {
  const AuthMorphingButton({
    required this.buttonKey,
    required this.isLoading,
    required this.isSuccess,
    required this.isEnabled,
    required this.onPressed,
    required this.idleChild,
    required this.idleBackgroundColor,
    required this.idleForegroundColor,
    required this.disabledIdleBackgroundColor,
    required this.disabledIdleForegroundColor,
    required this.morphBackgroundColor,
    required this.morphForegroundColor,
    this.colorAnimationDuration = morphDuration,
    this.loadingChild,
    this.successChild,
    super.key,
  });

  static const Duration morphDuration = Duration(milliseconds: 250);
  static const Duration contentDuration = Duration(milliseconds: 180);

  final Key buttonKey;

  final bool isLoading;
  final bool isSuccess;
  final bool isEnabled;

  final VoidCallback onPressed;

  final Widget idleChild;
  final Widget? loadingChild;
  final Widget? successChild;

  final Color idleBackgroundColor;
  final Color idleForegroundColor;

  final Color disabledIdleBackgroundColor;
  final Color disabledIdleForegroundColor;

  final Color morphBackgroundColor;
  final Color morphForegroundColor;

  final Duration colorAnimationDuration;

  @override
  Widget build(BuildContext context) {
    final isMorphing = isLoading || isSuccess;

    final backgroundColor = isMorphing
        ? morphBackgroundColor
        : idleBackgroundColor;

    final foregroundColor = isMorphing
        ? morphForegroundColor
        : idleForegroundColor;

    final disabledBackgroundColor = isMorphing
        ? morphBackgroundColor
        : disabledIdleBackgroundColor;

    final disabledForegroundColor = isMorphing
        ? morphForegroundColor
        : disabledIdleForegroundColor;

    final Widget content;

    if (isLoading) {
      content = KeyedSubtree(
        key: const ValueKey('auth-morph-loading'),
        child:
            loadingChild ??
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: morphForegroundColor,
              ),
            ),
      );
    } else if (isSuccess) {
      content = KeyedSubtree(
        key: const ValueKey('auth-morph-success'),
        child:
            successChild ?? AuthSuccessCheckmark(color: morphForegroundColor),
      );
    } else {
      content = KeyedSubtree(
        key: const ValueKey('auth-morph-idle'),
        child: idleChild,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final fullWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        final targetWidth = isMorphing
            ? AuthFieldFrame.controlHeight
            : fullWidth;

        final buttonRadius = isMorphing
            ? AuthFieldFrame.controlHeight / 2
            : FixbackSizes.radiusMedium;

        return Align(
          alignment: Alignment.center,
          child: AnimatedContainer(
            duration: morphDuration,
            curve: Curves.easeInOutCubic,
            width: targetWidth,
            height: AuthFieldFrame.controlHeight,
            child: FilledButton(
              key: buttonKey,
              onPressed: isEnabled && !isMorphing ? onPressed : null,
              style: FilledButton.styleFrom(
                backgroundColor: backgroundColor,
                foregroundColor: foregroundColor,
                disabledBackgroundColor: disabledBackgroundColor,
                disabledForegroundColor: disabledForegroundColor,
                minimumSize: const Size.fromHeight(
                  AuthFieldFrame.controlHeight,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                elevation: 0,
                animationDuration: colorAnimationDuration,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(buttonRadius),
                ),
              ),
              child: AnimatedSwitcher(
                duration: contentDuration,
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: content,
              ),
            ),
          ),
        );
      },
    );
  }
}

class AuthSuccessCheckmark extends StatelessWidget {
  const AuthSuccessCheckmark({required this.color, super.key});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: CustomPaint(painter: _AuthSuccessCheckmarkPainter(color)),
    );
  }
}

class _AuthSuccessCheckmarkPainter extends CustomPainter {
  const _AuthSuccessCheckmarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.76)
      ..lineTo(size.width * 0.84, size.height * 0.24);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _AuthSuccessCheckmarkPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
