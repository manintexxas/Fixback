import 'package:geolocator/geolocator.dart';

enum ForegroundLocationAccess {
  available,
  serviceDisabled,
  permissionDenied,
  permissionPermanentlyDenied,
}

/// Requests foreground-only location access after a user action.
class LocationPermissionService {
  Future<ForegroundLocationAccess> requestForegroundAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return ForegroundLocationAccess.serviceDisabled;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always) {
      return ForegroundLocationAccess.available;
    }
    if (permission == LocationPermission.deniedForever) {
      return ForegroundLocationAccess.permissionPermanentlyDenied;
    }
    return ForegroundLocationAccess.permissionDenied;
  }
}
