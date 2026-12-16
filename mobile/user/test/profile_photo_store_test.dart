import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/profile/data/profile_photo_store.dart';
import 'package:user/features/profile/data/profile_photo_store_backend_io.dart';

void main() {
  late Directory temporaryDirectory;
  late ProfilePhotoStore store;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'fixback-profile-photo-test-',
    );
    store = ProfilePhotoStore(
      backend: FileProfilePhotoStoreBackend(
        applicationSupportDirectoryProvider: () async => temporaryDirectory,
      ),
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('staged photo stays hidden until server confirmation', () async {
    final sourceBytes = Uint8List.fromList([1, 2, 3, 4]);

    final staged = await store.stagePhoto('user-a', sourceBytes);

    expect(staged, sourceBytes);
    expect(store.listenableFor('user-a').value, isNull);

    await store.discardStagedPhoto('user-a');
    expect(await store.loadPhoto('user-a'), isNull);
  });

  test('confirmed photo persists and remains isolated by user ID', () async {
    final sourceBytes = Uint8List.fromList([5, 6, 7, 8]);

    await store.stagePhoto('user-a', sourceBytes);
    final active = await store.activateStagedPhoto('user-a');

    expect(active, sourceBytes);
    expect(store.listenableFor('user-a').value, sourceBytes);
    expect(await store.loadPhoto('user-a'), sourceBytes);
    expect(await store.loadPhoto('user-b'), isNull);
  });

  test('cancelling a replacement preserves the previous active photo',
      () async {
    final firstPhoto = Uint8List.fromList([1, 3, 5]);
    final secondPhoto = Uint8List.fromList([2, 4, 6]);

    await store.stagePhoto('user-a', firstPhoto);
    await store.activateStagedPhoto('user-a');

    await store.stagePhoto('user-a', secondPhoto);
    await store.discardStagedPhoto('user-a');

    expect(await store.loadPhoto('user-a'), firstPhoto);
  });

  test('recovers a committed pending photo after interrupted promotion',
      () async {
    final userDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}'
      'FIXBACK${Platform.pathSeparator}'
      'profile_photos${Platform.pathSeparator}'
      'user-a',
    );
    await userDirectory.create(recursive: true);

    final pending = File(
      '${userDirectory.path}${Platform.pathSeparator}'
      'profile_photo.pending.bin',
    );
    final marker = File(
      '${userDirectory.path}${Platform.pathSeparator}'
      'profile_photo.pending_committed',
    );
    final expected = Uint8List.fromList([9, 10, 11, 12]);
    await pending.writeAsBytes(expected);
    await marker.writeAsString('committed');

    final reloadedStore = ProfilePhotoStore(
      backend: FileProfilePhotoStoreBackend(
        applicationSupportDirectoryProvider: () async => temporaryDirectory,
      ),
    );
    final recovered = await reloadedStore.loadPhoto('user-a');

    expect(recovered, expected);
    expect(await File(
      '${userDirectory.path}${Platform.pathSeparator}'
      'profile_photo.bin',
    ).exists(), isTrue);
    expect(await pending.exists(), isFalse);
  });

  test('reads a photo stored by the previous native file format', () async {
    final userDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}'
      'FIXBACK${Platform.pathSeparator}'
      'profile_photos${Platform.pathSeparator}'
      'user-legacy',
    );
    await userDirectory.create(recursive: true);

    final legacyPhoto = File(
      '${userDirectory.path}${Platform.pathSeparator}profile_photo.jpg',
    );
    final expected = Uint8List.fromList([13, 17, 19, 23]);
    await legacyPhoto.writeAsBytes(expected);

    final reloadedStore = ProfilePhotoStore(
      backend: FileProfilePhotoStoreBackend(
        applicationSupportDirectoryProvider: () async => temporaryDirectory,
      ),
    );

    expect(await reloadedStore.loadPhoto('user-legacy'), expected);
  });

  test('picker intent marker is account-scoped and can be cleared', () async {
    await store.markPickerRequest('user-a');

    expect(await store.hasPendingPickerRequest('user-a'), isTrue);
    expect(await store.hasPendingPickerRequest('user-b'), isFalse);

    await store.clearPickerRequest('user-a');
    expect(await store.hasPendingPickerRequest('user-a'), isFalse);
  });
}
