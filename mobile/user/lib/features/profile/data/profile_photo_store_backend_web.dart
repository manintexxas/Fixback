import 'dart:typed_data';

import 'package:idb_shim/idb.dart';
import 'package:idb_shim/idb_browser.dart';

import 'profile_photo_store_backend.dart';

ProfilePhotoStoreBackend createProfilePhotoStoreBackend() {
  return IndexedDbProfilePhotoStoreBackend();
}

/// Stores image bytes in browser IndexedDB, isolated by authenticated user ID.
class IndexedDbProfilePhotoStoreBackend implements ProfilePhotoStoreBackend {
  IndexedDbProfilePhotoStoreBackend({IdbFactory? factory})
      : _factory = factory ?? idbFactoryWeb;

  static const String _databaseName = 'fixback_profile_photos';
  static const String _storeName = 'profile_photos';

  final IdbFactory _factory;
  Future<Database>? _databaseFuture;

  Future<Database> get _database {
    return _databaseFuture ??= _factory.open(
      _databaseName,
      version: 1,
      onUpgradeNeeded: (event) {
        if (event.oldVersion < 1) {
          event.database.createObjectStore(_storeName);
        }
      },
    );
  }

  Map<String, Object?> _recordFrom(Object? value) {
    if (value is Map) return Map<String, Object?>.from(value);
    return <String, Object?>{};
  }

  Uint8List? _bytesFrom(Object? value) {
    if (value is Uint8List) return Uint8List.fromList(value);
    if (value is List<int>) return Uint8List.fromList(value);
    return null;
  }

  @override
  Future<Uint8List?> loadPhoto(String userID) async {
    final database = await _database;
    final transaction = database.transaction(_storeName, idbModeReadWrite);
    final store = transaction.objectStore(_storeName);
    final record = _recordFrom(await store.getObject(userID));

    var active = _bytesFrom(record['active']);
    final pending = _bytesFrom(record['pending']);

    if (pending != null && record['committed'] == true) {
      active = pending;
      record['active'] = active;
      record.remove('pending');
      record['committed'] = false;
      await store.put(record, userID);
    } else if (pending != null || record['committed'] == true) {
      record.remove('pending');
      record['committed'] = false;
      await store.put(record, userID);
    }

    await transaction.completed;
    return active == null ? null : Uint8List.fromList(active);
  }

  @override
  Future<void> markPickerRequest(String userID) async {
    final database = await _database;
    final transaction = database.transaction(_storeName, idbModeReadWrite);
    final store = transaction.objectStore(_storeName);
    final record = _recordFrom(await store.getObject(userID));
    record['pickerRequest'] = true;
    await store.put(record, userID);
    await transaction.completed;
  }

  @override
  Future<bool> hasPendingPickerRequest(String userID) async {
    final database = await _database;
    final transaction = database.transaction(_storeName, idbModeReadOnly);
    final record = _recordFrom(
      await transaction.objectStore(_storeName).getObject(userID),
    );
    await transaction.completed;
    return record['pickerRequest'] == true;
  }

  @override
  Future<void> clearPickerRequest(String userID) async {
    final database = await _database;
    final transaction = database.transaction(_storeName, idbModeReadWrite);
    final store = transaction.objectStore(_storeName);
    final record = _recordFrom(await store.getObject(userID));
    record['pickerRequest'] = false;
    await store.put(record, userID);
    await transaction.completed;
  }

  @override
  Future<void> stagePhoto(String userID, Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const FormatException('The selected photo is empty.');
    }

    final database = await _database;
    final transaction = database.transaction(_storeName, idbModeReadWrite);
    final store = transaction.objectStore(_storeName);
    final record = _recordFrom(await store.getObject(userID));
    record['pending'] = Uint8List.fromList(bytes);
    record['committed'] = false;
    await store.put(record, userID);
    await transaction.completed;
  }

  @override
  Future<Uint8List> activateStagedPhoto(String userID) async {
    final database = await _database;

    // Commit intent separately so a failed promotion can be recovered by
    // loadPhoto() after the browser or tab is restarted.
    final commitTransaction = database.transaction(
      _storeName,
      idbModeReadWrite,
    );
    final commitStore = commitTransaction.objectStore(_storeName);
    final commitRecord = _recordFrom(
      await commitStore.getObject(userID),
    );
    final stagedBytes = _bytesFrom(commitRecord['pending']);

    if (stagedBytes == null || stagedBytes.isEmpty) {
      await commitTransaction.completed;
      throw StateError('The staged profile photo is missing.');
    }

    commitRecord['committed'] = true;
    await commitStore.put(commitRecord, userID);
    await commitTransaction.completed;

    final promoteTransaction = database.transaction(
      _storeName,
      idbModeReadWrite,
    );
    final promoteStore = promoteTransaction.objectStore(_storeName);
    final promoteRecord = _recordFrom(
      await promoteStore.getObject(userID),
    );
    final pending = _bytesFrom(promoteRecord['pending']);

    if (pending == null || pending.isEmpty) {
      await promoteTransaction.completed;
      throw StateError('The committed profile photo is missing.');
    }

    promoteRecord['active'] = pending;
    promoteRecord.remove('pending');
    promoteRecord['committed'] = false;
    await promoteStore.put(promoteRecord, userID);
    await promoteTransaction.completed;
    return Uint8List.fromList(pending);
  }

  @override
  Future<void> discardStagedPhoto(String userID) async {
    final database = await _database;
    final transaction = database.transaction(_storeName, idbModeReadWrite);
    final store = transaction.objectStore(_storeName);
    final record = _recordFrom(await store.getObject(userID));
    record.remove('pending');
    record['committed'] = false;
    await store.put(record, userID);
    await transaction.completed;
  }
}
