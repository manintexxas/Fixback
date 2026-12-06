import '../../domain/models/home_models.dart';
import 'json_reader.dart';

class HomeLocationContextDto {
  const HomeLocationContextDto({
    required this.selectedLocation,
    required this.presence,
    required this.recentLocations,
  });

  final HomeLocationDto selectedLocation;
  final LocationPresence presence;
  final List<RecentLocationDto> recentLocations;

  factory HomeLocationContextDto.fromJson(Map<String, dynamic> envelope) {
    final data = JsonReader.object(envelope['data'], 'data');

    final recentJson = JsonReader.list(
      data['recent_locations'] ?? [],
      'recent_locations',
    );

    return HomeLocationContextDto(
      selectedLocation: HomeLocationDto.fromJson(
        JsonReader.object(data['selected_location'], 'selected_location'),
      ),
      presence: _parsePresence(JsonReader.string(data['presence'], 'presence')),
      recentLocations: recentJson.map((item) {
        return RecentLocationDto.fromJson(
          JsonReader.object(item, 'recent_locations[]'),
        );
      }).toList(),
    );
  }

  HomeLocationContext toDomain() {
    return HomeLocationContext(
      selectedLocation: selectedLocation.toDomain(),
      presence: presence,
      recentLocations: recentLocations.map((item) => item.toDomain()).toList(),
    );
  }

  static LocationPresence _parsePresence(String value) {
    switch (value.toUpperCase()) {
      case 'IN_RANGE':
        return LocationPresence.inRange;
      case 'NEARBY':
        return LocationPresence.nearby;
      case 'OUT_OF_RANGE':
        return LocationPresence.outOfRange;
      case 'UNKNOWN':
        return LocationPresence.unknown;
      default:
        throw FormatException('Unsupported presence: $value');
    }
  }
}

class HomeLocationDto {
  const HomeLocationDto({
    required this.id,
    required this.name,
    required this.areaLabel,
  });

  final String id;
  final String name;
  final String areaLabel;

  factory HomeLocationDto.fromJson(Map<String, dynamic> json) {
    return HomeLocationDto(
      id: JsonReader.string(json['id'], 'location.id'),
      name: JsonReader.string(json['name'], 'location.name'),
      areaLabel: JsonReader.string(json['area_label'], 'location.area_label'),
    );
  }

  HomeLocation toDomain() {
    return HomeLocation(id: id, name: name, areaLabel: areaLabel);
  }
}

class RecentLocationDto {
  const RecentLocationDto({
    required this.location,
    required this.lastVisitedAt,
  });

  final HomeLocationDto location;
  final DateTime lastVisitedAt;

  factory RecentLocationDto.fromJson(Map<String, dynamic> json) {
    return RecentLocationDto(
      location: HomeLocationDto.fromJson(json),
      lastVisitedAt: JsonReader.dateTime(
        json['last_visited_at'],
        'last_visited_at',
      ),
    );
  }

  RecentLocation toDomain() {
    return RecentLocation(
      location: location.toDomain(),
      lastVisitedAt: lastVisitedAt,
    );
  }
}
