import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/profile/presentation/models/profile_photo_cooldown.dart';

void main() {
  group('ProfilePhotoCooldown', () {
    test('parses the server-authoritative active cooldown', () {
      final cooldown = ProfilePhotoCooldown.fromJson({
        'server_now': '2026-12-17T02:00:00Z',
        'last_changed_at': '2026-12-10T02:00:00Z',
        'next_available_at': '2026-12-24T02:00:00Z',
        'can_change': false,
      });

      expect(cooldown.serverNow, DateTime.utc(2026, 12, 17, 2));
      expect(cooldown.lastChangedAt, DateTime.utc(2026, 12, 10, 2));
      expect(cooldown.nextAvailableAt, DateTime.utc(2026, 12, 24, 2));
      expect(cooldown.canChange, isFalse);
    });

    test('parses a new account with no previous photo change', () {
      final cooldown = ProfilePhotoCooldown.fromJson({
        'server_now': '2026-12-17T02:00:00Z',
        'last_changed_at': null,
        'next_available_at': null,
        'can_change': true,
      });

      expect(cooldown.canChange, isTrue);
      expect(cooldown.lastChangedAt, isNull);
      expect(cooldown.nextAvailableAt, isNull);
    });

    test('rejects a blocked state without a deadline', () {
      expect(
        () => ProfilePhotoCooldown.fromJson({
          'server_now': '2026-12-17T02:00:00Z',
          'last_changed_at': null,
          'next_available_at': null,
          'can_change': false,
        }),
        throwsFormatException,
      );
    });

    test('rejects mismatched previous and next-change timestamps', () {
      expect(
        () => ProfilePhotoCooldown.fromJson({
          'server_now': '2026-12-17T02:00:00Z',
          'last_changed_at': '2026-12-10T02:00:00Z',
          'next_available_at': null,
          'can_change': true,
        }),
        throwsFormatException,
      );
    });
  });
}