import 'package:http/http.dart' as http;

import '../../core/config/api_config.dart';
import '../../core/network/api_client.dart';
import 'data/datasource/location_api_data_source.dart';
import 'data/repositories/location_repositories_impl.dart';
import 'domain/repositories/location_repositories.dart';

class LocationModule {
  LocationModule._({required this._apiClient, required this.repository});

  factory LocationModule.create({ApiConfig? config, http.Client? httpClient}) {
    final apiClient = ApiClient(
      config: config ?? ApiConfig.fromEnvironment(),
      client: httpClient,
    );

    final remoteDataSource = LocationApiDataSource(apiClient);

    final repository = LocationRepositoryImpl(remoteDataSource);

    return LocationModule._(apiClient: apiClient, repository: repository);
  }

  final ApiClient _apiClient;

  final LocationRepository repository;

  void dispose() {
    _apiClient.close();
  }
}
