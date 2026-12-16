import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// One private, per-account photo source shared by every current-account
/// avatar in this app process. Other people's avatars never use this store.
class ProfilePhotoStore {
  ProfilePhotoStore({
    Future<Directory> Function()? applicationSupportDirectoryProvider,
  }) : _applicationSupportDirectoryProvider =
           applicationSupportDirectoryProvider ?? getApplicationSupportDirectory;

  static final ProfilePhotoStore instance = ProfilePhotoStore();

  final Future<Directory> Function() _applicationSupportDirectoryProvider;
  final Map<String, ValueNotifier<File?>> _photos = {};
  final Map<String, Future<void>> _loadsInFlight = {};

  ValueListenable<File?> listenableFor(String userID) {
    return _notifierFor(userID);
  }

  ValueNotifier<File?> _notifierFor(String userID) {
    return _photos.putIfAbsent(userID, () => ValueNotifier<File?>(null));
  }

  Future<Directory> _accountDirectory(String userID) async {
    final normalizedID = userID.trim();
    if (normalizedID.isEmpty) {
      throw ArgumentError.value(userID, 'userID', 'Must not be empty.');
    }

    final safeID = normalizedID.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final support = await _applicationSupportDirectoryProvider();
    final directory = Directory(
      '${support.path}${Platform.pathSeparator}'
      'FIXBACK${Platform.pathSeparator}'
      'profile_photos${Platform.pathSeparator}'
      '$safeID',
    );
    await directory.create(recursive: true);
    return directory;
  }

  Future<File?> loadPhoto(String userID) async {
    final existingLoad = _loadsInFlight[userID];
    if (existingLoad != null) {
      try {
        await existingLoad;
      } catch (_) {
        // The first caller already falls back to initials on storage errors.
      }
      return _notifierFor(userID).value;
    }

    final pendingLoad = _loadPhotoInternal(userID);
    _loadsInFlight[userID] = pendingLoad;
    try {
      await pendingLoad;
    } catch (_) {
      // Keep the avatar fallback when private local storage is unavailable.
    } finally {
      _loadsInFlight.remove(userID);
    }
    return _notifierFor(userID).value;
  }

  Future<void> _loadPhotoInternal(String userID) async {
    final directory = await _accountDirectory(userID);
    final active = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.jpg',
    );
    final pending = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending.jpg',
    );
    final committedMarker = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending_committed',
    );

    File? selected;
    if (await committedMarker.exists() && await pending.exists()) {
      try {
        selected = await pending.rename(active.path);
      } on FileSystemException {
        selected = pending;
      }
      try {
        if (await committedMarker.exists()) await committedMarker.delete();
      } on FileSystemException {
        // The active file remains valid even if marker cleanup is deferred.
      }
    } else {
      // A pending file without the committed marker belongs to an interrupted
      // or cancelled selection and must never become the visible profile photo.
      if (await pending.exists()) {
        await pending.delete();
      }
      if (await committedMarker.exists()) {
        await committedMarker.delete();
      }
      if (await active.exists()) selected = active;
    }

    _notifierFor(userID).value = selected;
  }

  Future<File> _pickerRequestMarker(String userID) async {
    final directory = await _accountDirectory(userID);
    return File(
      '${directory.path}${Platform.pathSeparator}profile_photo_picker_in_progress',
    );
  }

  Future<void> markPickerRequest(String userID) async {
    final marker = await _pickerRequestMarker(userID);
    await marker.writeAsString('pending', flush: true);
  }

  Future<bool> hasPendingPickerRequest(String userID) async {
    final marker = await _pickerRequestMarker(userID);
    return marker.exists();
  }

  Future<void> clearPickerRequest(String userID) async {
    final marker = await _pickerRequestMarker(userID);
    if (await marker.exists()) await marker.delete();
  }

  Future<File> stagePhoto(String userID, String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw FileSystemException('The selected photo is no longer available.');
    }

    final directory = await _accountDirectory(userID);
    final pending = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending.jpg',
    );
    final marker = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending_committed',
    );

    if (await marker.exists()) await marker.delete();
    if (await pending.exists()) await pending.delete();

    final staged = await source.copy(pending.path);
    if (await staged.length() == 0) {
      await staged.delete();
      throw FileSystemException('The selected photo is empty.');
    }
    return staged;
  }

  /// Marks the staged file as committed only after the backend accepts the
  /// cooldown, then atomically renames it within the same app-private folder.
  /// If rename fails, the committed marker lets the next launch recover it.
  void publishPhoto(String userID, File photo) {
    _notifierFor(userID).value = photo;
  }

  Future<File> activateStagedPhoto(String userID) async {
    final directory = await _accountDirectory(userID);
    final pending = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending.jpg',
    );
    final active = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.jpg',
    );
    final marker = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending_committed',
    );

    if (!await pending.exists()) {
      throw FileSystemException('The staged profile photo is missing.');
    }

    await marker.writeAsString('committed', flush: true);
    File saved;
    try {
      saved = await pending.rename(active.path);
    } on FileSystemException {
      // Keep both the pending file and committed marker so loadPhoto can
      // recover it later instead of reverting to the previous photo.
      _notifierFor(userID).value = pending;
      return pending;
    }

    try {
      if (await marker.exists()) await marker.delete();
    } on FileSystemException {
      // loadPhoto will clean up this marker on the next app launch.
    }
    _notifierFor(userID).value = saved;
    return saved;
  }

  Future<void> discardStagedPhoto(String userID) async {
    final directory = await _accountDirectory(userID);
    final pending = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending.jpg',
    );
    final marker = File(
      '${directory.path}${Platform.pathSeparator}profile_photo.pending_committed',
    );

    if (await marker.exists()) await marker.delete();
    if (await pending.exists()) await pending.delete();
  }
}