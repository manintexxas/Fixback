import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre/maplibre.dart';
import 'package:maplibre_geolocator/maplibre_geolocator.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/maps/presentation/data/map_issue_cluster_previews.dart';
import 'package:user/features/maps/presentation/models/map_issue_cluster.dart';
import 'package:user/features/maps/presentation/pages/maps_related_posts_page.dart';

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

  late final List<MapIssueCluster> _clusters;
  Stream<UserLocation>? _locations;
  UserLocationTracking _tracking = UserLocationTracking.none;
  MapIssueCluster? _selectedCluster;
  bool _isRequestingLiveGps = false;
  MapIssueFilter _activeFilter = MapIssueFilter.all;

  bool get _isLiveGpsActive => _locations != null;

  List<MapIssueCluster> get _visibleClusters => _clusters
      .where((cluster) => _activeFilter.includes(cluster))
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _clusters = List<MapIssueCluster>.of(mapIssueClusterPreviews);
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

  void _advanceMapFilter() {
    setState(() {
      _activeFilter = _activeFilter.next;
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

  void _openRelatedPosts(MapIssueCluster cluster) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MapRelatedPostsPage(posts: cluster.relatedPosts),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final styleUrl =
        theme.brightness == Brightness.dark ? _darkStyleUrl : _lightStyleUrl;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final attributionBottom =
        (_selectedCluster == null ? 104.0 : 270.0) + bottomInset;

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
                    child: InkWell(
                      key: const ValueKey('maps-place-search'),
                      onTap: _showSearchUnavailable,
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusLarge,
                      ),
                      child: SizedBox(
                        height: 48,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: FixbackSizes.space3,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                size: FixbackSizes.iconMedium,
                                color: fixback.textSecondary,
                              ),
                              const SizedBox(width: FixbackSizes.space2),
                              Text(
                                'Search',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: fixback.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: FixbackSizes.space2),
                _MapLayersButton(
                  selectedFilter: _activeFilter,
                  onPressed: _advanceMapFilter,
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
                          alignment: Alignment.topCenter,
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
              left: FixbackSizes.pagePadding,
              right: FixbackSizes.pagePadding,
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
                onOpenRelatedPosts: () => _openRelatedPosts(selectedCluster),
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
    required this.onPressed,
  });

  final MapIssueFilter selectedFilter;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final color = switch (selectedFilter) {
      MapIssueFilter.all => theme.colorScheme.onSurfaceVariant,
      MapIssueFilter.cycle => theme.colorScheme.primary,
      MapIssueFilter.confirmed => fixback.warning,
      MapIssueFilter.fix => fixback.success,
      MapIssueFilter.archive => fixback.textSecondary,
    };
    final label = switch (selectedFilter) {
      MapIssueFilter.all => 'All',
      MapIssueFilter.cycle => 'Cycle',
      MapIssueFilter.confirmed => 'Confirmed',
      MapIssueFilter.fix => 'Fix',
      MapIssueFilter.archive => 'Archive',
    };
    final radius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return Tooltip(
      message: '$label · tap to change filter',
      child: Material(
        color: selectedFilter == MapIssueFilter.all
            ? theme.colorScheme.surface
            : selectedFilter == MapIssueFilter.archive
                ? fixback.surfaceContainer
                : color.withValues(alpha: 0.12),
        elevation: 2,
        shadowColor: fixback.shadow.withValues(alpha: 0.18),
        borderRadius: radius,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: SizedBox(
            key: const ValueKey('maps-layer-cycle-filter'),
            width: FixbackSizes.minimumTouchTarget,
            height: FixbackSizes.minimumTouchTarget,
            child: Icon(
              Icons.layers_outlined,
              size: FixbackSizes.iconLarge,
              color: color,
            ),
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
    final categoryColor = cluster.categoryColorRole.resolve(
      theme.colorScheme,
      fixback,
    );
    final statusBorder = isFixed
        ? fixback.success
        : isConfirmed
            ? fixback.warning
            : fixback.borderSubtle;
    final iconColor = HSLColor.fromColor(categoryColor)
        .withSaturation(
          HSLColor.fromColor(categoryColor).saturation *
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
                  child: Icon(
                    Icons.check_rounded,
                    size: 12,
                    color: theme.colorScheme.surface,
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
    required this.onOpenRelatedPosts,
  });

  final MapIssueCluster cluster;
  final VoidCallback onClose;
  final VoidCallback onConfirm;
  final VoidCallback onUploadProof;
  final VoidCallback onOpenRelatedPosts;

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
                    color: cluster.categoryColorRole.resolve(
                      theme.colorScheme,
                      fixback,
                    ),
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
              if (cluster.isArchived)
                _ArchivedIssueStatus(cluster: cluster)
              else
                _IssueProgressIndicator(cluster: cluster),
              const SizedBox(height: FixbackSizes.space2),
              Row(
                children: [
                  if (!cluster.isArchived &&
                      cluster.effectiveLifecycle != MapIssueLifecycle.fixed) ...[
                    _IssueActionButton(
                      icon: Icons.check_rounded,
                      tooltip: 'Confirm · +1',
                      enabled: cluster.canCurrentUserConfirm,
                      onPressed: onConfirm,
                    ),
                    const SizedBox(width: FixbackSizes.space2),
                    _IssueActionButton(
                      icon: Icons.add_a_photo_outlined,
                      tooltip: 'Repair proof · +10 when validated',
                      enabled: cluster.canCurrentUserUploadProof,
                      onPressed: onUploadProof,
                    ),
                    const SizedBox(width: FixbackSizes.space2),
                  ],
                  Expanded(
                    child: _RelatedPostsCountButton(
                      count: cluster.relatedPosts.length,
                      onPressed: onOpenRelatedPosts,
                    ),
                  ),
                ],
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

class _RelatedPostsCountButton extends StatelessWidget {
  const _RelatedPostsCountButton({
    required this.count,
    required this.onPressed,
  });

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final radius = BorderRadius.circular(FixbackSizes.radiusMedium);

    return Tooltip(
      message: 'See related posts',
      child: Material(
        color: fixback.surfaceContainer,
        borderRadius: radius,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(
              horizontal: FixbackSizes.space3,
            ),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: fixback.borderSubtle),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.article_outlined,
                  size: FixbackSizes.iconMedium,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: FixbackSizes.space2),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space2,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusSmall,
                    ),
                  ),
                  child: Text(
                    count.toString(),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: FixbackSizes.space2),
                Expanded(
                  child: Text(
                    'See related posts',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: FixbackSizes.iconSmall,
                  color: fixback.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ArchivedIssueStatus extends StatelessWidget {
  const _ArchivedIssueStatus({required this.cluster});

  final MapIssueCluster cluster;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final isFixed =
        cluster.effectiveArchiveReason == MapIssueArchiveReason.fixed;
    final color = isFixed ? fixback.success : fixback.textSecondary;
    final label = isFixed ? 'Fixed' : 'Expired';
    final icon = isFixed
        ? Icons.check_circle_rounded
        : Icons.event_busy_outlined;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackSizes.space3,
          vertical: FixbackSizes.space2,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: FixbackSizes.iconSmall, color: color),
            const SizedBox(width: FixbackSizes.space2),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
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
        fixback.warning,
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
