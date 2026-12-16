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
  bool _showHistory = false;

  bool get _isLiveGpsActive => _locations != null;

  List<MapIssueCluster> get _visibleClusters => _clusters
      .where((cluster) => cluster.isArchived == _showHistory)
      .toList(growable: false);

  int get _activeClusterCount =>
      _clusters.where((cluster) => !cluster.isArchived).length;

  int get _historyClusterCount =>
      _clusters.where((cluster) => cluster.isArchived).length;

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

  void _changeMapFilter(bool showHistory) {
    if (_showHistory == showHistory) return;
    setState(() {
      _showHistory = showHistory;
      _selectedCluster = null;
    });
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

    final isConfirmed =
        updated.effectiveLifecycle == MapIssueLifecycle.communityConfirmed;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isConfirmed
              ? 'Preview: community confirmed. This issue cycle is locked for 24 hours.'
              : 'Preview: confirmation recorded. Another user must confirm the repair.',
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
        (_selectedCluster == null ? 104.0 : 430.0) + bottomInset;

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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Material(
                        color: theme.colorScheme.surface,
                        elevation: 2,
                        shadowColor: fixback.shadow.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.radiusLarge,
                        ),
                        child: TextField(
                          controller: _searchController,
                          readOnly: true,
                          onTap: _showSearchUnavailable,
                          decoration: const InputDecoration(
                            hintText: 'Search places',
                            prefixIcon: Icon(Icons.search_rounded),
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                              vertical: FixbackSizes.space4,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: FixbackSizes.space2),
                      _MapCycleFilter(
                        showHistory: _showHistory,
                        activeCount: _activeClusterCount,
                        historyCount: _historyClusterCount,
                        onChanged: _changeMapFilter,
                      ),
                    ],
                  ),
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
                onConfirmFixed: () =>
                    _recordResolutionConfirmation(selectedCluster),
                onOpenPost: _openPostDetail,
              ),
            ),
        ],
      ),
    );
  }
}

class _MapCycleFilter extends StatelessWidget {
  const _MapCycleFilter({
    required this.showHistory,
    required this.activeCount,
    required this.historyCount,
    required this.onChanged,
  });

  final bool showHistory;
  final int activeCount;
  final int historyCount;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final radius = BorderRadius.circular(FixbackSizes.radiusMedium);

    return Container(
      key: const ValueKey('maps-cycle-filter'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: radius,
        border: Border.all(color: fixback.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: fixback.shadow.withValues(alpha: 0.10),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MapCycleFilterOption(
            key: const ValueKey('maps-active-filter'),
            label: 'ACTIVE',
            count: activeCount,
            selected: !showHistory,
            onTap: () => onChanged(false),
          ),
          _MapCycleFilterOption(
            key: const ValueKey('maps-history-filter'),
            label: 'HISTORY',
            count: historyCount,
            selected: showHistory,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

class _MapCycleFilterOption extends StatelessWidget {
  const _MapCycleFilterOption({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Expanded(
      child: Material(
        color: selected ? fixback.surfaceContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
          child: SizedBox(
            height: 30,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: selected
                          ? theme.colorScheme.onSurface
                          : fixback.textSecondary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.35,
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space1),
                  Text(
                    count.toString(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: selected
                          ? theme.colorScheme.primary
                          : fixback.textSecondary,
                      fontWeight: FontWeight.w800,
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

    final opacity = switch (lifecycle) {
      MapIssueLifecycle.communityConfirmed => 0.95,
      MapIssueLifecycle.archived => 0.30,
      MapIssueLifecycle.active ||
      MapIssueLifecycle.resolutionPending =>
        switch (cluster.freshness) {
          MapIssueFreshness.bright => 1.0,
          MapIssueFreshness.normal => 0.68,
          MapIssueFreshness.dim => 0.36,
        },
    };

    final markerColor = lifecycle == MapIssueLifecycle.communityConfirmed
        ? fixback.success
        : lifecycle == MapIssueLifecycle.archived
            ? fixback.textSecondary
            : cluster.categoryColor.withValues(alpha: opacity);
    final borderRadius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return Tooltip(
      message:
          '${cluster.title} · ${cluster.relatedPosts.length} related reports',
      child: SizedBox(
        width: 54,
        height: 54,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 5,
              top: 5,
              child: Material(
                color: theme.colorScheme.surface,
                elevation: isSelected ? 7 : 3,
                shadowColor: fixback.shadow.withValues(alpha: 0.22),
                shape: RoundedRectangleBorder(
                  borderRadius: borderRadius,
                  side: BorderSide(
                    color: isSelected
                        ? theme.colorScheme.primary
                        : markerColor,
                    width: isSelected ? 2.4 : 1.6,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey<String>(
                    'maps-issue-marker-${cluster.id}',
                  ),
                  onTap: onTap,
                  borderRadius: borderRadius,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      lifecycle == MapIssueLifecycle.archived
                          ? Icons.inventory_2_outlined
                          : cluster.categoryIcon,
                      size: 22,
                      color: markerColor,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: Container(
                constraints: const BoxConstraints(
                  minWidth: 19,
                  minHeight: 19,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: markerColor,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: theme.colorScheme.surface,
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  cluster.relatedPosts.length.toString(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            if (lifecycle == MapIssueLifecycle.communityConfirmed)
              Positioned(
                left: 0,
                top: 0,
                child: Container(
                  width: 18,
                  height: 18,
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
    required this.onConfirmFixed,
    required this.onOpenPost,
  });

  final MapIssueCluster cluster;
  final VoidCallback onClose;
  final VoidCallback onConfirmFixed;
  final ValueChanged<HomePreviewPostData> onOpenPost;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final lifecycle = cluster.effectiveLifecycle;

    return Material(
      color: theme.colorScheme.surface,
      elevation: 5,
      shadowColor: fixback.shadow.withValues(alpha: 0.24),
      borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 366),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(FixbackSizes.space3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'ISSUE CYCLE',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  _CycleNumberTag(number: cluster.cycleNumber),
                  const Spacer(),
                  _IssueLifecycleChip(lifecycle: lifecycle),
                  const SizedBox(width: FixbackSizes.space1),
                  AppIconActionButton(
                    key: const ValueKey('maps-issue-sheet-close'),
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    semanticLabel: 'Close issue details',
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                cluster.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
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
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    '${cluster.relatedPosts.length} RELATED POSTS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space2),
              Row(
                children: [
                  _IssueFreshnessChip(
                    freshness: cluster.freshness,
                    lifecycle: lifecycle,
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  Expanded(
                    child: Text(
                      'Last issue update ${_formatIssueAge(cluster.lastObservedAge)} ago',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              if (cluster.previousCycleId != null) ...[
                const SizedBox(height: FixbackSizes.space2),
                const _NewCycleNotice(),
              ],
              const SizedBox(height: FixbackSizes.space3),
              Divider(height: 1, color: fixback.borderSubtle),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                'RELATED POSTS',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fixback.textSecondary,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.55,
                ),
              ),
              const SizedBox(height: FixbackSizes.space1),
              for (final post in cluster.relatedPosts)
                _RelatedIssuePostRow(
                  post: post,
                  onTap: () => onOpenPost(post),
                ),
              const SizedBox(height: FixbackSizes.space2),
              _IssueConfirmationPanel(
                cluster: cluster,
                lifecycle: lifecycle,
                onConfirmFixed: onConfirmFixed,
              ),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                'Preview only · Changes are local and are not saved to the server.',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fixback.textSecondary,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CycleNumberTag extends StatelessWidget {
  const _CycleNumberTag({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space2,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
      ),
      child: Text(
        'CYCLE $number',
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w800,
          fontSize: 9,
        ),
      ),
    );
  }
}

class _IssueLifecycleChip extends StatelessWidget {
  const _IssueLifecycleChip({required this.lifecycle});

  final MapIssueLifecycle lifecycle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    final (label, color) = switch (lifecycle) {
      MapIssueLifecycle.active => ('ACTIVE', theme.colorScheme.primary),
      MapIssueLifecycle.resolutionPending => (
          'PENDING',
          theme.colorScheme.primary,
        ),
      MapIssueLifecycle.communityConfirmed => (
          'CONFIRMED',
          fixback.success,
        ),
      MapIssueLifecycle.archived => ('ARCHIVED', fixback.textSecondary),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space2,
        vertical: FixbackSizes.space1,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 9,
        ),
      ),
    );
  }
}

class _IssueFreshnessChip extends StatelessWidget {
  const _IssueFreshnessChip({
    required this.freshness,
    required this.lifecycle,
  });

  final MapIssueFreshness freshness;
  final MapIssueLifecycle lifecycle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    if (lifecycle == MapIssueLifecycle.communityConfirmed) {
      return const _FreshnessPill(
        label: 'CONFIRMED',
        color: Colors.green,
        icon: Icons.verified_outlined,
      );
    }
    if (lifecycle == MapIssueLifecycle.archived) {
      return _FreshnessPill(
        label: 'ARCHIVED',
        color: fixback.textSecondary,
        icon: Icons.inventory_2_outlined,
      );
    }

    final (label, color, icon) = switch (freshness) {
      MapIssueFreshness.bright => (
          'FRESH · UNDER 12H',
          theme.colorScheme.primary,
          Icons.bolt_rounded,
        ),
      MapIssueFreshness.normal => (
          'NORMAL · 12-24H',
          theme.colorScheme.secondary,
          Icons.schedule_rounded,
        ),
      MapIssueFreshness.dim => (
          'STALE · 1-5 DAYS',
          fixback.textSecondary,
          Icons.history_rounded,
        ),
    };

    return _FreshnessPill(label: label, color: color, icon: icon);
  }
}

class _FreshnessPill extends StatelessWidget {
  const _FreshnessPill({
    required this.label,
    required this.color,
    required this.icon,
  });

  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space2,
        vertical: FixbackSizes.space1,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: FixbackSizes.space1),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 9,
            ),
          ),
        ],
      ),
    );
  }
}

class _NewCycleNotice extends StatelessWidget {
  const _NewCycleNotice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      padding: const EdgeInsets.all(FixbackSizes.space2),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(
            Icons.autorenew_rounded,
            size: FixbackSizes.iconMedium,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: FixbackSizes.space2),
          Expanded(
            child: Text(
              'NEW CYCLE · Previous cycle is archived. This is a separate occurrence.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: fixback.textSecondary,
                height: 1.25,
              ),
            ),
          ),
        ],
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

class _IssueConfirmationPanel extends StatelessWidget {
  const _IssueConfirmationPanel({
    required this.cluster,
    required this.lifecycle,
    required this.onConfirmFixed,
  });

  final MapIssueCluster cluster;
  final MapIssueLifecycle lifecycle;
  final VoidCallback onConfirmFixed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final count = cluster.resolutionConfirmationCount;
    final progress = count / MapIssueCluster.confirmationThreshold;

    final (heading, description, icon, color) = switch (lifecycle) {
      MapIssueLifecycle.active => (
          'COMMUNITY RESOLUTION',
          'No one has confirmed the repair yet. One confirmation starts the review.',
          Icons.handshake_outlined,
          theme.colorScheme.primary,
        ),
      MapIssueLifecycle.resolutionPending => (
          'COMMUNITY RESOLUTION',
          cluster.hasCurrentUserConfirmed
              ? 'You have confirmed. Waiting for another user.'
              : 'One more independent user must confirm the issue is fixed.',
          Icons.people_alt_outlined,
          theme.colorScheme.primary,
        ),
      MapIssueLifecycle.communityConfirmed => (
          'COMMUNITY CONFIRMED',
          'Two different users confirmed this issue. This cycle is now locked.',
          Icons.verified_outlined,
          fixback.success,
        ),
      MapIssueLifecycle.archived => (
          'HISTORICAL RECORD',
          cluster.effectiveArchiveReason ==
                  MapIssueArchiveReason.communityConfirmed
              ? 'Archived after the 24-hour confirmation period.'
              : 'Archived after five days without a relevant update.',
          Icons.inventory_2_outlined,
          fixback.textSecondary,
        ),
    };

    return Container(
      key: const ValueKey('maps-issue-confirmation-panel'),
      padding: const EdgeInsets.all(FixbackSizes.space3),
      decoration: BoxDecoration(
        color: fixback.surfaceContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: FixbackSizes.iconMedium, color: color),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: Text(
                  heading,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.55,
                  ),
                ),
              ),
              Text(
                '$count/2',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: FixbackSizes.space2),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: fixback.borderSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: FixbackSizes.space2),
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: fixback.textSecondary,
              height: 1.3,
            ),
          ),
          if (cluster.confirmedByUsernames.isNotEmpty) ...[
            const SizedBox(height: FixbackSizes.space1),
            Text(
              'Confirmed by ${cluster.confirmedByUsernames.join(' · ')}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: fixback.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (lifecycle == MapIssueLifecycle.communityConfirmed) ...[
            const SizedBox(height: FixbackSizes.space2),
            Text(
              'ARCHIVES IN ${_formatIssueDuration(cluster.timeUntilArchive)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: fixback.success,
                fontWeight: FontWeight.w800,
              ),
            ),
          ] else if (lifecycle == MapIssueLifecycle.archived) ...[
            const SizedBox(height: FixbackSizes.space2),
            Text(
              cluster.effectiveArchiveReason ==
                      MapIssueArchiveReason.communityConfirmed
                  ? 'This cycle is read-only. A new report starts a new cycle.'
                  : 'This record is read-only. A new observation starts a new cycle.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: fixback.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else if (cluster.canCurrentUserConfirm) ...[
            const SizedBox(height: FixbackSizes.space2),
            SizedBox(
              height: 36,
              child: FilledButton.icon(
                key: const ValueKey('maps-confirm-fixed-button'),
                onPressed: onConfirmFixed,
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('CONFIRM FIXED'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space3,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusMedium,
                    ),
                  ),
                  textStyle: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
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

String _formatIssueDuration(Duration duration) {
  if (duration.inDays > 0) {
    final remainingHours = duration.inHours.remainder(24);
    return '${duration.inDays}D ${remainingHours}H';
  }
  if (duration.inHours > 0) {
    return '${duration.inHours}H';
  }
  return '${duration.inMinutes}M';
}
