import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre/maplibre.dart';
import 'package:maplibre_geolocator/maplibre_geolocator.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';

/// The map starts at the area containing the current preview posts.
/// These markers are presentation-only until the report API is connected.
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

  Stream<UserLocation>? _locations;
  UserLocationTracking _tracking = UserLocationTracking.none;
  HomePreviewPostData? _selectedPost;
  bool _isRequestingLiveGps = false;

  bool get _isLiveGpsActive => _locations != null;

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

  /// Re-enables camera tracking after a manual map gesture stops it.
  void _focusLiveLocation() {
    if (!_isLiveGpsActive) return;
    setState(() => _tracking = UserLocationTracking.position);
  }

  void _showSearchUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Place search is not connected yet.')),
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
        (_selectedPost == null ? 104.0 : 294.0) + bottomInset;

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
                  for (final post in homePreviewPosts)
                    if (post.hasLocation)
                      Marker(
                        point: Geographic(
                          lon: post.longitude!,
                          lat: post.latitude!,
                        ),
                        size: const Size.square(44),
                        alignment: Alignment.center,
                        child: _MapReportMarker(
                          post: post,
                          isSelected: _selectedPost?.username == post.username,
                          onTap: () => setState(() => _selectedPost = post),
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
                  child: Material(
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
          if (_selectedPost case final selectedPost?)
            Positioned(
              left: FixbackSizes.space4,
              right: FixbackSizes.space4,
              bottom: FixbackSizes.space8 +
                  FixbackSizes.space5 +
                  FixbackSizes.space4 +
                  bottomInset,
              child: _MapPostPreviewSheet(
                post: selectedPost,
                onClose: () => setState(() => _selectedPost = null),
                onViewPost: () => _openPostDetail(selectedPost),
              ),
            ),
        ],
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

class _MapReportMarker extends StatelessWidget {
  const _MapReportMarker({
    required this.post,
    required this.isSelected,
    required this.onTap,
  });

  final HomePreviewPostData post;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final borderRadius = BorderRadius.circular(FixbackSizes.radiusLarge);
    final markerColor = isSelected
        ? theme.colorScheme.primary
        : post.contextColor;

    return Tooltip(
      message: 'View report from ${post.username}',
      child: Material(
        color: isSelected
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surface,
        elevation: isSelected ? 5 : 3,
        shadowColor: fixback.shadow.withValues(alpha: 0.20),
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: markerColor,
            width: isSelected ? 2 : 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey<String>('maps-report-marker-${post.username}'),
          onTap: onTap,
          borderRadius: borderRadius,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              post.markerIcon,
              size: 22,
              color: markerColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _MapPostPreviewSheet extends StatelessWidget {
  const _MapPostPreviewSheet({
    required this.post,
    required this.onClose,
    required this.onViewPost,
  });

  final HomePreviewPostData post;
  final VoidCallback onClose;
  final VoidCallback onViewPost;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Material(
      key: ValueKey<String>('maps-selected-post-${post.username}'),
      color: theme.colorScheme.surface,
      elevation: 4,
      shadowColor: fixback.shadow.withValues(alpha: 0.22),
      borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AppUserAvatar(
                  size: 36,
                  backgroundColor: fixback.surfaceContainer,
                  child: Text(
                    post.authorInitials,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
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
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${post.freshnessLabel} · ${post.locationLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: fixback.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                AppIconActionButton(
                  key: const ValueKey('maps-post-preview-close'),
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  semanticLabel: 'Close report preview',
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: FixbackSizes.space2),
            Text(
              post.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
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
            const SizedBox(height: FixbackSizes.space2),
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: FixbackSizes.iconSmall,
                        color: fixback.textSecondary,
                      ),
                      const SizedBox(width: FixbackSizes.space1),
                      Expanded(
                        child: Text(
                          'Post-linked location',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: fixback.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 36,
                  child: FilledButton.icon(
                    key: const ValueKey('maps-view-post-button'),
                    onPressed: onViewPost,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                    label: const Text('VIEW POST'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: FixbackSizes.space3,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.radiusMedium,
                        ),
                      ),
                      textStyle: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
