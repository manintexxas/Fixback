import '../models/home_models.dart';

abstract interface class HomeRepository {
  Future<HomeLocationContext> fetchLocationContext();

  Future<HomeFeed> fetchHomeFeed();
}
