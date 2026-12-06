import '../../domain/models/home_models.dart';
import '../../domain/repositories/home_repository.dart';
import '../datasources/home_fixtures_data_source.dart';
import '../models/home_feed_dto.dart';
import '../models/home_location_context_dto.dart';

class HomeRepositoryImpl implements HomeRepository {
  const HomeRepositoryImpl(this._dataSource);

  final HomeFixtureDataSource _dataSource;

  @override
  Future<HomeLocationContext> fetchLocationContext() async {
    final json = await _dataSource.loadLocationContext();

    return HomeLocationContextDto.fromJson(json).toDomain();
  }

  @override
  Future<HomeFeed> fetchHomeFeed() async {
    final json = await _dataSource.loadHomeFeed();

    return HomeFeedDto.fromJson(json).toDomain();
  }
}
