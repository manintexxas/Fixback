import '../../../../core/network/api_client.dart';
import '../../data/datasource/location_remote_data_source.dart';
import '../../domain/model/location_model.dart';
import '../models/location_dto.dart';

class LocationApiDataSource implements LocationRemoteDataSource {
  const LocationApiDataSource(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<LocationCodeResolution> resolveCode(String code) async {
    final response = await _apiClient.post(
      'api/v1/location-codes/resolve',
      body: {'code': code},
    );

    return LocationCodeResolutionDto.fromJson(response).toDomain();
  }

  @override
  Future<LocationPresence> evaluatePresence(
    String locationId,
    LocationObservation observation,
  ) async {
    final request = EvaluatePresenceRequestDto(
      latitude: observation.latitude,
      longitude: observation.longitude,
      accuracyMeters: observation.accuracyMeters,
      observedAt: observation.observedAt,
    );

    final response = await _apiClient.post(
      'api/v1/locations/${Uri.encodeComponent(locationId)}/presence/evaluate',
      body: request.toJson(),
    );

    return LocationPresenceDto.fromJson(response).toDomain();
  }

  @override
  Future<LocationPresence> getPresence(String locationId) async {
    final response = await _apiClient.get(
      'api/v1/locations/${Uri.encodeComponent(locationId)}/presence',
    );

    return LocationPresenceDto.fromJson(response).toDomain();
  }
}
