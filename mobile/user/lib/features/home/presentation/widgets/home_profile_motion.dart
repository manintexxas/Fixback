import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';

typedef HomeProfileHistoryOpenCallback = void Function(
  HomeProfileHistoryItem item,
  Rect? sourceRect,
);

class HomeProfileSheetController {
  VoidCallback? _onBack;

  void handleBack() => _onBack?.call();
}

Future<void> showHomeUserProfileBottomSheet({
  required BuildContext context,
  required HomeProfilePreviewData profile,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push<void>(
    HomeProfileModalRoute<void>(
      profile: profile,
      onBack: () => navigator.maybePop(),
      onOpenPost: (_, __) {},
    ),
  );
}

class HomeProfileModalRoute<T> extends PageRouteBuilder<T> {
  HomeProfileModalRoute({
    required HomeProfilePreviewData profile,
    required VoidCallback onBack,
    required HomeProfileHistoryOpenCallback onOpenPost,
    this.initiallyExpanded = false,
    RouteSettings? settings,
  }) : super(
         settings: settings,
         opaque: false,
         barrierDismissible: false,
         barrierColor: Colors.transparent,
         barrierLabel: 'Profile preview',
         transitionDuration: const Duration(milliseconds: 540),
         reverseTransitionDuration: const Duration(milliseconds: 440),
         pageBuilder: (context, animation, secondaryAnimation) =>
             _HomeProfileModalPage(
               profile: profile,
               initiallyExpanded: initiallyExpanded,
               onBack: onBack,
               onOpenPost: onOpenPost,
             ),
         transitionsBuilder: (context, animation, secondaryAnimation, child) {
           final curved = CurvedAnimation(
             parent: animation,
             curve: Curves.easeOutCubic,
             reverseCurve: Curves.easeInCubic,
           );
           return FadeTransition(
             opacity: curved,
             child: SlideTransition(
               position: Tween<Offset>(
                 begin: const Offset(0, 0.18),
                 end: Offset.zero,
               ).animate(curved),
               child: child,
             ),
           );
         },
       );

  final bool initiallyExpanded;
}

class HomePostContainerTransformRoute<T> extends PageRouteBuilder<T> {
  HomePostContainerTransformRoute({
    required WidgetBuilder builder,
    RouteSettings? settings,
  }) : super(
         settings: settings,
         opaque: true,
         barrierDismissible: false,
         transitionDuration: const Duration(milliseconds: 780),
         reverseTransitionDuration: const Duration(milliseconds: 680),
         pageBuilder: (context, animation, secondaryAnimation) =>
             builder(context),
         transitionsBuilder: (context, animation, secondaryAnimation, child) {
           // The Hero surface owns the spatial transform. Content fade is
           // deliberately sequenced inside the destination detail page.
           return child;
         },
       );

}

class _HomeProfileModalPage extends StatelessWidget {
  const _HomeProfileModalPage({
    required this.profile,
    required this.initiallyExpanded,
    required this.onBack,
    required this.onOpenPost,
  });

  final HomeProfilePreviewData profile;
  final bool initiallyExpanded;
  final VoidCallback onBack;
  final HomeProfileHistoryOpenCallback onOpenPost;

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) onBack();
      },
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('home-profile-backdrop'),
                behavior: HitTestBehavior.opaque,
                onTap: onBack,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.scrim.withValues(
                    alpha: 0.38,
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                child: HomeProfileBottomSheet(
                  profile: profile,
                  initiallyExpanded: initiallyExpanded,
                  onBack: onBack,
                  onOpenPost: onOpenPost,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeProfileBottomSheet extends StatefulWidget {
  const HomeProfileBottomSheet({
    required this.profile,
    required this.initiallyExpanded,
    required this.onBack,
    required this.onOpenPost,
    this.controller,
    super.key,
  });

  final HomeProfilePreviewData profile;
  final bool initiallyExpanded;
  final VoidCallback onBack;
  final HomeProfileHistoryOpenCallback onOpenPost;
  final HomeProfileSheetController? controller;

  @override
  State<HomeProfileBottomSheet> createState() => _HomeProfileBottomSheetState();
}

class _HomeProfileBottomSheetState extends State<HomeProfileBottomSheet>
    with TickerProviderStateMixin {
  static const Duration _contentFadeDuration = Duration(milliseconds: 240);
  static const Duration _containerDuration = Duration(milliseconds: 680);

  late final AnimationController _containerController;
  late final AnimationController _contentController;

  bool _isExpanded = false;
  bool _isTransitioning = false;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
    _containerController = AnimationController(
      vsync: this,
      value: widget.initiallyExpanded ? 1 : 0,
      duration: _containerDuration,
      reverseDuration: const Duration(milliseconds: 600),
    );
    _contentController = AnimationController(
      vsync: this,
      value: 1,
      duration: _contentFadeDuration,
      reverseDuration: _contentFadeDuration,
    );
    _attachBackController();
  }

  @override
  void didUpdateWidget(covariant HomeProfileBottomSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    if (identical(oldWidget.controller?._onBack, _handleBack)) {
      oldWidget.controller?._onBack = null;
    }
    _attachBackController();
  }

  void _attachBackController() {
    widget.controller?._onBack = _handleBack;
  }

  @override
  void dispose() {
    if (identical(widget.controller?._onBack, _handleBack)) {
      widget.controller?._onBack = null;
    }
    _containerController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _changeProfileExtent({required bool expand}) async {
    if (_isTransitioning || _isExpanded == expand) return;
    setState(() => _isTransitioning = true);

    await _contentController.animateTo(
      0,
      duration: _contentFadeDuration,
      curve: Curves.easeInCubic,
    );
    if (!mounted) return;

    setState(() => _isExpanded = expand);
    if (expand) {
      await _containerController.forward(
        from: _containerController.value,
      );
    } else {
      await _containerController.reverse(
        from: _containerController.value,
      );
    }
    if (!mounted) return;

    await _contentController.animateTo(
      1,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    setState(() => _isTransitioning = false);
  }

  Future<void> _openHistoryPost(
    HomeProfileHistoryItem item,
    Rect? sourceRect,
  ) async {
    if (_isTransitioning) return;
    widget.onOpenPost(item, sourceRect);
  }

  void _handleBack() {
    if (_isTransitioning) return;
    if (_isExpanded) {
      _changeProfileExtent(expand: false);
      return;
    }
    widget.onBack();
  }

  void _showConnectFeedback() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Connections are not available yet.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height;
    final fixback = FixbackColors.of(context);

    return AnimatedBuilder(
      animation: _containerController,
      builder: (context, child) {
        final progress = Curves.easeInOutCubic.transform(
          _containerController.value,
        );
        final heightFactor = lerpDouble(0.42, 0.50, progress)!;

        return Material(
          key: const ValueKey('home-profile-sheet-surface'),
          color: theme.colorScheme.surface,
          elevation: 18,
          shadowColor: fixback.shadow.withValues(alpha: 0.24),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(24),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            height: height * heightFactor,
            width: double.infinity,
            child: child,
          ),
        );
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(
              left: FixbackSizes.space3,
              right: FixbackSizes.space2,
              top: FixbackSizes.space2,
              bottom: FixbackSizes.space2,
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragEnd: (details) {
                      final velocity = details.primaryVelocity ?? 0;
                      if (velocity > 360) {
                        _handleBack();
                      } else if (velocity < -360 && !_isExpanded) {
                        _changeProfileExtent(expand: true);
                      }
                    },
                    child: SizedBox(
                      height: 28,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: fixback.borderSubtle,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 36,
                  height: 36,
                  child: IconButton(
                    key: const ValueKey('home-profile-close'),
                    tooltip: 'Close profile',
                    padding: EdgeInsets.zero,
                    onPressed: _handleBack,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: _contentController,
                curve: Curves.easeOutCubic,
              ),
              child: SingleChildScrollView(
                key: const ValueKey('home-profile-content-scroll'),
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  0,
                  FixbackSizes.pagePadding,
                  FixbackSizes.space4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ProfileIdentityStrip(profile: widget.profile),
                    const SizedBox(height: FixbackSizes.space3),
                    _ProfileStatisticsStrip(
                      statistics: widget.profile.statistics,
                    ),
                    const SizedBox(height: FixbackSizes.space3),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 42,
                            child: FilledButton(
                              key: const ValueKey('home-profile-connect'),
                              onPressed: _showConnectFeedback,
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
                            height: 42,
                            child: OutlinedButton(
                              key: ValueKey<String>(
                                _isExpanded
                                    ? 'home-profile-collapse'
                                    : 'home-profile-see-profile',
                              ),
                              onPressed: _isTransitioning
                                  ? null
                                  : () => _changeProfileExtent(
                                      expand: !_isExpanded,
                                    ),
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
                              child: Text(
                                _isExpanded ? 'Show less' : 'See Profile',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_isExpanded) ...[
                      const SizedBox(height: FixbackSizes.space4),
                      Divider(color: fixback.borderSubtle, height: 1),
                      const SizedBox(height: FixbackSizes.space3),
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
                            widget.profile.postHistory.length.toString(),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: fixback.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: FixbackSizes.space2),
                      if (widget.profile.postHistory.isEmpty)
                        _EmptyProfileHistory()
                      else
                        for (final item in widget.profile.postHistory) ...[
                          _HomeProfileHistoryPostCard(
                            item: item,
                            onTap: (sourceRect) =>
                                _openHistoryPost(item, sourceRect),
                          ),
                          const SizedBox(height: FixbackSizes.space2),
                        ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileIdentityStrip extends StatelessWidget {
  const _ProfileIdentityStrip({required this.profile});

  final HomeProfilePreviewData profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Row(
      children: [
        AppUserAvatar(
          size: 48,
          backgroundColor: fixback.surfaceContainer,
          child: Text(
            profile.initials,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: FixbackSizes.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profile.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                profile.locationLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fixback.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: FixbackSizes.space2),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space2,
            vertical: FixbackSizes.space2,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
          ),
          child: Text(
            profile.levelLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileStatisticsStrip extends StatelessWidget {
  const _ProfileStatisticsStrip({required this.statistics});

  final ProfileStatistics statistics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final metrics = <_ProfileMetricData>[
      _ProfileMetricData(
        label: 'Posts',
        snapshot: statistics.posts,
        icon: Icons.article_outlined,
        color: theme.colorScheme.primary,
      ),
      _ProfileMetricData(
        label: 'Contrib.',
        snapshot: statistics.contributions,
        icon: Icons.volunteer_activism_outlined,
        color: fixback.success,
      ),
      _ProfileMetricData(
        label: 'Connections',
        snapshot: statistics.connections,
        icon: Icons.groups_rounded,
        color: theme.colorScheme.secondary,
      ),
      _ProfileMetricData(
        label: 'Impact',
        snapshot: statistics.impact,
        icon: Icons.insights_rounded,
        color: fixback.warning,
      ),
    ];

    return Row(
      children: [
        for (var index = 0; index < metrics.length; index++) ...[
          if (index > 0) const SizedBox(width: FixbackSizes.space1),
          Expanded(
            child: _ProfileMetricCard(data: metrics[index]),
          ),
        ],
      ],
    );
  }
}

class _ProfileMetricData {
  const _ProfileMetricData({
    required this.label,
    required this.snapshot,
    required this.icon,
    required this.color,
  });

  final String label;
  final ProfileStatisticSnapshot snapshot;
  final IconData icon;
  final Color color;
}

class _ProfileMetricCard extends StatelessWidget {
  const _ProfileMetricCard({required this.data});

  final _ProfileMetricData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final trendColor = switch (data.snapshot.trend) {
      ProfileStatisticTrend.up => fixback.success,
      ProfileStatisticTrend.down => fixback.warning,
      ProfileStatisticTrend.neutral => fixback.textSecondary,
      ProfileStatisticTrend.newActivity => theme.colorScheme.primary,
      ProfileStatisticTrend.unavailable => fixback.textSecondary,
    };
    final trendIcon = switch (data.snapshot.trend) {
      ProfileStatisticTrend.up => Icons.trending_up_rounded,
      ProfileStatisticTrend.down => Icons.trending_down_rounded,
      ProfileStatisticTrend.neutral => Icons.trending_flat_rounded,
      ProfileStatisticTrend.newActivity => Icons.fiber_new_rounded,
      ProfileStatisticTrend.unavailable => Icons.remove_rounded,
    };

    return Container(
      key: ValueKey<String>('home-profile-stat-${data.label.toLowerCase()}'),
      height: 88,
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
                  color: data.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
                ),
                child: Icon(data.icon, size: 14, color: data.color),
              ),
              const Spacer(),
              Icon(trendIcon, size: 10, color: trendColor),
              Flexible(
                child: Text(
                  data.snapshot.indicatorLabel,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: trendColor,
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            data.snapshot.totalCount?.toString() ?? '—',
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

class _HomeProfileHistoryPostCard extends StatefulWidget {
  const _HomeProfileHistoryPostCard({
    required this.item,
    required this.onTap,
  });

  final HomeProfileHistoryItem item;
  final ValueChanged<Rect?> onTap;

  @override
  State<_HomeProfileHistoryPostCard> createState() =>
      _HomeProfileHistoryPostCardState();
}

class _HomeProfileHistoryPostCardState
    extends State<_HomeProfileHistoryPostCard> {
  bool _isLeaving = false;

  Future<void> _handleTap() async {
    if (_isLeaving) return;
    final renderObject = context.findRenderObject();
    final sourceRect = renderObject is RenderBox && renderObject.hasSize
        ? renderObject.localToGlobal(Offset.zero) & renderObject.size
        : null;
    setState(() => _isLeaving = true);
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (mounted) widget.onTap(sourceRect);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final post = widget.item.profilePost;

    return ContainerTransformSurface(
      tag: widget.item.detailPost.transitionTag,
      expanded: false,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey<String>(
            'home-profile-history-${widget.item.detailPost.transitionTag}',
          ),
          onTap: _handleTap,
          borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
          child: AnimatedOpacity(
            opacity: _isLeaving ? 0 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInCubic,
            child: Padding(
              padding: const EdgeInsets.all(FixbackSizes.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          post.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (post.statusLabel != null &&
                          post.statusLabel!.isNotEmpty)
                        Text(
                          post.statusLabel!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: fixback.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  if (post.description.isNotEmpty) ...[
                    const SizedBox(height: FixbackSizes.space1),
                    Text(
                      post.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fixback.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                  const SizedBox(height: FixbackSizes.space2),
                  Wrap(
                    spacing: FixbackSizes.space3,
                    runSpacing: FixbackSizes.space1,
                    children: [
                      if (post.locationLabel != null &&
                          post.locationLabel!.isNotEmpty)
                        _HistoryMetadata(
                          icon: Icons.location_on_outlined,
                          label: post.locationLabel!,
                        ),
                      _HistoryMetadata(
                        icon: Icons.schedule_outlined,
                        label: post.dateLabel,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryMetadata extends StatelessWidget {
  const _HistoryMetadata({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: fixback.textSecondary),
        const SizedBox(width: FixbackSizes.space1),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: fixback.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _EmptyProfileHistory extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: FixbackSizes.space4,
      ),
      child: Center(
        child: Text(
          'No posts yet',
          style: theme.textTheme.bodySmall?.copyWith(
            color: fixback.textSecondary,
          ),
        ),
      ),
    );
  }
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
            flightShuttleBuilder: _buildContainerFlight,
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

Widget _buildContainerFlight(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final opening = flightDirection == HeroFlightDirection.push;
  final startRadius = opening ? FixbackSizes.cardRadius : 0.0;
  final endRadius = opening ? 0.0 : FixbackSizes.cardRadius;
  final fixback = FixbackColors.of(flightContext);
  final surface = Theme.of(flightContext).colorScheme.surface;

  return AnimatedBuilder(
    animation: animation,
    builder: (context, child) {
      final progress = Curves.easeInOutCubic.transform(animation.value);
      final radius = lerpDouble(startRadius, endRadius, progress)!;
      final borderWidth = lerpDouble(
        opening ? 1 : 0,
        opening ? 0 : 1,
        progress,
      )!;
      final elevation = lerpDouble(
        opening ? 2 : 0,
        opening ? 0 : 2,
        progress,
      )!;

      return Material(
        color: surface,
        elevation: elevation,
        shadowColor: fixback.shadow.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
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
