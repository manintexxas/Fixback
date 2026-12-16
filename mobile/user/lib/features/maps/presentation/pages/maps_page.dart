import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre/maplibre.dart';
import 'package:maplibre_geolocator/maplibre_geolocator.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';
import 'package:user/features/maps/presentation/data/map_issue_cluster_previews.dart';
import 'package:user/features/maps/presentation/models/map_issue_cluster.dart';

/// Maps shows one marker per issue cycle. All issue data is local preview data
/// until the map/report backend is connected.
class MapsPage extends StatefulWidget {
  const MapsPage({super.key});

  @override
  State<MapsPage> createState() => _MapsPageState();
}

class _MapsPageState extends State<MapsPage> {
  static const _lightStyleUrl =
      'https://tiles.openfreemap.org/styles/liberty';
  static const _darkStyleUrl =
      'https://tiles.openfreemap.org/styles/dark';
  static const Geographic _initialCenter = Geographic(
    lon: 106.86,
    lat: -6.17,
  );

  final _locationPermissionService = LocationPermissionService();
  final _searchController = TextEditingController();

  late final List<MapIssueCluster> _clusters;
  Stream<UserLocation>? _locations;
  UserLocationTracking _tracking = UserLocationTracking.none;
  MapIssueCluster? _selectedCluster;
  bool _isRequestingLiveGps = false;
  MapIssueFilter _activeFilter = MapIssueFilter.all;

  bool get _isLiveGpsActive => _locations != null;

  List<MapIssueCluster> get _visibleClusters => _clusters
      .where((cluster) {
        final lifecycle = cluster.effectiveLifecycle;
        return switch (_activeFilter) {
          MapIssueFilter.all => true,
          MapIssueFilter.cycle => lifecycle == MapIssueLifecycle.cycle,
          MapIssueFilter.confirmed =>
            lifecycle == MapIssueLifecycle.confirmed,
          MapIssueFilter.fix =>
            lifecycle == MapIssueLifecycle.fixed ||
                (lifecycle == MapIssueLifecycle.archived &&
                    cluster.effectiveArchiveReason ==
                        MapIssueArchiveReason.fixed),
        };
      })
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _clusters = List<MapIssueCluster>.of(mapIssueClusterPreviews);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _toggleLiveGps() async {
    if (_isRequestingLiveGps) return;

    if (_isLiveGpsActive) {
      setState(() {
        _locations = null;
        _tracking = UserLocationTracking.none;
      });
      return;
    }

    setState(() => _isRequestingLiveGps = true);
    try {
      final access =
          await _locationPermissionService.requestForegroundAccess();
      if (access != ForegroundLocationAccess.available) {
        if (mounted) await showLocationAccessGuidance(context, access);
        return;
      }

      await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 12),
        ),
      );
      if (!mounted) return;

      final stream = geolocatorUserLocations(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).handleError((Object error) {
        if (!mounted) return;
        setState(() {
          _locations = null;
          _tracking = UserLocationTracking.none;
        });
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Live GPS is unavailable. Check your location settings and '
              'enable it again when location is available.',
            ),
          ),
        );
      });

      setState(() {
        _locations = stream;
        _tracking = UserLocationTracking.position;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locations = null;
        _tracking = UserLocationTracking.none;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Live GPS is unavailable right now. Check your location settings '
            'and try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isRequestingLiveGps = false);
    }
  }

  void _focusLiveLocation() {
    if (!_isLiveGpsActive) return;
    setState(() => _tracking = UserLocationTracking.position);
  }

  void _showSearchUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Place search is not connected yet.')),
    );
  }

  void _changeMapFilter(MapIssueFilter filter) {
    if (_activeFilter == filter) return;
    setState(() {
      _activeFilter = filter;
      _selectedCluster = null;
    });
  }

  void _showProofUploadUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Proof upload is not connected yet. Only validated evidence can add 10 points.',
        ),
      ),
    );
  }

  void _showAddPostUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Post creation is not connected to Maps yet.'),
      ),
    );
  }

  void _selectCluster(MapIssueCluster cluster) {
    setState(() => _selectedCluster = cluster);
  }

  void _recordResolutionConfirmation(MapIssueCluster cluster) {
    final index = _clusters.indexWhere((item) => item.id == cluster.id);
    if (index < 0) return;

    final updated = _clusters[index].recordCurrentUserConfirmation();
    if (identical(updated, _clusters[index])) return;

    setState(() {
      _clusters[index] = updated;
      _selectedCluster = updated;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Preview: confirmation added · ${updated.resolutionScore}/20',
        ),
      ),
    );
  }

  void _openPostDetail(HomePreviewPostData post) {
    openHomePreviewPostDetail(context, post);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final styleUrl =
        theme.brightness == Brightness.dark ? _darkStyleUrl : _lightStyleUrl;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final attributionBottom =
        (_selectedCluster == null ? 104.0 : 350.0) + bottomInset;

    return ColoredBox(
      color: fixback.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MapLibreMap(
            options: MapOptions(
              style: MapStyle.url(styleUrl),
              initCamera: CameraUpdate.position(
                center: _initialCenter,
                zoom: 11,
              ),
            ),
            children: [
              if (_locations != null)
                UserLocationLayer(
                  locations: _locations!,
                  tracking: _tracking,
                  trackingZoom: 15,
                  onTrackingChanged: (tracking) {
                    if (mounted) setState(() => _tracking = tracking);
                  },
                ),
              WidgetLayer(
                allowInteraction: true,
                markers: [
                  for (final cluster in _visibleClusters)
                    Marker(
                      point: Geographic(
                        lon: cluster.longitude,
                        lat: cluster.latitude,
                      ),
                      size: const Size.square(56),
                      alignment: Alignment.center,
                      child: _IssueClusterMarker(
                        cluster: cluster,
                        isSelected: _selectedCluster?.id == cluster.id,
                        onTap: () => _selectCluster(cluster),
                      ),
                    ),
                ],
              ),
              SourceAttribution(
                alignment: Alignment.bottomRight,
                padding: EdgeInsets.only(
                  right: FixbackSizes.space3,
                  bottom: attributionBottom,
                ),
                showMapLibre: false,
              ),
            ],
          ),
          Positioned(
            top: FixbackSizes.space3,
            left: FixbackSizes.pagePadding,
            right: FixbackSizes.pagePadding,
            child: Row(
              children: [
                Expanded(
                  child: Material(
                    color: theme.colorScheme.surface,
                    elevation: 2,
                    shadowColor: fixback.shadow.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusLarge,
                    ),
                    child: SizedBox(
                      height: 48,
                      child: TextField(
                        controller: _searchController,
                        readOnly: true,
                        onTap: _showSearchUnavailable,
                        decoration: const InputDecoration(
                          hintText: 'Search',
                          prefixIcon: Icon(Icons.search_rounded),
                          prefixIconConstraints: BoxConstraints(
                            minWidth: 44,
                            minHeight: 48,
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: FixbackSizes.space2),
                _MapLayersButton(
                  selectedFilter: _activeFilter,
                  onSelected: _changeMapFilter,
                ),
                const SizedBox(width: FixbackSizes.space2),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _LiveGpsButton(
                      isActive: _isLiveGpsActive,
                      isLoading: _isRequestingLiveGps,
                      onPressed: _toggleLiveGps,
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        return SizeTransition(
                          sizeFactor: animation,
                          axisAlignment: -1,
                          child: FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                        );
                      },
                      child: _isLiveGpsActive
                          ? Padding(
                              key: const ValueKey('maps-focus-control-visible'),
                              padding: const EdgeInsets.only(
                                top: FixbackSizes.space2,
                              ),
                              child: _FocusGpsButton(
                                isFollowing:
                                    _tracking != UserLocationTracking.none,
                                onPressed: _focusLiveLocation,
                              ),
                            )
                          : const SizedBox(
                              key: ValueKey('maps-focus-control-hidden'),
                              width: FixbackSizes.minimumTouchTarget,
                              height: 0,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_selectedCluster case final selectedCluster?)
            Positioned(
              left: FixbackSizes.space3,
              right: FixbackSizes.space3,
              bottom: FixbackSizes.space8 +
                  FixbackSizes.space5 +
                  FixbackSizes.space4 +
                  bottomInset,
              child: _IssueClusterSheet(
                key: ValueKey<String>(
                  'maps-issue-cluster-sheet-${selectedCluster.id}',
                ),
                cluster: selectedCluster,
                onClose: () => setState(() => _selectedCluster = null),
                onConfirm: () => _recordResolutionConfirmation(selectedCluster),
                onUploadProof: _showProofUploadUnavailable,
                onAddPost: _showAddPostUnavailable,
                onOpenPost: _openPostDetail,
              ),
            ),
        ],
      ),
    );
  }
}

class _MapLayersButton extends StatelessWidget {
  const _MapLayersButton({
    required this.selectedFilter,
    required this.onSelected,
  });

  final MapIssueFilter selectedFilter;
  final ValueChanged<MapIssueFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final radius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return PopupMenuButton<MapIssueFilter>(
      tooltip: 'Map layers',
      initialValue: selectedFilter,
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final filter in MapIssueFilter.values)
          PopupMenuItem<MapIssueFilter>(
            value: filter,
            height: 44,
            child: Row(
              children: [
                Icon(
                  switch (filter) {
                    MapIssueFilter.all => Icons.layers_outlined,
                    MapIssueFilter.cycle => Icons.loop_rounded,
                    MapIssueFilter.confirmed => Icons.verified_outlined,
                    MapIssueFilter.fix => Icons.check_circle_outline_rounded,
                  },
                  size: FixbackSizes.iconMedium,
                ),
                const SizedBox(width: FixbackSizes.space3),
                Expanded(
                  child: Text(
                    switch (filter) {
                      MapIssueFilter.all => 'All',
                      MapIssueFilter.cycle => 'Cycle',
                      MapIssueFilter.confirmed => 'Confirmed',
                      MapIssueFilter.fix => 'Fix',
                    },
                  ),
                ),
                if (filter == selectedFilter)
                  Icon(
                    Icons.check_rounded,
                    size: FixbackSizes.iconSmall,
                    color: theme.colorScheme.primary,
                  ),
              ],
            ),
          ),
      ],
      child: Material(
        color: theme.colorScheme.surface,
        elevation: 2,
        shadowColor: fixback.shadow.withValues(alpha: 0.18),
        borderRadius: radius,
        child: SizedBox(
          width: FixbackSizes.minimumTouchTarget,
          height: FixbackSizes.minimumTouchTarget,
          child: Icon(
            Icons.layers_outlined,
            size: FixbackSizes.iconLarge,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _LiveGpsButton extends StatelessWidget {
  const _LiveGpsButton({
    required this.isActive,
    required this.isLoading,
    required this.onPressed,
  });

  final bool isActive;
  final bool isLoading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final radius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return Tooltip(
      message: isActive ? 'Turn off Live GPS' : 'Enable Live GPS',
      child: Material(
        color: isActive
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surface,
        elevation: 2,
        shadowColor: fixback.shadow.withValues(alpha: 0.18),
        borderRadius: radius,
        child: InkWell(
          onTap: isLoading ? null : onPressed,
          borderRadius: radius,
          child: SizedBox(
            width: FixbackSizes.minimumTouchTarget,
            height: FixbackSizes.minimumTouchTarget,
            child: Center(
              child: isLoading
                  ? SizedBox(
                      width: FixbackSizes.iconMedium,
                      height: FixbackSizes.iconMedium,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.colorScheme.primary,
                      ),
                    )
                  : Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          Icons.my_location_outlined,
                          size: FixbackSizes.iconLarge,
                          color: isActive
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        if (isActive)
                          Positioned(
                            right: -3,
                            top: -2,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: fixback.success,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: theme.colorScheme.surface,
                                  width: 1.2,
                                ),
                              ),
                            ),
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

class _FocusGpsButton extends StatelessWidget {
  const _FocusGpsButton({
    required this.isFollowing,
    required this.onPressed,
  });

  final bool isFollowing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final radius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return Tooltip(
      message: 'Focus on my location',
      child: Material(
        color: isFollowing
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surface,
        elevation: 2,
        shadowColor: fixback.shadow.withValues(alpha: 0.18),
        borderRadius: radius,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: SizedBox(
            width: FixbackSizes.minimumTouchTarget,
            height: FixbackSizes.minimumTouchTarget,
            child: Icon(
              Icons.center_focus_strong_rounded,
              size: FixbackSizes.iconLarge,
              color: isFollowing
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _IssueClusterMarker extends StatelessWidget {
  const _IssueClusterMarker({
    required this.cluster,
    required this.isSelected,
    required this.onTap,
  });

  final MapIssueCluster cluster;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final lifecycle = cluster.effectiveLifecycle;

    final freshnessSaturation = switch (cluster.freshness) {
      MapIssueFreshness.bright => 1.0,
      MapIssueFreshness.normal => 0.62,
      MapIssueFreshness.dim => 0.24,
    };
    final isFixed = lifecycle == MapIssueLifecycle.fixed ||
        (lifecycle == MapIssueLifecycle.archived &&
            cluster.effectiveArchiveReason == MapIssueArchiveReason.fixed);
    final isConfirmed = lifecycle == MapIssueLifecycle.confirmed;
    final statusBorder = isFixed
        ? fixback.success
        : isConfirmed
            ? const Color(0xFFD39A3A)
            : fixback.borderSubtle;
    final iconColor = HSLColor.fromColor(cluster.categoryColor)
        .withSaturation(
          HSLColor.fromColor(cluster.categoryColor).saturation *
              freshnessSaturation,
        )
        .toColor();
    final borderRadius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return Tooltip(
      message: cluster.title,
      child: SizedBox(
        width: 50,
        height: 50,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 3,
              top: 3,
              child: Material(
                color: theme.colorScheme.surface,
                elevation: isSelected ? 7 : 3,
                shadowColor: fixback.shadow.withValues(alpha: 0.22),
                shape: RoundedRectangleBorder(
                  borderRadius: borderRadius,
                  side: BorderSide(
                    color: statusBorder,
                    width: isFixed || isConfirmed ? 2 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey<String>('maps-issue-marker-${cluster.id}'),
                  onTap: onTap,
                  borderRadius: borderRadius,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      cluster.categoryIcon,
                      size: 22,
                      color: iconColor,
                    ),
                  ),
                ),
              ),
            ),
            if (isFixed)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: fixback.success,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: theme.colorScheme.surface,
                      width: 1.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    size: 12,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IssueClusterSheet extends StatelessWidget {
  const _IssueClusterSheet({
    super.key,
    required this.cluster,
    required this.onClose,
    required this.onConfirm,
    required this.onUploadProof,
    required this.onAddPost,
    required this.onOpenPost,
  });

  final MapIssueCluster cluster;
  final VoidCallback onClose;
  final VoidCallback onConfirm;
  final VoidCallback onUploadProof;
  final VoidCallback onAddPost;
  final ValueChanged<HomePreviewPostData> onOpenPost;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Material(
      color: theme.colorScheme.surface,
      elevation: 5,
      shadowColor: fixback.shadow.withValues(alpha: 0.24),
      borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 330),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            FixbackSizes.space3,
            FixbackSizes.space2,
            FixbackSizes.space3,
            FixbackSizes.space2,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cluster.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  AppIconActionButton(
                    key: const ValueKey('maps-issue-sheet-close'),
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    semanticLabel: 'Close issue details',
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space1),
              Row(
                children: [
                  Icon(
                    cluster.categoryIcon,
                    size: FixbackSizes.iconSmall,
                    color: cluster.categoryColor,
                  ),
                  const SizedBox(width: FixbackSizes.space1),
                  Expanded(
                    child: Text(
                      cluster.categoryLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.update_rounded,
                    size: FixbackSizes.iconSmall,
                    color: fixback.textSecondary,
                  ),
                  const SizedBox(width: FixbackSizes.space1),
                  Text(
                    '${_formatIssueAge(cluster.lastObservedAge)} ago',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space3),
              _IssueProgressIndicator(cluster: cluster),
              const SizedBox(height: FixbackSizes.space2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _IssueActionButton(
                    icon: Icons.check_rounded,
                    tooltip: 'Confirm · +1',
                    enabled: cluster.canCurrentUserConfirm,
                    onPressed: onConfirm,
                  ),
                  const SizedBox(width: FixbackSizes.space3),
                  _IssueActionButton(
                    icon: Icons.add_a_photo_outlined,
                    tooltip: 'Upload repair proof · +10 when validated',
                    enabled: cluster.canCurrentUserUploadProof,
                    onPressed: onUploadProof,
                  ),
                  const SizedBox(width: FixbackSizes.space3),
                  _IssueActionButton(
                    icon: Icons.add_rounded,
                    tooltip: 'Add post',
                    onPressed: onAddPost,
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space1),
              ExpansionTile(
                key: PageStorageKey<String>(
                  'maps-related-posts-${cluster.id}',
                ),
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                title: Text(
                  '${cluster.relatedPosts.length} related posts',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                children: [
                  for (final post in cluster.relatedPosts)
                    _RelatedIssuePostRow(
                      post: post,
                      onTap: () => onOpenPost(post),
                    ),
                ],
              ),
              Align(
                alignment: Alignment.center,
                child: Text(
                  'Preview only · Not saved to the server',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fixback.textSecondary,
                    fontSize: 9,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IssueActionButton extends StatelessWidget {
  const _IssueActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.enabled = true,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: tooltip,
      onPressed: enabled ? onPressed : null,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(44),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        ),
      ),
    );
  }
}

class _RelatedIssuePostRow extends StatelessWidget {
  const _RelatedIssuePostRow({
    required this.post,
    required this.onTap,
  });

  final HomePreviewPostData post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return InkWell(
      key: ValueKey<String>('maps-related-post-${post.username}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: FixbackSizes.space1),
        child: Row(
          children: [
            AppUserAvatar(
              size: 30,
              backgroundColor: fixback.surfaceContainer,
              child: Text(
                post.authorInitials,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: FixbackSizes.space2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    post.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    post.title,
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
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 12,
              color: fixback.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _IssueProgressIndicator extends StatelessWidget {
  const _IssueProgressIndicator({required this.cluster});

  final MapIssueCluster cluster;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final stage = cluster.confirmationStage;
    final color = switch (stage) {
      MapIssueConfirmationStage.initialConfirmation =>
        theme.colorScheme.primary,
      MapIssueConfirmationStage.independentVerification =>
        const Color(0xFFD39A3A),
      MapIssueConfirmationStage.completed => fixback.success,
    };
    final label = switch (stage) {
      MapIssueConfirmationStage.initialConfirmation =>
        'Initial confirmation',
      MapIssueConfirmationStage.independentVerification =>
        'Independent verification',
      MapIssueConfirmationStage.completed => 'Fix confirmed',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${cluster.resolutionScore}/20',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: FixbackSizes.space1),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: cluster.resolutionScore /
                MapIssueCluster.maximumResolutionScore,
            minHeight: 5,
            backgroundColor: fixback.borderSubtle,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

String _formatIssueAge(Duration age) {
  if (age.inMinutes < 60) {
    return '${age.inMinutes}m';
  }
  if (age.inHours < 24) {
    return '${age.inHours}h';
  }
  return '${age.inDays}d';
}
