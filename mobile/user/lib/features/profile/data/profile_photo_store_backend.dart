import 'dart:typed_data';

/// Platform-specific persistence for one account's locally stored profile photo.
abstract interface class ProfilePhotoStoreBackend {
  Future<Uint8List?> loadPhoto(String userID);

  Future<void> markPickerRequest(String userID);

  Future<bool> hasPendingPickerRequest(String userID);

  Future<void> clearPickerRequest(String userID);

  Future<void> stagePhoto(String userID, Uint8List bytes);

  Future<Uint8List> activateStagedPhoto(String userID);

  Future<void> discardStagedPhoto(String userID);
}
