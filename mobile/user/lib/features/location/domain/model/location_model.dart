enum LocationPresenceStatus { active, inactive }

class LocationCodeResolution {
  const LocationCodeResolution({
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
}

class LocationObservation {
  const LocationObservation({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.observedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime observedAt;
}

class LocationPresence {
  const LocationPresence({
    required this.locationId,
    required this.status,
    this.verifiedAt,
    this.expiresAt,
  });

  final String locationId;
  final LocationPresenceStatus status;
  final DateTime? verifiedAt;
  final DateTime? expiresAt;

  bool get isActive => status == LocationPresenceStatus.active;
}
