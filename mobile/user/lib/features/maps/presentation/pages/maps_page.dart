import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre/maplibre.dart';
import 'package:maplibre_geolocator/maplibre_geolocator.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/posts/data/posts_api.dart';

/// Maps displays only published Posts that have an explicitly attached point.
/// It never falls back to local preview fixtures.
class MapsPage extends StatefulWidget {
  const MapsPage({
    required this.postsApi,
    this.isActive = true,
    super.key,
  });

  final PostsApi? postsApi;
  final bool isActive;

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
  final Map<String, Future<Uint8List>> _mediaLoads = {};

  MapController? _mapController;
  Timer? _viewportDebounce;
  Stream<UserLocation>? _locations;
  UserLocationTracking _tracking = UserLocationTracking.none;
  MapPostFilter _activeFilter = MapPostFilter.all;
  List<MapReportPost> _posts = const [];
  MapReportPost? _selectedPost;
  bool _isLoading = false;
  bool _isRequestingLiveGps = false;
  bool _hasLoadedViewport = false;
  String? _loadError;
  int _requestGeneration = 0;

  bool get _isLiveGpsActive => _locations != null;

  String? get _apiStatus => switch (_activeFilter) {
        MapPostFilter.all => null,
        MapPostFilter.cycle => 'CYCLE',
        MapPostFilter.confirmed => 'CONFIRMED',
        MapPostFilter.fixed => 'FIXED',
        MapPostFilter.archived => 'ARCHIVED',
      };

  @override
  void didUpdateWidget(covariant MapsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive) {
      _requestGeneration++;
      _viewportDebounce?.cancel();
      _locations = null;
      _tracking = UserLocationTracking.none;
      _isLoading = false;
    }
    if (oldWidget.postsApi != widget.postsApi) {
      _hasLoadedViewport = false;
      _posts = const [];
      _selectedPost = null;
      _mediaLoads.clear();
    }
    if (widget.isActive &&
        (!oldWidget.isActive ||
            oldWidget.postsApi != widget.postsApi) &&
        _mapController != null) {
      unawaited(_loadVisiblePosts());
    }
  }

  @override
  void dispose() {
    _viewportDebounce?.cancel();
    _requestGeneration++;
    super.dispose();
  }

  void _handleMapCreated(MapController controller) {
    _mapController = controller;
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadVisiblePosts());
      });
    }
  }

  void _handleCameraMoveEnd(MapEventCameraMoveEnd event) {
    if (!widget.isActive) return;
    _scheduleViewportLoad();
  }

  void _scheduleViewportLoad() {
    _viewportDebounce?.cancel();
    _viewportDebounce = Timer(
      const Duration(milliseconds: 320),
      () {
        if (mounted && widget.isActive) {
          unawaited(_loadVisiblePosts());
        }
      },
    );
  }

  Future<void> _loadVisiblePosts() async {
    final api = widget.postsApi;
    final controller = _mapController;
    if (!widget.isActive || api == null || controller == null) return;

    final generation = ++_requestGeneration;
    GeoBox bounds;
    try {
      bounds = controller.getVisibleBounds();
    } catch (_) {
      return;
    }

    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final posts = await api.loadMapPosts(
        west: bounds.west,
        south: bounds.south,
        east: bounds.east,
        north: bounds.north,
        status: _apiStatus,
        limit: 150,
      );
      if (!mounted || generation != _requestGeneration) return;

      final byId = <String, MapReportPost>{};
      for (final post in posts) {
        byId[post.id] = post;
      }
      setState(() {
        _posts = byId.values.toList(growable: false);
        _selectedPost = _selectedPost == null
            ? null
            : byId[_selectedPost!.id];
        _isLoading = false;
        _loadError = null;
        _hasLoadedViewport = true;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _isLoading = false;
        _loadError = _mapErrorMessage(error);
        _hasLoadedViewport = true;
      });
    }
  }

  String _mapErrorMessage(Object error) {
    if (error is ApiException) {
      return switch (error.code) {
        'unauthorized' =>
          'Your session has expired. Sign in again to load map reports.',
        'network_unavailable' =>
          'FIXBACK could not reach the map service. Check your connection.',
        'request_timeout' =>
          'The map request took too long. Try again.',
        _ => 'Published map reports are temporarily unavailable.',
      };
    }
    return 'Published map reports are temporarily unavailable.';
  }

  void _selectPost(MapReportPost post) {
    setState(() => _selectedPost = post);
  }

  Future<void> _openSearch() async {
    final post = await showModalBottomSheet<MapReportPost>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MapPostSearchSheet(posts: _posts),
    );
    if (!mounted || post == null) return;
    await _focusPost(post);
  }

  Future<void> _openFilters() async {
    final filter = await showModalBottomSheet<MapPostFilter>(
      context: context,
      useSafeArea: true,
      builder: (_) => _MapPostFilterSheet(
        activeFilter: _activeFilter,
        postCount: _posts.length,
      ),
    );
    if (!mounted || filter == null || filter == _activeFilter) return;
    setState(() {
      _activeFilter = filter;
      _selectedPost = null;
      _posts = const [];
      _hasLoadedViewport = false;
    });
    await _loadVisiblePosts();
  }

  Future<void> _focusPost(MapReportPost post) async {
    final controller = _mapController;
    if (controller == null) return;
    setState(() => _selectedPost = post);

    try {
      await controller.animateCamera(
        CameraUpdate.position(
          center: Geographic(
            lon: post.location.longitude,
            lat: post.location.latitude,
          ),
          zoom: 16,
        ),
      );
    } catch (_) {
      // Keep the post card accessible if the map renderer is still loading.
    }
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
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!mounted) return;

      final stream = geolocatorUserLocations(
        locationSettings: const LocationSettings(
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

  Future<Uint8List> _loadPostMedia(MapReportPost post) {
    final api = widget.postsApi;
    if (api == null) {
      return Future<Uint8List>.error(
        const ApiException(code: 'posts_api_unavailable'),
      );
    }
    return _mediaLoads.putIfAbsent(
      post.id,
      () => api.loadMedia(post.mediaUrl),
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
        (_selectedPost == null ? 88.0 : 285.0) + bottomInset;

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
            onMapCreated: _handleMapCreated,
            onCameraMoveEnd: _handleCameraMoveEnd,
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
                  for (final post in _posts)
                    Marker(
                      point: Geographic(
                        lon: post.location.longitude,
                        lat: post.location.latitude,
                      ),
                      size: const Size.square(52),
                      alignment: Alignment.center,
                      child: _MapPostMarker(
                        post: post,
                        isSelected: _selectedPost?.id == post.id,
                        onTap: () => _selectPost(post),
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
                      onTap: _openSearch,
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
                                'Search reports',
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
                _MapFilterButton(
                  filter: _activeFilter,
                  onPressed: _openFilters,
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
          Positioned(
            top: 66,
            left: FixbackSizes.pagePadding,
            child: _MapResultCounter(
              isLoading: _isLoading,
              count: _posts.length,
              filter: _activeFilter,
            ),
          ),
          if (widget.postsApi == null)
            const Positioned(
              left: FixbackSizes.pagePadding,
              right: FixbackSizes.pagePadding,
              bottom: FixbackSizes.space8,
              child: _MapMessageCard(
                icon: Icons.cloud_off_outlined,
                title: 'Maps is not connected',
                message: 'The Posts service is not configured for this session.',
              ),
            )
          else if (_loadError != null)
            Positioned(
              left: FixbackSizes.pagePadding,
              right: FixbackSizes.pagePadding,
              bottom: FixbackSizes.space8 + bottomInset,
              child: _MapMessageCard(
                icon: Icons.cloud_off_outlined,
                title: 'Reports unavailable',
                message: _loadError!,
                actionLabel: 'TRY AGAIN',
                onAction: _loadVisiblePosts,
              ),
            )
          else if (!_isLoading && _hasLoadedViewport && _posts.isEmpty)
            Positioned(
              left: FixbackSizes.pagePadding,
              right: FixbackSizes.pagePadding,
              bottom: FixbackSizes.space8 + bottomInset,
              child: const _MapMessageCard(
                icon: Icons.location_searching_rounded,
                title: 'No reports in this area',
                message:
                    'Published Posts with an attached location will appear here.',
              ),
            ),
          if (_selectedPost case final selectedPost?)
            Positioned(
              left: FixbackSizes.pagePadding,
              right: FixbackSizes.pagePadding,
              bottom: FixbackSizes.space8 +
                  FixbackSizes.space5 +
                  FixbackSizes.space4 +
                  bottomInset,
              child: _MapPostDetailCard(
                key: ValueKey<String>('maps-post-detail-${selectedPost.id}'),
                post: selectedPost,
                media: _loadPostMedia(selectedPost),
                onClose: () => setState(() => _selectedPost = null),
              ),
            ),
        ],
      ),
    );
  }
}

enum MapPostFilter { all, cycle, confirmed, fixed, archived }

extension MapPostFilterLabel on MapPostFilter {
  String get label => switch (this) {
        MapPostFilter.all => 'All',
        MapPostFilter.cycle => 'Cycle',
        MapPostFilter.confirmed => 'Confirmed',
        MapPostFilter.fixed => 'Fixed',
        MapPostFilter.archived => 'Archive',
      };

  String? get apiStatus => switch (this) {
        MapPostFilter.all => null,
        MapPostFilter.cycle => 'CYCLE',
        MapPostFilter.confirmed => 'CONFIRMED',
        MapPostFilter.fixed => 'FIXED',
        MapPostFilter.archived => 'ARCHIVED',
      };
}

class _MapPostMarker extends StatelessWidget {
  const _MapPostMarker({
    required this.post,
    required this.isSelected,
    required this.onTap,
  });

  final MapReportPost post;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final accent = _statusColor(post.reportStatus, theme.colorScheme, fixback);

    return Tooltip(
      message: post.titleDisplay,
      child: Material(
        color: accent,
        elevation: isSelected ? 8 : 4,
        shape: CircleBorder(
          side: BorderSide(
            color: theme.colorScheme.surface,
            width: isSelected ? 3 : 2,
          ),
        ),
        child: InkWell(
          key: ValueKey<String>('maps-post-marker-${post.id}'),
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              _statusIcon(post.reportStatus),
              color: Colors.white,
              size: 21,
            ),
          ),
        ),
      ),
    );
  }
}

class _MapFilterButton extends StatelessWidget {
  const _MapFilterButton({
    required this.filter,
    required this.onPressed,
  });

  final MapPostFilter filter;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final selected = filter != MapPostFilter.all;
    final color = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final radius = BorderRadius.circular(FixbackSizes.radiusLarge);

    return Tooltip(
      message: 'Filter report status',
      child: Material(
        color: selected
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surface,
        elevation: 2,
        shadowColor: fixback.shadow.withValues(alpha: 0.18),
        borderRadius: radius,
        child: InkWell(
          key: const ValueKey('maps-layer-cycle-filter'),
          onTap: onPressed,
          borderRadius: radius,
          child: SizedBox(
            width: FixbackSizes.minimumTouchTarget,
            height: FixbackSizes.minimumTouchTarget,
            child: Icon(
              Icons.tune_rounded,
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

class _MapResultCounter extends StatelessWidget {
  const _MapResultCounter({
    required this.isLoading,
    required this.count,
    required this.filter,
  });

  final bool isLoading;
  final int count;
  final MapPostFilter filter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Material(
      color: theme.colorScheme.surface.withValues(alpha: 0.94),
      elevation: 2,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackSizes.space2,
          vertical: FixbackSizes.space1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              )
            else
              Icon(
                Icons.place_outlined,
                size: FixbackSizes.iconSmall,
                color: fixback.textSecondary,
              ),
            const SizedBox(width: FixbackSizes.space1),
            Text(
              isLoading ? 'Loading reports' : '$count reports · ${filter.label}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: fixback.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapMessageCard extends StatelessWidget {
  const _MapMessageCard({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Material(
      color: theme.colorScheme.surface,
      elevation: 4,
      borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space3),
        child: Row(
          children: [
            Icon(icon, color: fixback.textSecondary, size: 25),
            const SizedBox(width: FixbackSizes.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: FixbackSizes.space1),
                  Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                  ),
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(height: FixbackSizes.space2),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: onAction,
                        child: Text(actionLabel!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapPostDetailCard extends StatelessWidget {
  const _MapPostDetailCard({
    required this.post,
    required this.media,
    required this.onClose,
    super.key,
  });

  final MapReportPost post;
  final Future<Uint8List> media;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final color = _statusColor(post.reportStatus, theme.colorScheme, fixback);
    final locationLabel = post.location.label.trim().isEmpty
        ? '${post.location.latitude.toStringAsFixed(5)}, ${post.location.longitude.toStringAsFixed(5)}'
        : post.location.label;

    return Material(
      color: theme.colorScheme.surface,
      elevation: 6,
      shadowColor: fixback.shadow.withValues(alpha: 0.24),
      borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 310),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(FixbackSizes.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      post.titleDisplay,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  AppIconActionButton(
                    key: const ValueKey('maps-post-detail-close'),
                    icon: Icons.close_rounded,
                    tooltip: 'Close',
                    semanticLabel: 'Close report details',
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space1),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '@${post.username} · ${post.civicCategory.replaceAll('_', ' ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ),
                  _MapStatusChip(status: post.reportStatus),
                ],
              ),
              const SizedBox(height: FixbackSizes.space2),
              ClipRRect(
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                child: AspectRatio(
                  aspectRatio: 16 / 7,
                  child: FutureBuilder<Uint8List>(
                    future: media,
                    builder: (context, snapshot) {
                      if (snapshot.hasData) {
                        return Image.memory(
                          snapshot.data!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _MapMediaPlaceholder(),
                        );
                      }
                      if (snapshot.hasError) return const _MapMediaPlaceholder();
                      return ColoredBox(
                        color: fixback.surfaceContainer,
                        child: const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                post.descDisplay,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: fixback.textSecondary,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: FixbackSizes.space2),
              Row(
                children: [
                  Icon(
                    Icons.place_outlined,
                    size: FixbackSizes.iconSmall,
                    color: fixback.textSecondary,
                  ),
                  const SizedBox(width: FixbackSizes.space1),
                  Expanded(
                    child: Text(
                      locationLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    _formatPublishedAge(post.publishedAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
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

class _MapMediaPlaceholder extends StatelessWidget {
  const _MapMediaPlaceholder();

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);
    return ColoredBox(
      color: fixback.surfaceContainer,
      child: Center(
        child: Icon(
          Icons.image_outlined,
          color: fixback.textSecondary,
          size: 28,
        ),
      ),
    );
  }
}

class _MapStatusChip extends StatelessWidget {
  const _MapStatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final color = _statusColor(status, theme.colorScheme, fixback);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space2,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
      ),
      child: Text(
        _statusLabel(status),
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _MapPostSearchSheet extends StatefulWidget {
  const _MapPostSearchSheet({required this.posts});

  final List<MapReportPost> posts;

  @override
  State<_MapPostSearchSheet> createState() => _MapPostSearchSheetState();
}

class _MapPostSearchSheetState extends State<_MapPostSearchSheet> {
  final _queryController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<MapReportPost> get _results {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.posts;
    return widget.posts.where((post) {
      final label = post.location.label;
      return <String>[
        post.titleDisplay,
        post.descDisplay,
        post.username,
        post.civicCategory,
        post.reportStatus,
        label,
      ].any((value) => value.toLowerCase().contains(query));
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          FixbackSizes.pagePadding,
          FixbackSizes.space3,
          FixbackSizes.pagePadding,
          MediaQuery.viewInsetsOf(context).bottom + FixbackSizes.space3,
        ),
        child: SizedBox(
          height: availableHeight * 0.62,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Search map reports',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: FixbackSizes.space1),
              Text(
                'Search published Posts in the loaded map area.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: fixback.textSecondary,
                ),
              ),
              const SizedBox(height: FixbackSizes.space3),
              TextField(
                key: const ValueKey('maps-search-field'),
                controller: _queryController,
                autofocus: true,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Title, category, author, or place',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _queryController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              const SizedBox(height: FixbackSizes.space2),
              Expanded(
                child: _results.isEmpty
                    ? Center(
                        child: Text(
                          'No published map reports match this search.',
                          key: const ValueKey('maps-search-empty'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: fixback.textSecondary,
                          ),
                        ),
                      )
                    : ListView.separated(
                        key: const ValueKey('maps-search-results'),
                        itemCount: _results.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: fixback.borderSubtle),
                        itemBuilder: (context, index) {
                          final post = _results[index];
                          return ListTile(
                            key: ValueKey<String>(
                              'maps-search-result-${post.id}',
                            ),
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.place_outlined,
                              color: _statusColor(
                                post.reportStatus,
                                theme.colorScheme,
                                fixback,
                              ),
                            ),
                            title: Text(
                              post.titleDisplay,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${post.civicCategory.replaceAll('_', ' ')} · @${post.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 15,
                            ),
                            onTap: () => Navigator.of(context).pop(post),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapPostFilterSheet extends StatelessWidget {
  const _MapPostFilterSheet({
    required this.activeFilter,
    required this.postCount,
  });

  final MapPostFilter activeFilter;
  final int postCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FixbackSizes.pagePadding,
          FixbackSizes.space3,
          FixbackSizes.pagePadding,
          FixbackSizes.space4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Filter map reports',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              '$postCount reports are currently loaded in this map area.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
            const SizedBox(height: FixbackSizes.space2),
            for (final filter in MapPostFilter.values)
              ListTile(
                key: ValueKey<String>('maps-filter-${filter.name}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _statusIcon(filter.apiStatus),
                  color: filter == activeFilter
                      ? theme.colorScheme.primary
                      : fixback.textSecondary,
                ),
                title: Text(filter.label),
                subtitle: Text(_filterDescription(filter)),
                trailing: Icon(
                  filter == activeFilter
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: filter == activeFilter
                      ? theme.colorScheme.primary
                      : fixback.textSecondary,
                ),
                onTap: () => Navigator.of(context).pop(filter),
              ),
          ],
        ),
      ),
    );
  }
}

String _filterDescription(MapPostFilter filter) => switch (filter) {
      MapPostFilter.all => 'All published Posts that have a map location.',
      MapPostFilter.cycle => 'Reports currently in the cycle state.',
      MapPostFilter.confirmed => 'Reports marked as confirmed.',
      MapPostFilter.fixed => 'Reports marked as fixed.',
      MapPostFilter.archived => 'Reports kept in archive status.',
    };

IconData _statusIcon(String? status) => switch (status) {
      'CONFIRMED' => Icons.fact_check_outlined,
      'FIXED' => Icons.check_circle_outline_rounded,
      'ARCHIVED' => Icons.inventory_2_outlined,
      _ => Icons.report_problem_outlined,
    };

Color _statusColor(
  String status,
  ColorScheme scheme,
  FixbackColors fixback,
) {
  return switch (status) {
    'CONFIRMED' => fixback.warning,
    'FIXED' => fixback.success,
    'ARCHIVED' => fixback.textSecondary,
    _ => scheme.primary,
  };
}

String _statusLabel(String status) => switch (status) {
      'CONFIRMED' => 'Confirmed',
      'FIXED' => 'Fixed',
      'ARCHIVED' => 'Archive',
      _ => 'Cycle',
    };

String _formatPublishedAge(DateTime publishedAt) {
  final age = DateTime.now().difference(publishedAt);
  if (age.isNegative || age.inMinutes < 1) return 'Just now';
  if (age.inHours < 1) return '${age.inMinutes}m ago';
  if (age.inDays < 1) return '${age.inHours}h ago';
  return '${age.inDays}d ago';
}
