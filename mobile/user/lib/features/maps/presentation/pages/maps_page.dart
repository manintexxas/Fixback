import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre/maplibre.dart';
import 'package:maplibre_geolocator/maplibre_geolocator.dart';

import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';

/// MapLibre map rendered from OpenFreeMap vector tiles.
///
/// The initial camera shows Indonesia, not the device's live location.
/// FIXBACK report markers and selected-place details await the API contract.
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
  static const Geographic _initialCenter = Geographic(lon: 118, lat: -2.5);

  final _locationPermissionService = LocationPermissionService();
  final _searchController = TextEditingController();

  Stream<UserLocation>? _locations;
  UserLocationTracking _tracking = UserLocationTracking.none;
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

      // Do not mark Live GPS active based on permission alone.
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

  void _showSearchUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Place search is not connected yet.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final styleUrl =
        theme.brightness == Brightness.dark ? _darkStyleUrl : _lightStyleUrl;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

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
                zoom: 4.3,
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
              SourceAttribution(
                alignment: Alignment.bottomRight,
                padding: EdgeInsets.only(
                  right: FixbackSizes.space3,
                  // Keep the source credits visible above the detail sheet.
                  bottom: 336 + bottomInset,
                ),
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
                _LiveGpsButton(
                  isActive: _isLiveGpsActive,
                  isLoading: _isRequestingLiveGps,
                  onPressed: _toggleLiveGps,
                ),
              ],
            ),
          ),
          Positioned(
            left: FixbackSizes.space4,
            right: FixbackSizes.space4,
            bottom: FixbackSizes.space8 +
                FixbackSizes.space5 +
                FixbackSizes.space4 +
                bottomInset,
            child: const _LocationDetailsSheet(),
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

    return Tooltip(
      message: isActive ? 'Turn off Live GPS' : 'Enable Live GPS',
      child: Material(
        color: isActive
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surface,
        elevation: 2,
        shadowColor: fixback.shadow.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        child: InkWell(
          onTap: isLoading ? null : onPressed,
          borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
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

class _LocationDetailsSheet extends StatelessWidget {
  const _LocationDetailsSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Material(
      color: theme.colorScheme.surface,
      elevation: 3,
      shadowColor: fixback.shadow.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(FixbackSizes.radiusXLarge),
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'LOCATION DETAILS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fixback.textSecondary,
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  'No place selected',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FixbackSizes.space2),
            Text(
              'Select a location',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FixbackSizes.space3),
            const Row(
              children: [
                Expanded(
                  child: _LocationMetric(
                    label: 'Distance',
                    value: '—',
                    icon: Icons.near_me_outlined,
                  ),
                ),
                Expanded(
                  child: _LocationMetric(
                    label: 'Travel time',
                    value: '—',
                    icon: Icons.schedule_outlined,
                  ),
                ),
                Expanded(
                  child: _LocationMetric(
                    label: 'Active reports',
                    value: '—',
                    icon: Icons.report_gmailerrorred_outlined,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FixbackSizes.space3),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: null,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('DETAIL'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocationMetric extends StatelessWidget {
  const _LocationMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: FixbackSizes.iconMedium, color: fixback.textSecondary),
        const SizedBox(height: FixbackSizes.space1),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: fixback.textSecondary,
          ),
        ),
      ],
    );
  }
}
