import '../../data/datasource/location_remote_data_source.dart';
import '../../../../features/location/domain/model/location_model.dart';
import '../../domain/repositories/location_repositories.dart';

class LocationRepositoryImpl implements LocationRepository {
  const LocationRepositoryImpl(this._remoteDataSource);

  final LocationRemoteDataSource _remoteDataSource;

  @override
  Future<LocationCodeResolution> resolveCode(String code) {
    return _remoteDataSource.resolveCode(code);
  }

  @override
  Future<LocationPresence> evaluatePresence(
    String locationId,
    LocationObservation observation,
  ) {
    return _remoteDataSource.evaluatePresence(locationId, observation);
  }

  @override
  Future<LocationPresence> getPresence(String locationId) {
    return _remoteDataSource.getPresence(locationId);
  }
}
