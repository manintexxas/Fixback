import 'package:flutter_test/flutter_test.dart';

import 'package:user/core/network/api_exception.dart';
import 'package:user/features/location/domain/model/location_model.dart';
import 'package:user/features/location/domain/repositories/location_repositories.dart';
import 'package:user/features/location/presentation/viewmodel/location_viewmodel.dart';

class FakeLocationRepository implements LocationRepository {
  int resolveCalls = 0;
  String? receivedCode;
  Object? resolveError;

  @override
  Future<LocationCodeResolution> resolveCode(String code) async {
    resolveCalls++;
    receivedCode = code;

    if (resolveError != null) {
      throw resolveError!;
    }

    return const LocationCodeResolution(
      codeId: 'code-1',
      accessPointId: 'access-1',
      accessPointName: 'Main Entrance',
      accessType: 'QR',
      locationId: 'location-1',
      locationName: 'FIXBACK Location',
      locationType: 'ZONE',
    );
  }

  @override
  Future<LocationPresence> evaluatePresence(
    String locationId,
    LocationObservation observation,
  ) async {
    throw UnimplementedError();
  }

  @override
  Future<LocationPresence> getPresence(String locationId) async {
    throw UnimplementedError();
  }
}

void main() {
  late FakeLocationRepository repository;
  late LocationResolverViewModel viewModel;

  setUp(() {
    repository = FakeLocationRepository();
    viewModel = LocationResolverViewModel(repository);
  });

  tearDown(() {
    viewModel.dispose();
  });

  test('resolves a valid code and normalizes its case', () async {
    final result = await viewModel.resolve('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');

    expect(repository.resolveCalls, 1);
    expect(repository.receivedCode, 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');

    expect(result?.locationId, 'location-1');
    expect(viewModel.errorMessage, isNull);
    expect(viewModel.isResolving, isFalse);
  });

  test('rejects malformed code before reaching repository', () async {
    final result = await viewModel.resolve('INVALID123');

    expect(result, isNull);
    expect(repository.resolveCalls, 0);
    expect(viewModel.errorMessage, isNotNull);
    expect(viewModel.isResolving, isFalse);
  });

  test('maps missing location code to a user-friendly message', () async {
    repository.resolveError = const ApiException(
      message: 'resource not found',
      type: ApiFailureType.server,
      statusCode: 404,
    );

    final result = await viewModel.resolve('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');

    expect(result, isNull);
    expect(viewModel.errorMessage, contains('tidak ditemukan'));
    expect(viewModel.isResolving, isFalse);
  });

  test('maps network errors to a connection message', () async {
    repository.resolveError = const ApiException(
      message: 'connection failed',
      type: ApiFailureType.network,
    );

    final result = await viewModel.resolve('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');

    expect(result, isNull);
    expect(viewModel.errorMessage, contains('server'));
  });
}
