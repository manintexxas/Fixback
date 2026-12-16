import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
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

  group('ProfilePhotoCropDialog gestures', () {
    testWidgets('mouse drag accumulates photo translation', (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final source = await _createPng(640, 320);
      await tester.pumpWidget(
        MaterialApp(
          theme: FixbackTheme.light,
          home: Scaffold(
            body: ProfilePhotoCropDialog(photoBytes: source),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final imageFinder = find.byKey(
        const ValueKey('profile-photo-crop-image'),
      );
      expect(imageFinder, findsOneWidget);
      final before = tester.getRect(imageFinder);

      final center = tester.getCenter(imageFinder);
      final drag = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await drag.moveBy(const Offset(48, 0));
      await tester.pump();
      await drag.moveBy(const Offset(32, 0));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();

      final after = tester.getRect(imageFinder);
      expect(after.left - before.left, closeTo(80, 1));
    });

    testWidgets('two-finger pinch zooms the crop image', (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final source = await _createPng(640, 320);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfilePhotoCropDialog(photoBytes: source),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final imageFinder = find.byKey(
        const ValueKey('profile-photo-crop-image'),
      );
      expect(imageFinder, findsOneWidget);
      final before = tester.getRect(imageFinder);
      final center = tester.getCenter(imageFinder);

      final firstFinger = await tester.startGesture(
        center + const Offset(-24, 0),
        pointer: 1,
        kind: PointerDeviceKind.touch,
      );
      final secondFinger = await tester.startGesture(
        center + const Offset(24, 0),
        pointer: 2,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump();

      await firstFinger.moveTo(center + const Offset(-48, 0));
      await secondFinger.moveTo(center + const Offset(48, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await firstFinger.up();
      await secondFinger.up();
      await tester.pumpAndSettle();

      final after = tester.getRect(imageFinder);
      expect(after.width, greaterThan(before.width * 1.5));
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
