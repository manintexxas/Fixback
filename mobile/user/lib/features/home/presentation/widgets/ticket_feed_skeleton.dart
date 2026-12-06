import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/core/utils/app_motion.dart';

class TicketFeedSkeleton extends StatefulWidget {
  const TicketFeedSkeleton({super.key});

  @override
  State<TicketFeedSkeleton> createState() => _TicketFeedSkeletonState();
}

class _TicketFeedSkeletonState extends State<TicketFeedSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  bool _reduceMotion = false;

  static const _duration = Duration(milliseconds: 1400);
  static const _cardRadius = 24.0;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(vsync: this, duration: _duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _reduceMotion = AppMotion.reduceMotion(context);

    if (_reduceMotion) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final progress = _reduceMotion ? 0.0 : _controller.value;

        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            FixbackSizes.pagePadding,
            0,
            FixbackSizes.pagePadding,
            FixbackSizes.space4,
          ),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              return Padding(
                padding: const EdgeInsets.only(bottom: FixbackSizes.space4),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: FixbackSizes.contentMaxWidth,
                    ),
                    child: _SkeletonTicketCard(
                      progress: progress,
                      radius: _cardRadius,
                    ),
                  ),
                ),
              );
            }, childCount: 3),
          ),
        );
      },
    );
  }
}

class _SkeletonTicketCard extends StatelessWidget {
  const _SkeletonTicketCard({required this.progress, required this.radius});

  final double progress;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: FixbackColors.neutralSurface),

            // Status placeholder.
            Positioned(
              top: 16,
              left: 16,
              child: _SkeletonBlock(
                progress: progress,
                width: 82,
                height: 26,
                radius: 999,
              ),
            ),

            // Share button placeholder.
            Positioned(
              top: 14,
              right: 14,
              child: _SkeletonBlock(
                progress: progress,
                width: 40,
                height: 40,
                radius: 999,
              ),
            ),

            // Ticket information placeholders.
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBlock(
                    progress: progress,
                    width: 116,
                    height: 11,
                    radius: 4,
                  ),
                  const SizedBox(height: 10),
                  FractionallySizedBox(
                    widthFactor: 0.78,
                    alignment: Alignment.centerLeft,
                    child: _SkeletonBlock(
                      progress: progress,
                      width: double.infinity,
                      height: 19,
                      radius: 5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _SkeletonBlock(
                        progress: progress,
                        width: 76,
                        height: 10,
                        radius: 4,
                      ),
                      const SizedBox(width: 12),
                      _SkeletonBlock(
                        progress: progress,
                        width: 58,
                        height: 10,
                        radius: 4,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: _SkeletonBlock(
                      progress: progress,
                      width: 116,
                      height: 36,
                      radius: 999,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({
    required this.progress,
    required this.width,
    required this.height,
    this.radius = 6,
  });

  final double progress;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shift = progress * 2.4 - 1.2;

    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) {
        return LinearGradient(
          begin: Alignment(shift - 0.5, 0),
          end: Alignment(shift + 0.5, 0),
          colors: [
            FixbackColors.borderSubtle,
            FixbackColors.surface,
            FixbackColors.borderSubtle,
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(bounds);
      },
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: FixbackColors.borderSubtle,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}
