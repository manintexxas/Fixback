import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// GPS evidence policy for photos captured with the in-app camera.
class PhotoCaptureLocationFix {
  const PhotoCaptureLocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.timestampUtc,
  });

  static const double maximumAccuracyMeters = 50;
  static const Duration maximumFixAge = Duration(seconds: 10);
  static const Duration maximumFutureSkew = Duration(seconds: 5);

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime timestampUtc;

  factory PhotoCaptureLocationFix.fromPosition(Position position) {
    return PhotoCaptureLocationFix(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      timestampUtc: position.timestamp.toUtc(),
    );
  }

  bool isUsableAt(DateTime now) {
    final current = now.toUtc();
    final age = current.difference(timestampUtc);

    return latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180 &&
        accuracyMeters.isFinite &&
        accuracyMeters > 0 &&
        accuracyMeters <= maximumAccuracyMeters &&
        age <= maximumFixAge &&
        age >= -maximumFutureSkew;
  }
}

class PhotoCaptureLocationException implements Exception {
  const PhotoCaptureLocationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Acquires and streams foreground-only GPS fixes for the camera flow.
class PhotoCaptureLocationService {
  static const Duration acquisitionTimeout = Duration(seconds: 20);

  Future<PhotoCaptureLocationFix> acquireInitialFix() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const PhotoCaptureLocationException(
        'Turn on Location Services to take a photo.',
      );
    }

    final permission = await Geolocator.checkPermission();
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw const PhotoCaptureLocationException(
        'Location permission is required to take a photo.',
      );
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: acquisitionTimeout,
        ),
      );

      final fix = PhotoCaptureLocationFix.fromPosition(position);
      if (!fix.isUsableAt(DateTime.now())) {
        throw const PhotoCaptureLocationException(
          'GPS accuracy is not sufficient. Move to an open area and try again.',
        );
      }
      return fix;
    } on TimeoutException {
      throw const PhotoCaptureLocationException(
        'Unable to get a GPS fix. Please try again.',
      );
    } on LocationServiceDisabledException {
      throw const PhotoCaptureLocationException(
        'Turn on Location Services to take a photo.',
      );
    } on PermissionDeniedException {
      throw const PhotoCaptureLocationException(
        'Location permission is required to take a photo.',
      );
    } on PhotoCaptureLocationException {
      rethrow;
    } catch (_) {
      throw const PhotoCaptureLocationException(
        'Unable to read your GPS location. Please try again.',
      );
    }
  }

  Stream<PhotoCaptureLocationFix> watch() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
      ),
    ).map(PhotoCaptureLocationFix.fromPosition);
  }
}
