import '../../../../core/network/api_exception.dart';

/// Server-authoritative cooldown for the profile's manually selected
/// location label. All timestamps are normalized to UTC.
class ProfileLocationCooldown {
  const ProfileLocationCooldown({
    required this.serverNow,
    required this.lastChangedAt,
    required this.nextAvailableAt,
    required this.canChange,
  });

  final DateTime serverNow;
  final DateTime? lastChangedAt;
  final DateTime? nextAvailableAt;
  final bool canChange;

  factory ProfileLocationCooldown.initial() {
    return ProfileLocationCooldown(
      serverNow: DateTime.now().toUtc(),
      lastChangedAt: null,
      nextAvailableAt: null,
      canChange: true,
    );
  }

  factory ProfileLocationCooldown.fromJson(Map<String, dynamic> json) {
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
      throw const FormatException('Invalid profile location cooldown state.');
    }
    if ((lastChangedAt == null) != (nextAvailableAt == null)) {
      throw const FormatException('Incomplete profile location cooldown dates.');
    }
    if (!canChange && nextAvailableAt == null) {
      throw const FormatException('Missing profile location cooldown deadline.');
    }

    return ProfileLocationCooldown(
      serverNow: serverNow,
      lastChangedAt: lastChangedAt,
      nextAvailableAt: nextAvailableAt,
      canChange: canChange,
    );
  }

  factory ProfileLocationCooldown.fromProfileResponse(
    Map<String, dynamic> response,
  ) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }
    final data = Map<String, dynamic>.from(rawData);
    final rawCooldown = data['location_cooldown'];
    if (rawCooldown is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    try {
      return ProfileLocationCooldown.fromJson(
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

class ProfileLocationUpdateResult {
  const ProfileLocationUpdateResult({
    required this.changed,
    required this.locationLabel,
    required this.cooldown,
  });

  final bool changed;
  final String locationLabel;
  final ProfileLocationCooldown cooldown;

  factory ProfileLocationUpdateResult.fromApiResponse(
    Map<String, dynamic> response, {
    required bool changed,
  }) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }
    final data = Map<String, dynamic>.from(rawData);
    final label = data['location_label'];
    final rawCooldown = data['location_cooldown'];
    if (label is! String || rawCooldown is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }

    try {
      return ProfileLocationUpdateResult(
        changed: changed,
        locationLabel: label,
        cooldown: ProfileLocationCooldown.fromJson(
          Map<String, dynamic>.from(rawCooldown),
        ),
      );
    } on FormatException {
      throw const ApiException(code: 'invalid_server_response');
    }
  }

  factory ProfileLocationUpdateResult.fromProfileResponse(
    Map<String, dynamic> response,
  ) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }
    final data = Map<String, dynamic>.from(rawData);
    final label = data['location_label'];
    if (label is! String) {
      throw const ApiException(code: 'invalid_server_response');
    }

    return ProfileLocationUpdateResult(
      changed: false,
      locationLabel: label,
      cooldown: ProfileLocationCooldown.fromProfileResponse(response),
    );
  }
}
