import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/profile/data/profile_photo_store.dart';

void main() {
  late Directory temporaryDirectory;
  late ProfilePhotoStore store;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'fixback-profile-photo-test-',
    );
    store = ProfilePhotoStore(
      applicationSupportDirectoryProvider: () async => temporaryDirectory,
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('staged photo is not visible until the server-side change is accepted',
      () async {
    final source = File('${temporaryDirectory.path}/source.jpg');
    await source.writeAsBytes([1, 2, 3, 4]);

    await store.stagePhoto('user-a', source.path);
    expect(store.listenableFor('user-a').value, isNull);

    await store.discardStagedPhoto('user-a');
    expect(await store.loadPhoto('user-a'), isNull);
  });

  test('activates a confirmed photo and keeps it scoped to its user ID', () async {
    final source = File('${temporaryDirectory.path}/source.jpg');
    await source.writeAsBytes([5, 6, 7, 8]);

    await store.stagePhoto('user-a', source.path);
    final active = await store.activateStagedPhoto('user-a');

    expect(await active.exists(), isTrue);
    expect(store.listenableFor('user-a').value?.path, active.path);
    expect((await store.loadPhoto('user-a'))?.path, active.path);
    expect(await store.loadPhoto('user-b'), isNull);
  });

  test('recovers a committed pending photo after an interrupted rename', () async {
    final userDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}'
      'FIXBACK${Platform.pathSeparator}'
      'profile_photos${Platform.pathSeparator}'
      'user-a',
    );
    await userDirectory.create(recursive: true);

    final pending = File(
      '${userDirectory.path}${Platform.pathSeparator}'
      'profile_photo.pending.jpg',
    );
    final marker = File(
      '${userDirectory.path}${Platform.pathSeparator}'
      'profile_photo.pending_committed',
    );
    await pending.writeAsBytes([9, 10, 11, 12]);
    await marker.writeAsString('committed');

    final reloadedStore = ProfilePhotoStore(
      applicationSupportDirectoryProvider: () async => temporaryDirectory,
    );
    final recovered = await reloadedStore.loadPhoto('user-a');

    expect(recovered, isNotNull);
    expect(await recovered!.exists(), isTrue);
    expect(recovered.path, isNot(pending.path));
  });
}