import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_memory.dart';
import 'package:user/features/profile/data/profile_photo_store.dart';
import 'package:user/features/profile/data/profile_photo_store_backend_web.dart';

void main() {
  late ProfilePhotoStore store;
  late IndexedDbProfilePhotoStoreBackend backend;

  setUp(() {
    final factory = newIdbFactoryMemory();
    backend = IndexedDbProfilePhotoStoreBackend(factory: factory);
    store = ProfilePhotoStore(backend: backend);
  });

  test('IndexedDB backend persists bytes after a store is recreated', () async {
    final expected = Uint8List.fromList([4, 8, 15, 16, 23, 42]);

    await store.stagePhoto('account-a', expected);
    expect(store.listenableFor('account-a').value, isNull);

    final committed = await store.activateStagedPhoto('account-a');
    expect(committed, expected);

    final reloadedStore = ProfilePhotoStore(backend: backend);
    expect(await reloadedStore.loadPhoto('account-a'), expected);
    expect(await reloadedStore.loadPhoto('account-b'), isNull);
  });

  test('discarding an uncommitted browser selection leaves no active photo',
      () async {
    await store.stagePhoto('account-a', Uint8List.fromList([1, 2, 3]));
    await store.discardStagedPhoto('account-a');

    final reloadedStore = ProfilePhotoStore(backend: backend);
    expect(await reloadedStore.loadPhoto('account-a'), isNull);
  });

  test('IndexedDB picker marker remains isolated per account', () async {
    await store.markPickerRequest('account-a');

    expect(await store.hasPendingPickerRequest('account-a'), isTrue);
    expect(await store.hasPendingPickerRequest('account-b'), isFalse);

    await store.clearPickerRequest('account-a');
    expect(await store.hasPendingPickerRequest('account-a'), isFalse);
  });
}
