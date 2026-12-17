import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

/// Shared composer card used by Home and the Profile empty state.
class HomePostComposerCard extends StatelessWidget {
  const HomePostComposerCard({
    required this.onAddTap,
    required this.isBusy,
    this.addButtonKey,
    this.showAddButton = true,
    super.key,
  });

  final Key? addButtonKey;
  final VoidCallback? onAddTap;
  final bool isBusy;
  final bool showAddButton;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return CustomPaint(
      key: key,
      foregroundPainter: _DashedBorderPainter(
        color: fixback.borderSubtle,
        radius: FixbackSizes.cardRadius,
      ),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 164),
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackSizes.space4,
          vertical: FixbackSizes.space4,
        ),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'What do you want to share?',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (showAddButton) ...[
              const SizedBox(height: FixbackSizes.space4),
              InkWell(
                key: addButtonKey,
                onTap: isBusy ? null : onAddTap,
                customBorder: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
                ),
                child: Container(
                  width: 58,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fixback.surfaceContainer,
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusLarge,
                    ),
                    border: Border.all(color: fixback.borderSubtle),
                  ),
                  child: isBusy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.add_rounded,
                          size: 32,
                          color: theme.colorScheme.onSurface,
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    required this.radius,
  });

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 5).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + 4;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
