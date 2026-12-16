import '../../../../core/network/api_exception.dart';

/// Server-authoritative cooldown state for the signed-in account's profile photo.
/// All timestamps are normalized to UTC before they are used by the client.
class ProfilePhotoCooldown {
  const ProfilePhotoCooldown({
    required this.serverNow,
    required this.lastChangedAt,
    required this.nextAvailableAt,
    required this.canChange,
  });

  final DateTime serverNow;
  final DateTime? lastChangedAt;
  final DateTime? nextAvailableAt;
  final bool canChange;

  /// Used only when a legacy/mock response predates the cooldown field.
  /// The POST endpoint remains authoritative and will still reject early changes.
  factory ProfilePhotoCooldown.initial() {
    return ProfilePhotoCooldown(
      serverNow: DateTime.now().toUtc(),
      lastChangedAt: null,
      nextAvailableAt: null,
      canChange: true,
    );
  }

  factory ProfilePhotoCooldown.fromJson(Map<String, dynamic> json) {
    final serverNow = _readTimestamp(json['server_now'], 'server_now');
    final lastChangedAt = _readOptionalTimestamp(
      json['last_changed_at'],
      'last_changed_at',
    );
    final nextAvailableAt = _readOptionalTimestamp(
      json['next_available_at'],
      'next_available_at',
    );
    final canChange = json['can_change'];

    if (canChange is! bool) {
      throw const FormatException('Invalid profile photo cooldown state.');
    }

    if ((lastChangedAt == null) != (nextAvailableAt == null)) {
      throw const FormatException('Incomplete profile photo cooldown dates.');
    }

    if (!canChange && nextAvailableAt == null) {
      throw const FormatException('Missing profile photo cooldown deadline.');
    }

    return ProfilePhotoCooldown(
      serverNow: serverNow,
      lastChangedAt: lastChangedAt,
      nextAvailableAt: nextAvailableAt,
      canChange: canChange,
    );
  }

  factory ProfilePhotoCooldown.fromProfileResponse(
    Map<String, dynamic> response,
  ) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    final data = Map<String, dynamic>.from(rawData);
    final rawCooldown = data['photo_cooldown'];
    if (rawCooldown is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    try {
      return ProfilePhotoCooldown.fromJson(
        Map<String, dynamic>.from(rawCooldown),
      );
    } on FormatException {
      throw const ApiException(code: 'invalid_server_response');
    }
  }

  static DateTime _readTimestamp(Object? value, String field) {
    final parsed = _readOptionalTimestamp(value, field);
    if (parsed == null) {
      throw FormatException('Missing required timestamp: $field');
    }
    return parsed;
  }

  static DateTime? _readOptionalTimestamp(Object? value, String field) {
    if (value == null) return null;
    if (value is! String) {
      throw FormatException('Invalid timestamp: $field');
    }

    final parsed = DateTime.tryParse(value);
    if (parsed == null) {
      throw FormatException('Invalid timestamp: $field');
    }
    return parsed.toUtc();
  }
}

class ProfilePhotoChangeResult {
  const ProfilePhotoChangeResult({
    required this.changed,
    required this.cooldown,
  });

  /// True only when the server accepted and recorded the 14-day window.
  final bool changed;
  final ProfilePhotoCooldown cooldown;
}