import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:user/features/profile/presentation/widgets/profile_photo_crop_dialog.dart';

void main() {
  group('ProfilePhotoCropDialog.cropToSquare', () {
    test('center-crops a landscape photo to a 1:1 PNG', () async {
      final source = await _createPng(640, 320);

      final cropped = await ProfilePhotoCropDialog.cropToSquare(source);
      final codec = await ui.instantiateImageCodec(cropped);
      final frame = await codec.getNextFrame();

      expect(frame.image.width, 1024);
      expect(frame.image.height, 1024);

      frame.image.dispose();
      codec.dispose();
    });

    test('center-crops a portrait photo to a 1:1 PNG', () async {
      final source = await _createPng(320, 640);

      final cropped = await ProfilePhotoCropDialog.cropToSquare(source);
      final codec = await ui.instantiateImageCodec(cropped);
      final frame = await codec.getNextFrame();

      expect(frame.image.width, 1024);
      expect(frame.image.height, 1024);

      frame.image.dispose();
      codec.dispose();
    });
  });
}

Future<Uint8List> _createPng(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF336699),
  );

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Test image could not be encoded.');
      return Uint8List.fromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
