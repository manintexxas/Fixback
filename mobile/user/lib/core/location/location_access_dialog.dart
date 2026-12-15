import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'location_permission_service.dart';

Future<void> showLocationAccessGuidance(
  BuildContext context,
  ForegroundLocationAccess access,
) async {
  final serviceDisabled =
      access == ForegroundLocationAccess.serviceDisabled;
  final title =
      serviceDisabled ? 'Location services are off' : 'Location permission required';
  final message = kIsWeb
      ? 'Allow location access in your browser site settings. Live GPS requires '
          'a secure HTTPS connection.'
      : serviceDisabled
          ? 'Turn on your device location services, then enable Live GPS again.'
          : 'Allow FIXBACK to access your location while the app is open. '
              'Live GPS will remain off until permission is available.';

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('CANCEL'),
        ),
        if (!kIsWeb)
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              try {
                if (serviceDisabled) {
                  await Geolocator.openLocationSettings();
                } else {
                  await Geolocator.openAppSettings();
                }
              } catch (_) {
                if (!context.mounted) return;
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Unable to open settings. Update location access '
                      'manually in your device settings.',
                    ),
                  ),
                );
              }
            },
            child: const Text('OPEN SETTINGS'),
          ),
      ],
    ),
  );
}
