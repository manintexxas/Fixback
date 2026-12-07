import '../../domain/model/location_model.dart';

class LocationCodeResolutionDto {
  const LocationCodeResolutionDto({
    required this.codeId,
    required this.accessPointId,
    required this.accessPointName,
    required this.accessType,
    required this.locationId,
    required this.locationName,
    required this.locationType,
  });

  final String codeId;
  final String accessPointId;
  final String accessPointName;
  final String accessType;
  final String locationId;
  final String locationName;
  final String locationType;

  factory LocationCodeResolutionDto.fromJson(Map<String, dynamic> json) {
    return LocationCodeResolutionDto(
      codeId: _requiredString(json, 'code_id'),
      accessPointId: _requiredString(json, 'access_point_id'),
      accessPointName: _requiredString(json, 'access_point_name'),
      accessType: _requiredString(json, 'access_type'),
      locationId: _requiredString(json, 'location_id'),
      locationName: _requiredString(json, 'location_name'),
      locationType: _requiredString(json, 'location_type'),
    );
  }

  LocationCodeResolution toDomain() {
    return LocationCodeResolution(
      codeId: codeId,
      accessPointId: accessPointId,
      accessPointName: accessPointName,
      accessType: accessType,
      locationId: locationId,
      locationName: locationName,
      locationType: locationType,
    );
  }
}

class LocationPresenceDto {
  const LocationPresenceDto({
    required this.locationId,
    required this.presence,
    this.verifiedAt,
    this.expiresAt,
  });

  final String locationId;
  final String presence;
  final DateTime? verifiedAt;
  final DateTime? expiresAt;

  factory LocationPresenceDto.fromJson(Map<String, dynamic> json) {
    final presence = _requiredString(json, 'presence');

    if (presence != 'ACTIVE' && presence != 'INACTIVE') {
      throw FormatException('Unsupported presence status: $presence');
    }

    return LocationPresenceDto(
      locationId: _requiredString(json, 'location_id'),
      presence: presence,
      verifiedAt: _optionalDateTime(json, 'verified_at'),
      expiresAt: _optionalDateTime(json, 'expires_at'),
    );
  }

  LocationPresence toDomain() {
    return LocationPresence(
      locationId: locationId,
      status: presence == 'ACTIVE'
          ? LocationPresenceStatus.active
          : LocationPresenceStatus.inactive,
      verifiedAt: verifiedAt,
      expiresAt: expiresAt,
    );
  }
}

class EvaluatePresenceRequestDto {
  const EvaluatePresenceRequestDto({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.observedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime observedAt;

  Map<String, dynamic> toJson() {
    return {
      'latitude': latitude,
      'longitude': longitude,
      'accuracy_m': accuracyMeters,
      'observed_at': observedAt.toUtc().toIso8601String(),
    };
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];

  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Missing or invalid field: $key');
  }

  return value;
}

DateTime? _optionalDateTime(Map<String, dynamic> json, String key) {
  final value = json[key];

  if (value == null) {
    return null;
  }

  if (value is! String) {
    throw FormatException('Invalid datetime field: $key');
  }

  final parsed = DateTime.tryParse(value);

  if (parsed == null) {
    throw FormatException('Invalid datetime value: $key');
  }

  return parsed.toUtc();
}
