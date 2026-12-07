import '../../../../features/location/domain/model/location_model.dart';

abstract interface class LocationRemoteDataSource {
  Future<LocationCodeResolution> resolveCode(String code);

  Future<LocationPresence> evaluatePresence(
    String locationId,
    LocationObservation observation,
  );

  Future<LocationPresence> getPresence(String locationId);
}
