import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'profile_photo_store_backend.dart';

ProfilePhotoStoreBackend createProfilePhotoStoreBackend() {
  return FileProfilePhotoStoreBackend();
}

/// Keeps account photos in application-private storage on mobile and desktop.
class FileProfilePhotoStoreBackend implements ProfilePhotoStoreBackend {
  FileProfilePhotoStoreBackend({
    Future<Directory> Function()? applicationSupportDirectoryProvider,
  }) : _applicationSupportDirectoryProvider =
           applicationSupportDirectoryProvider ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _applicationSupportDirectoryProvider;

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

  Future<File> _file(String userID, String name) async {
    final directory = await _accountDirectory(userID);
    return File('${directory.path}${Platform.pathSeparator}$name');
  }

  @override
  Future<Uint8List?> loadPhoto(String userID) async {
    final active = await _file(userID, 'profile_photo.bin');
    final pending = await _file(userID, 'profile_photo.pending.bin');
    final committedMarker = await _file(
      userID,
      'profile_photo.pending_committed',
    );

    final hasPending = await pending.exists();
    final isCommitted = await committedMarker.exists();

    // Read photos written by the previous filesystem format. This keeps
    // existing native users' local avatar when upgrading from the .jpg store.
    if (!hasPending) {
      final legacyPending = await _file(userID, 'profile_photo.pending.jpg');
      if (isCommitted && await legacyPending.exists()) {
        final legacyBytes = await legacyPending.readAsBytes();
        await active.writeAsBytes(legacyBytes, flush: true);
        try {
          await legacyPending.delete();
          if (await committedMarker.exists()) {
            await committedMarker.delete();
          }
        } on FileSystemException {
          // The new active image is already durable; stale legacy files can
          // be cleaned during a later app update.
        }
        return legacyBytes;
      }
    }

    final backup = await _file(userID, 'profile_photo.previous.bin');
    if (hasPending && isCommitted) {
      var movedPrevious = false;
      try {
        if (await active.exists()) {
          if (await backup.exists()) await backup.delete();
          await active.rename(backup.path);
          movedPrevious = true;
        }
        await pending.rename(active.path);
      } on FileSystemException {
        if (movedPrevious && !await active.exists() && await backup.exists()) {
          try {
            await backup.rename(active.path);
          } on FileSystemException {
            // Keep the backup for the next recovery attempt.
          }
        }
        // Keep the committed marker until the pending file can be promoted.
        return await pending.readAsBytes();
      }
      try {
        if (await committedMarker.exists()) await committedMarker.delete();
      } on FileSystemException {
        // The active file is valid; clean the marker on the next load.
      }
      try {
        if (await backup.exists()) await backup.delete();
      } on FileSystemException {
        // A stale backup is harmless and will be removed on the next load.
      }
      return await active.readAsBytes();
    }

    if (hasPending) await pending.delete();
    if (isCommitted) await committedMarker.delete();
    if (!await active.exists() && await backup.exists()) {
      try {
        await backup.rename(active.path);
      } on FileSystemException {
        return await backup.readAsBytes();
      }
    } else if (await backup.exists()) {
      await backup.delete();
    }
    if (!await active.exists()) {
      final legacyActive = await _file(userID, 'profile_photo.jpg');
      if (await legacyActive.exists()) return legacyActive.readAsBytes();
      return null;
    }
    return active.readAsBytes();
  }

  @override
  Future<void> markPickerRequest(String userID) async {
    final marker = await _file(userID, 'profile_photo_picker_in_progress');
    await marker.writeAsString('pending', flush: true);
  }

  @override
  Future<bool> hasPendingPickerRequest(String userID) async {
    final marker = await _file(userID, 'profile_photo_picker_in_progress');
    return marker.exists();
  }

  @override
  Future<void> clearPickerRequest(String userID) async {
    final marker = await _file(userID, 'profile_photo_picker_in_progress');
    if (await marker.exists()) await marker.delete();
  }

  @override
  Future<void> stagePhoto(String userID, Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const FormatException('The selected photo is empty.');
    }

    final pending = await _file(userID, 'profile_photo.pending.bin');
    final marker = await _file(userID, 'profile_photo.pending_committed');

    if (await marker.exists()) await marker.delete();
    if (await pending.exists()) await pending.delete();
    await pending.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<Uint8List> activateStagedPhoto(String userID) async {
    final active = await _file(userID, 'profile_photo.bin');
    final pending = await _file(userID, 'profile_photo.pending.bin');
    final marker = await _file(userID, 'profile_photo.pending_committed');

    if (!await pending.exists()) {
      throw FileSystemException('The staged profile photo is missing.');
    }

    await marker.writeAsString('committed', flush: true);
    final backup = await _file(userID, 'profile_photo.previous.bin');
    var movedPrevious = false;
    try {
      if (await active.exists()) {
        if (await backup.exists()) await backup.delete();
        await active.rename(backup.path);
        movedPrevious = true;
      }
      await pending.rename(active.path);
    } on FileSystemException {
      // Preserve the committed pending image for recovery. Restore the prior
      // image only when promotion failed before the new active file appeared.
      if (movedPrevious && !await active.exists() && await backup.exists()) {
        try {
          await backup.rename(active.path);
        } on FileSystemException {
          // Keep the backup for the next recovery attempt.
        }
      }
      return pending.readAsBytes();
    }

    try {
      if (await marker.exists()) await marker.delete();
    } on FileSystemException {
      // loadPhoto will remove this marker after confirming the active file.
    }
    try {
      if (await backup.exists()) await backup.delete();
    } on FileSystemException {
      // The stale backup is harmless and will be removed on the next load.
    }
    return active.readAsBytes();
  }

  @override
  Future<void> discardStagedPhoto(String userID) async {
    final pending = await _file(userID, 'profile_photo.pending.bin');
    final marker = await _file(userID, 'profile_photo.pending_committed');

    if (await marker.exists()) await marker.delete();
    if (await pending.exists()) await pending.delete();
  }
}
