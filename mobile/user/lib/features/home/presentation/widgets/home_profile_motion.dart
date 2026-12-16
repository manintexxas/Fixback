import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';

Future<void> showHomeUserProfileBottomSheet({
  required BuildContext context,
  required HomePreviewPostData post,
}) async {
  final theme = Theme.of(context);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: theme.colorScheme.scrim.withValues(alpha: 0.38),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    showDragHandle: true,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 300),
      reverseDuration: Duration(milliseconds: 220),
    ),
    builder: (_) => _HomeUserProfileSheet(post: post),
  );
}

class _HomeUserProfileSheet extends StatefulWidget {
  const _HomeUserProfileSheet({required this.post});

  final HomePreviewPostData post;

  @override
  State<_HomeUserProfileSheet> createState() => _HomeUserProfileSheetState();
}

class _HomeUserProfileSheetState extends State<_HomeUserProfileSheet> {
  static const double _previewExtent = 0.48;
  static const Duration _expandDuration = Duration(milliseconds: 420);
  static const Duration _collapseDuration = Duration(milliseconds: 360);

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  bool _showFullProfile = false;
  bool _isChangingView = false;

  @override
  void initState() {
    super.initState();
    _sheetController.addListener(_handleSheetExtentChanged);
  }

  @override
  void dispose() {
    _sheetController
      ..removeListener(_handleSheetExtentChanged)
      ..dispose();
    super.dispose();
  }

  void _handleSheetExtentChanged() {
    if (mounted) setState(() {});
  }

  double get _cornerRadius {
    if (!_sheetController.isAttached) return 24;
    final progress = ((_sheetController.size - _previewExtent) /
            (1 - _previewExtent))
        .clamp(0.0, 1.0);
    return lerpDouble(
      24,
      0,
      Curves.easeOutCubic.transform(progress),
    )!;
  }

  Future<void> _openFullProfile() async {
    if (_isChangingView || !_sheetController.isAttached) return;

    setState(() => _isChangingView = true);
    await _sheetController.animateTo(
      1,
      duration: _expandDuration,
      curve: Curves.easeOutCubic,
    );

    if (!mounted) return;
    setState(() {
      _showFullProfile = true;
      _isChangingView = false;
    });
  }

  Future<void> _returnToPreview() async {
    if (_isChangingView || !_sheetController.isAttached) return;

    setState(() => _isChangingView = true);
    await _sheetController.animateTo(
      _previewExtent,
      duration: _collapseDuration,
      curve: Curves.easeInCubic,
    );

    if (!mounted) return;
    setState(() {
      _showFullProfile = false;
      _isChangingView = false;
    });
  }

  void _connect() {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Connections are not available yet.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return DraggableScrollableSheet(
      key: ValueKey<String>('home-profile-sheet-${widget.post.username}'),
      controller: _sheetController,
      initialChildSize: _previewExtent,
      minChildSize: 0.40,
      maxChildSize: 1,
      snap: true,
      snapSizes: const [_previewExtent, 1],
      expand: false,
      builder: (context, scrollController) {
        return ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(_cornerRadius),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: theme.colorScheme.surface),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                controller: scrollController,
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  FixbackSizes.space3,
                  FixbackSizes.pagePadding,
                  FixbackSizes.space5,
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  reverseDuration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: _showFullProfile
                      ? _buildFullProfile(theme, fixback)
                      : _buildProfilePreview(theme, fixback),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProfilePreview(ThemeData theme, FixbackColors fixback) {
    return Column(
      key: const ValueKey('home-profile-preview-content'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildIdentityHeader(theme, fixback, compact: true),
        const SizedBox(height: FixbackSizes.space4),
        _buildStatisticsStrip(theme, fixback),
        const SizedBox(height: FixbackSizes.space4),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: FilledButton(
                  key: const ValueKey('home-profile-connect'),
                  onPressed: _connect,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Connect'),
                ),
              ),
            ),
            const SizedBox(width: FixbackSizes.space2),
            Expanded(
              child: SizedBox(
                height: 44,
                child: OutlinedButton(
                  key: const ValueKey('home-profile-see-profile'),
                  onPressed: _openFullProfile,
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusMedium,
                      ),
                    ),
                    textStyle: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('See Profile'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FixbackSizes.space2),
        Center(
          child: Text(
            'Preview profile data',
            style: theme.textTheme.labelSmall?.copyWith(
              color: fixback.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFullProfile(ThemeData theme, FixbackColors fixback) {
    final username = widget.post.username;
    final displayName = switch (username) {
      'mayaputri' => 'Maya Putri',
      'dimaspratama' => 'Dimas Pratama',
      'alyanabila' => 'Alya Nabila',
      _ => username,
    };

    return Column(
      key: ValueKey<String>('home-profile-full-content-$username'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('home-profile-back-to-preview'),
              tooltip: 'Back to profile preview',
              onPressed: _returnToPreview,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            const SizedBox(width: FixbackSizes.space1),
            Expanded(
              child: Text(
                'Profile',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              'PREVIEW DATA',
              style: theme.textTheme.labelSmall?.copyWith(
                color: fixback.textSecondary,
                letterSpacing: 0.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: FixbackSizes.space4),
        _buildIdentityHeader(
          theme,
          fixback,
          compact: false,
          displayName: displayName,
        ),
        const SizedBox(height: FixbackSizes.space3),
        Text(
          'Community member sharing local updates and civic reports.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: fixback.textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: FixbackSizes.space2),
        Row(
          children: [
            Icon(
              Icons.location_on_outlined,
              size: 16,
              color: fixback.textSecondary,
            ),
            const SizedBox(width: FixbackSizes.space1),
            Expanded(
              child: Text(
                widget.post.locationLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: fixback.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FixbackSizes.space4),
        _buildStatisticsStrip(theme, fixback),
        const SizedBox(height: FixbackSizes.space5),
        Divider(color: fixback.borderSubtle, height: 1),
        const SizedBox(height: FixbackSizes.space4),
        Row(
          children: [
            Expanded(
              child: Text(
                'Post History',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              widget.post.postCount.toString(),
              style: theme.textTheme.labelMedium?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: FixbackSizes.space3),
        _DummyProfilePostCard(
          title: widget.post.title,
          description: widget.post.description,
          dateLabel: widget.post.freshnessLabel,
        ),
        const SizedBox(height: FixbackSizes.space2),
        const _DummyProfilePostCard(
          title: 'Street conditions reported near the school',
          description:
              'A community update about a pedestrian route that needs attention.',
          dateLabel: '3 days ago',
        ),
        const SizedBox(height: FixbackSizes.space2),
        const _DummyProfilePostCard(
          title: 'Drainage inspection after rainfall',
          description:
              'A follow-up update shared with the surrounding community.',
          dateLabel: '1 week ago',
        ),
      ],
    );
  }

  Widget _buildIdentityHeader(
    ThemeData theme,
    FixbackColors fixback, {
    required bool compact,
    String? displayName,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        AppUserAvatar(
          size: compact ? 48 : 72,
          backgroundColor: fixback.surfaceContainer,
          child: Text(
            widget.post.authorInitials,
            style: compact
                ? theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  )
                : theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayName ?? widget.post.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (compact
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.titleLarge)
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (!compact) ...[
                const SizedBox(height: FixbackSizes.space1),
                Text(
                  '@${widget.post.username}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                ),
              ] else ...[
                const SizedBox(height: FixbackSizes.space1),
                Text(
                  widget.post.locationLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (compact) ...[
          const SizedBox(width: FixbackSizes.space2),
          Container(
            constraints: const BoxConstraints(minWidth: 76),
            padding: const EdgeInsets.symmetric(
              horizontal: FixbackSizes.space2,
              vertical: FixbackSizes.space2,
            ),
            decoration: BoxDecoration(
              color: fixback.surfaceContainer,
              borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
              border: Border.all(color: fixback.borderSubtle),
            ),
            child: Column(
              children: [
                Text(
                  'CONTRIBUTION',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fixback.textSecondary,
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.35,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.post.contributionLevel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ] else
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: FixbackSizes.space2,
              vertical: FixbackSizes.space1,
            ),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
            ),
            child: Text(
              widget.post.contributionLevel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildStatisticsStrip(ThemeData theme, FixbackColors fixback) {
    final postCount = widget.post.postCount;
    final metrics = <_HomeProfileMetricData>[
      _HomeProfileMetricData(
        label: 'Posts',
        count: postCount,
        trend: '20%',
        trendIcon: Icons.trending_up_rounded,
        icon: Icons.article_outlined,
        trendColor: fixback.success,
      ),
      _HomeProfileMetricData(
        label: 'Contrib.',
        count: postCount + widget.post.locationCount,
        trend: '11%',
        trendIcon: Icons.trending_down_rounded,
        icon: Icons.volunteer_activism_outlined,
        trendColor: fixback.warning,
      ),
      _HomeProfileMetricData(
        label: 'Connections',
        count: 128,
        trend: '0%',
        trendIcon: Icons.trending_flat_rounded,
        icon: Icons.groups_rounded,
        trendColor: fixback.textSecondary,
      ),
      _HomeProfileMetricData(
        label: 'Impact',
        count: postCount * 3 + widget.post.locationCount,
        trend: '24%',
        trendIcon: Icons.trending_up_rounded,
        icon: Icons.insights_rounded,
        trendColor: theme.colorScheme.primary,
      ),
    ];

    return Row(
      children: [
        for (var index = 0; index < metrics.length; index++) ...[
          if (index > 0) const SizedBox(width: FixbackSizes.space1),
          Expanded(
            child: _HomeProfileMetricCard(
              data: metrics[index],
              theme: theme,
              fixback: fixback,
            ),
          ),
        ],
      ],
    );
  }
}

class _HomeProfileMetricData {
  const _HomeProfileMetricData({
    required this.label,
    required this.count,
    required this.trend,
    required this.trendIcon,
    required this.icon,
    required this.trendColor,
  });

  final String label;
  final int count;
  final String trend;
  final IconData trendIcon;
  final IconData icon;
  final Color trendColor;
}

class _HomeProfileMetricCard extends StatelessWidget {
  const _HomeProfileMetricCard({
    required this.data,
    required this.theme,
    required this.fixback,
  });

  final _HomeProfileMetricData data;
  final ThemeData theme;
  final FixbackColors fixback;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey<String>('home-profile-stat-${data.label.toLowerCase()}'),
      height: 96,
      padding: const EdgeInsets.all(FixbackSizes.space1),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: data.trendColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
                ),
                child: Icon(data.icon, size: 14, color: data.trendColor),
              ),
              const Spacer(),
              Icon(data.trendIcon, size: 9, color: data.trendColor),
              Flexible(
                child: Text(
                  data.trend,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: data.trendColor,
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            data.count.toString(),
            maxLines: 1,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            data.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fixback.textSecondary,
              fontSize: 8,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DummyProfilePostCard extends StatelessWidget {
  const _DummyProfilePostCard({
    required this.title,
    required this.description,
    required this.dateLabel,
  });

  final String title;
  final String description;
  final String dateLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(FixbackSizes.space3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: FixbackSizes.space1),
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: fixback.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: FixbackSizes.space2),
          Text(
            dateLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fixback.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class ContainerTransformPageRoute<T> extends PageRouteBuilder<T> {
  ContainerTransformPageRoute({
    required WidgetBuilder builder,
    RouteSettings? settings,
  }) : super(
         settings: settings,
         opaque: false,
         barrierDismissible: false,
         barrierColor: Colors.black12,
         barrierLabel: 'Expanded content',
         transitionDuration: const Duration(milliseconds: 420),
         reverseTransitionDuration: const Duration(milliseconds: 360),
         pageBuilder: (context, animation, secondaryAnimation) => builder(
           context,
         ),
         transitionsBuilder: (
           context,
           animation,
           secondaryAnimation,
           child,
         ) {
           final curvedAnimation = CurvedAnimation(
             parent: animation,
             curve: Curves.easeOutCubic,
             reverseCurve: Curves.easeInCubic,
           );

           return FadeTransition(
             opacity: curvedAnimation,
             child: child,
           );
         },
       );
}

class ContainerTransformSurface extends StatelessWidget {
  const ContainerTransformSurface({
    required this.tag,
    required this.expanded,
    required this.child,
    super.key,
  });

  final Object tag;
  final bool expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: Hero(
            tag: tag,
            createRectTween: (begin, end) => MaterialRectArcTween(
              begin: begin,
              end: end,
            ),
            flightShuttleBuilder: _buildFlightShuttle,
            placeholderBuilder: (context, size, child) =>
                SizedBox.fromSize(size: size),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(
                  expanded ? 0 : FixbackSizes.cardRadius,
                ),
                border: expanded
                    ? null
                    : Border.all(color: fixback.borderSubtle),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

Widget _buildFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final isOpening = flightDirection == HeroFlightDirection.push;
  final startRadius = isOpening ? FixbackSizes.cardRadius : 0.0;
  final endRadius = isOpening ? 0.0 : FixbackSizes.cardRadius;
  final fixback = FixbackColors.of(flightContext);
  final surface = Theme.of(flightContext).colorScheme.surface;

  return AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final progress = Curves.easeInOutCubic.transform(animation.value);
      final radius = lerpDouble(startRadius, endRadius, progress)!;
      final borderWidth = lerpDouble(
        isOpening ? 1 : 0,
        isOpening ? 0 : 1,
        progress,
      )!;

      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface,
            border: borderWidth > 0
                ? Border.all(
                    color: fixback.borderSubtle,
                    width: borderWidth,
                  )
                : null,
          ),
          child: const SizedBox.expand(),
        ),
      );
    },
  );
}
