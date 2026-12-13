import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthAmbientBackground extends StatefulWidget {
  const AuthAmbientBackground({super.key});

  @override
  State<AuthAmbientBackground> createState() => _AuthAmbientBackgroundState();
}

class _AuthAmbientBackgroundState extends State<AuthAmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final reduceMotion = MediaQuery.of(context).disableAnimations;

    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: colors.canvas),

        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final progress = _controller.value;

            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: -150 + (progress * 24),
                  right: -145 + (progress * 18),
                  child: _AmbientGlow(color: scheme.primary, size: 370),
                ),
                Positioned(
                  bottom: -175 - (progress * 20),
                  left: -155 + (progress * 22),
                  child: _AmbientGlow(color: colors.accentLilac, size: 400),
                ),
              ],
            );
          },
        ),

        Positioned.fill(
          child: CustomPaint(
            painter: _DotGridPainter(color: colors.borderSubtle),
          ),
        ),
      ],
    );
  }
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: 0.14),
              color.withValues(alpha: 0.055),
              color.withValues(alpha: 0),
            ],
            stops: const [0, 0.48, 1],
          ),
        ),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.28)
      ..style = PaintingStyle.fill;

    const spacing = 24.0;

    for (double y = 20; y < size.height; y += spacing) {
      for (double x = 20; x < size.width; x += spacing) {
        final upperRight = x > size.width * 0.78 && y < size.height * 0.30;

        final lowerLeft = x < size.width * 0.22 && y > size.height * 0.72;

        if (upperRight || lowerLeft) {
          canvas.drawCircle(Offset(x, y), 1, paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
