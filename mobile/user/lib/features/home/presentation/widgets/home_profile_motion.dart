import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/profile/presentation/widgets/profile_statistics_row.dart';
import 'package:user/features/profile/presentation/widgets/profile_identity_header.dart';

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
    ),
  );
}

class HomeProfileModalRoute<T> extends PageRouteBuilder<T> {
  HomeProfileModalRoute({
    required HomeProfilePreviewData profile,
    required VoidCallback onBack,
    this.initiallyExpanded = false,
    super.settings,
  }) : super(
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
    super.settings,
  }) : super(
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
  });

  final HomeProfilePreviewData profile;
  final bool initiallyExpanded;
  final VoidCallback onBack;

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
    this.controller,
    this.onConnectionAction,
    super.key,
  });

  final HomeProfilePreviewData profile;
  final bool initiallyExpanded;
  final VoidCallback onBack;
  final HomeProfileSheetController? controller;
  final Future<void> Function(String username, bool connect)? onConnectionAction;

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
  double? _headerPointerStartY;
  bool _didHandleHeaderPointerDrag = false;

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
    oldWidget.controller?._onBack = null;
    _attachBackController();
  }

  void _attachBackController() {
    widget.controller?._onBack = _handleBack;
  }

  @override
  void dispose() {
    widget.controller?._onBack = null;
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

  void _handleHeaderPointerDown(PointerDownEvent event) {
    _headerPointerStartY = event.position.dy;
    _didHandleHeaderPointerDrag = false;
  }

  void _handleHeaderPointerMove(PointerMoveEvent event) {
    final startY = _headerPointerStartY;
    if (startY == null ||
        _isTransitioning ||
        _didHandleHeaderPointerDrag) {
      return;
    }

    final verticalDistance = event.position.dy - startY;
    if (_isExpanded && verticalDistance > 24) {
      _didHandleHeaderPointerDrag = true;
      _changeProfileExtent(expand: false);
    } else if (!_isExpanded && verticalDistance < -24) {
      _didHandleHeaderPointerDrag = true;
      _changeProfileExtent(expand: true);
    }
  }

  void _handleHeaderPointerEnd(PointerEvent event) {
    _headerPointerStartY = null;
    _didHandleHeaderPointerDrag = false;
  }

  void _handleBack() {
    if (_isTransitioning) return;
    if (_isExpanded) {
      _changeProfileExtent(expand: false);
      return;
    }
    widget.onBack();
  }

  Future<void> _performConnectionAction(bool connect) async {
    final callback = widget.onConnectionAction;
    if (callback == null) {
      _showConnectFeedback();
      return;
    }
    try {
      await callback(widget.profile.username, connect);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(connect ? 'Connection request sent.' : 'Connection request cancelled.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Connection could not be updated.')),
      );
    }
  }

  void _showConnectFeedback() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Connections are not available yet.'),
      ),
    );
  }

  void _showMessageFeedback() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Messaging is not available yet.'),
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
        final heightFactor = lerpDouble(0.45, 0.70, progress)!;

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
          Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _handleHeaderPointerDown,
            onPointerMove: _handleHeaderPointerMove,
            onPointerUp: _handleHeaderPointerEnd,
            onPointerCancel: _handleHeaderPointerEnd,
            child: Padding(
              padding: const EdgeInsets.only(
                left: FixbackSizes.space3,
                right: FixbackSizes.space2,
                top: FixbackSizes.space2,
                bottom: FixbackSizes.space2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      key: const ValueKey('home-profile-drag-handle'),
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
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: IconButton(
                      key: const ValueKey('home-profile-close'),
                      tooltip: 'Close profile',
                      padding: EdgeInsets.zero,
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ),
                ],
              ),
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
                    ProfileIdentityHeader(
                      avatar: AppUserAvatar(
                        size: 84,
                        backgroundColor: fixback.surfaceContainer,
                        child: Text(
                          widget.profile.initials,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      username: widget.profile.username,
                      locationLabel: widget.profile.locationLabel,
                      levelLabel: widget.profile.levelLabel,
                      isOwner: false,
                    ),
                    const SizedBox(height: FixbackSizes.space4),
                    ProfileStatisticsRow(
                      statistics: widget.profile.statistics,
                      compact: true,
                      listKey: const ValueKey('home-profile-statistics-list'),
                    ),
                    const SizedBox(height: FixbackSizes.space3),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 42,
                            child: FilledButton(
                              key: ValueKey<String>(
                                widget.profile.isOwner
                                    ? 'home-profile-owner'
                                    : widget.profile.isConnected
                                        ? 'home-profile-message'
                                        : 'home-profile-connect',
                              ),
                              onPressed: widget.profile.isOwner
                                  ? null
                                  : widget.profile.isConnected
                                      ? _showMessageFeedback
                                      : () => unawaited(_performConnectionAction(
                                            !widget.profile.isConnectionPending,
                                          )),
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
                              child: Text(
                                widget.profile.isOwner
                                    ? 'You'
                                    : widget.profile.isConnected
                                        ? 'Message'
                                        : widget.profile.isConnectionPending
                                            ? 'Requested'
                                            : 'Connect',
                              ),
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
                          _HomeProfileHistoryPostCard(item: item),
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

class _HomeProfileHistoryPostCard extends StatelessWidget {
  const _HomeProfileHistoryPostCard({required this.item});

  final HomeProfileHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final post = item.profilePost;

    return Container(
      key: ValueKey<String>('home-profile-history-${post.title}'),
      padding: const EdgeInsets.all(FixbackSizes.cardPadding),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        border: Border.all(color: fixback.borderSubtle),
      ),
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
              if (post.statusLabel != null && post.statusLabel!.isNotEmpty)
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
              if (post.locationLabel != null && post.locationLabel!.isNotEmpty)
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
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 210),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fixback.textSecondary,
            ),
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
