import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'profile_photo_store_backend.dart';
import 'profile_photo_store_backend_stub.dart'
    if (dart.library.io) 'profile_photo_store_backend_io.dart'
    if (dart.library.js_interop) 'profile_photo_store_backend_web.dart'
    as platform_backend;

/// Shared per-account photo state. Bytes are persisted by a platform backend:
/// app-private files on IO platforms and IndexedDB in browsers.
class ProfilePhotoStore {
  ProfilePhotoStore({ProfilePhotoStoreBackend? backend})
      : _backend = backend ?? platform_backend.createProfilePhotoStoreBackend();

  static final ProfilePhotoStore instance = ProfilePhotoStore();

  final ProfilePhotoStoreBackend _backend;
  final Map<String, ValueNotifier<Uint8List?>> _photos = {};
  final Map<String, Future<Uint8List?>> _loadsInFlight = {};

  ValueListenable<Uint8List?> listenableFor(String userID) {
    return _notifierFor(userID);
  }

  ValueNotifier<Uint8List?> _notifierFor(String userID) {
    return _photos.putIfAbsent(userID, () => ValueNotifier<Uint8List?>(null));
  }

  Future<Uint8List?> loadPhoto(String userID) {
    final existingLoad = _loadsInFlight[userID];
    if (existingLoad != null) return existingLoad;

    final pendingLoad = _loadPhotoInternal(userID);
    _loadsInFlight[userID] = pendingLoad;
    return pendingLoad.whenComplete(() {
      if (identical(_loadsInFlight[userID], pendingLoad)) {
        _loadsInFlight.remove(userID);
      }
    });
  }

  Future<Uint8List?> _loadPhotoInternal(String userID) async {
    final bytes = await _backend.loadPhoto(userID);
    _notifierFor(userID).value =
        bytes == null ? null : Uint8List.fromList(bytes);
    return _notifierFor(userID).value;
  }

  Future<void> markPickerRequest(String userID) {
    return _backend.markPickerRequest(userID);
  }

  Future<bool> hasPendingPickerRequest(String userID) {
    return _backend.hasPendingPickerRequest(userID);
  }

  Future<void> clearPickerRequest(String userID) {
    return _backend.clearPickerRequest(userID);
  }

  Future<Uint8List> stagePhoto(String userID, Uint8List bytes) async {
    if (userID.trim().isEmpty) {
      throw ArgumentError.value(userID, 'userID', 'Must not be empty.');
    }
    if (bytes.isEmpty) {
      throw const FormatException('The selected photo is empty.');
    }
    final staged = Uint8List.fromList(bytes);
    await _backend.stagePhoto(userID, staged);
    return staged;
  }

  void publishPhoto(String userID, Uint8List photo) {
    _notifierFor(userID).value = Uint8List.fromList(photo);
  }

  Future<Uint8List> activateStagedPhoto(String userID) async {
    final bytes = await _backend.activateStagedPhoto(userID);
    final active = Uint8List.fromList(bytes);
    _notifierFor(userID).value = active;
    return active;
  }

  Future<void> discardStagedPhoto(String userID) async {
    await _backend.discardStagedPhoto(userID);
  }
}
