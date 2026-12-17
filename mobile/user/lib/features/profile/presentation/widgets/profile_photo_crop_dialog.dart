import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:user/core/media/photo_adjustment_dialog.dart';

/// Compatibility facade for the existing Profile avatar crop flow.
/// The shared editor lives in core/media and defaults to a square crop.
class ProfilePhotoCropDialog {
  const ProfilePhotoCropDialog._();

  static Future<Uint8List?> show(
    BuildContext context,
    Uint8List photoBytes,
  ) {
    return PhotoAdjustmentDialog.show(
      context,
      photoBytes,
      aspectRatio: 1,
    );
  }

  static Future<Uint8List> cropToSquare(Uint8List photoBytes) {
    return PhotoAdjustmentDialog.cropToSquare(photoBytes);
  }
}
