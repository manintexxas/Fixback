import 'package:flutter_test/flutter_test.dart';
import 'package:user/core/location/photo_capture_location_service.dart';

void main() {
  group('PhotoCaptureLocationFix', () {
    final now = DateTime.utc(2026, 12, 17, 5, 0);

    PhotoCaptureLocationFix fix({
      double latitude = -6.2,
      double longitude = 106.8,
      double accuracyMeters = 20,
      Duration age = const Duration(seconds: 3),
    }) {
      return PhotoCaptureLocationFix(
        latitude: latitude,
        longitude: longitude,
        accuracyMeters: accuracyMeters,
        timestampUtc: now.subtract(age),
      );
    }

    test('accepts a fresh fix within the 50 meter accuracy limit', () {
      expect(fix().isUsableAt(now), isTrue);
      expect(
        fix(accuracyMeters: 50).isUsableAt(now),
        isTrue,
      );
    });

    test('rejects a fix with accuracy worse than 50 meters', () {
      expect(
        fix(accuracyMeters: 50.1).isUsableAt(now),
        isFalse,
      );
    });

    test('rejects a fix older than 10 seconds', () {
      expect(
        fix(age: const Duration(seconds: 11)).isUsableAt(now),
        isFalse,
      );
    });

    test('accepts a fix exactly 10 seconds old', () {
      expect(
        fix(age: const Duration(seconds: 10)).isUsableAt(now),
        isTrue,
      );
    });

    test('rejects invalid coordinates and accuracy', () {
      expect(fix(latitude: 91).isUsableAt(now), isFalse);
      expect(fix(longitude: 181).isUsableAt(now), isFalse);
      expect(fix(accuracyMeters: 0).isUsableAt(now), isFalse);
    });

    test('rejects timestamps more than five seconds in the future', () {
      final futureFix = PhotoCaptureLocationFix(
        latitude: -6.2,
        longitude: 106.8,
        accuracyMeters: 10,
        timestampUtc: now.add(const Duration(seconds: 6)),
      );

      expect(futureFix.isUsableAt(now), isFalse);
    });
  });
}
