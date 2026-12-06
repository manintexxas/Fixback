import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';

class TicketHero extends StatelessWidget {
  const TicketHero({
    required this.tag,
    required this.child,
    required this.flightChild,
    this.borderRadius = BorderRadius.zero,
    super.key,
  });

  final Object tag;
  final Widget child;
  final Widget flightChild;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: tag,
      curve: Curves.easeInOutCubic,
      reverseCurve: Curves.easeInOutCubic,
      createRectTween: (begin, end) {
        return MaterialRectArcTween(begin: begin, end: end);
      },
      flightShuttleBuilder:
          (
            flightContext,
            animation,
            direction,
            fromHeroContext,
            toHeroContext,
          ) {
            return AnimatedBuilder(
              animation: animation,
              child: flightChild,
              builder: (context, child) {
                final radius = BorderRadius.lerp(
                  BorderRadius.circular(FixbackSizes.radiusXLarge),
                  BorderRadius.zero,
                  animation.value,
                )!;

                return ClipRRect(borderRadius: radius, child: child);
              },
            );
          },
      child: ClipRRect(borderRadius: borderRadius, child: child),
    );
  }
}
