import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

/// A local-only crop editor. The adjusted preview is encoded as PNG.
/// Callers should retain the untouched source bytes separately for evidence.
class PhotoAdjustmentDialog extends StatefulWidget {
  const PhotoAdjustmentDialog({
    required this.photoBytes,
    this.aspectRatio = 1,
    super.key,
  });

  final Uint8List photoBytes;

  /// Crop viewport ratio expressed as width / height.
  final double aspectRatio;

  static Future<Uint8List?> show(
    BuildContext context,
    Uint8List photoBytes, {
    double aspectRatio = 1,
  }) {
    if (!aspectRatio.isFinite || aspectRatio <= 0) {
      throw ArgumentError.value(aspectRatio, 'aspectRatio');
    }

    return showDialog<Uint8List>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PhotoAdjustmentDialog(
        photoBytes: photoBytes,
        aspectRatio: aspectRatio,
      ),
    );
  }

  static Future<Uint8List> cropToSquare(Uint8List photoBytes) {
    return cropToAspectRatio(photoBytes, aspectRatio: 1);
  }

  static Future<Uint8List> cropToAspectRatio(
    Uint8List photoBytes, {
    required double aspectRatio,
  }) async {
    if (!aspectRatio.isFinite || aspectRatio <= 0) {
      throw ArgumentError.value(aspectRatio, 'aspectRatio');
    }

    final image = await _decodePhoto(photoBytes);
    try {
      final sourceWidth = image.width.toDouble();
      final sourceHeight = image.height.toDouble();
      final sourceRatio = sourceWidth / sourceHeight;
      late final Rect sourceRect;

      if (sourceRatio > aspectRatio) {
        final cropWidth = sourceHeight * aspectRatio;
        sourceRect = Rect.fromLTWH(
          (sourceWidth - cropWidth) / 2,
          0,
          cropWidth,
          sourceHeight,
        );
      } else {
        final cropHeight = sourceWidth / aspectRatio;
        sourceRect = Rect.fromLTWH(
          0,
          (sourceHeight - cropHeight) / 2,
          sourceWidth,
          cropHeight,
        );
      }

      return _renderCrop(image, sourceRect);
    } finally {
      image.dispose();
    }
  }

  static Future<ui.Image> _decodePhoto(Uint8List photoBytes) async {
    if (photoBytes.isEmpty) {
      throw const FormatException('The selected photo is empty.');
    }

    final codec = await ui.instantiateImageCodec(photoBytes);
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  static Future<Uint8List> _renderCrop(
    ui.Image source,
    Rect sourceRect, {
    int outputWidth = 1600,
    int? outputHeight,
  }) async {
    final resolvedHeight = outputHeight ??
        (outputWidth / (sourceRect.width / sourceRect.height)).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..filterQuality = FilterQuality.high;

    canvas.drawImageRect(
      source,
      sourceRect,
      Rect.fromLTWH(
        0,
        0,
        outputWidth.toDouble(),
        resolvedHeight.toDouble(),
      ),
      paint,
    );

    final picture = recorder.endRecording();
    try {
      final output = await picture.toImage(outputWidth, resolvedHeight);
      try {
        final data = await output.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          throw StateError('The adjusted image could not be encoded.');
        }
        return Uint8List.fromList(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      } finally {
        output.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  @override
  State<PhotoAdjustmentDialog> createState() => _PhotoAdjustmentDialogState();
}

class _PhotoAdjustmentDialogState extends State<PhotoAdjustmentDialog> {
  ui.Image? _sourceImage;
  bool _isLoading = true;
  bool _isExporting = false;
  String? _errorMessage;

  double _zoom = 1;
  Offset _offset = Offset.zero;
  double _gestureZoom = 1;
  Offset _gestureOffset = Offset.zero;
  Offset _gestureStartFocalPoint = Offset.zero;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPhoto());
  }

  Future<void> _loadPhoto() async {
    try {
      final image = await PhotoAdjustmentDialog._decodePhoto(widget.photoBytes);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _sourceImage = image;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'This image could not be opened. Choose another photo.';
      });
    }
  }

  @override
  void dispose() {
    _sourceImage?.dispose();
    super.dispose();
  }

  double _baseScale(ui.Image image, Size cropSize) {
    return math.max(
      cropSize.width / image.width,
      cropSize.height / image.height,
    );
  }

  void _onScaleStart(ScaleStartDetails details) {
    _gestureZoom = _zoom;
    _gestureOffset = _offset;
    _gestureStartFocalPoint = details.focalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size cropSize) {
    // focalPointDelta is only the movement since the previous pointer event.
    // Calculate from the gesture's starting focal point so every drag update
    // accumulates instead of snapping back to the first offset.
    final gestureTranslation =
        details.focalPoint - _gestureStartFocalPoint;

    _setTransform(
      zoom: _gestureZoom * details.scale,
      offset: _gestureOffset + gestureTranslation,
      cropSize: cropSize,
    );
  }

  void _handlePointerSignal(PointerSignalEvent event, Size cropSize) {
    if (event is! PointerScrollEvent || _sourceImage == null || _isExporting) {
      return;
    }

    final factor = event.scrollDelta.dy > 0 ? 0.9 : 1.1;
    _setTransform(
      zoom: _zoom * factor,
      offset: _offset,
      cropSize: cropSize,
    );
  }

  void _setTransform({
    required double zoom,
    required Offset offset,
    required Size cropSize,
  }) {
    final image = _sourceImage;
    if (image == null) return;

    final nextZoom = zoom.clamp(1.0, 6.0).toDouble();
    final baseScale = _baseScale(image, cropSize);
    final displayWidth = image.width * baseScale * nextZoom;
    final displayHeight = image.height * baseScale * nextZoom;
    final maxOffsetX = math.max(0.0, (displayWidth - cropSize.width) / 2);
    final maxOffsetY = math.max(0.0, (displayHeight - cropSize.height) / 2);

    setState(() {
      _zoom = nextZoom;
      _offset = Offset(
        offset.dx.clamp(-maxOffsetX, maxOffsetX).toDouble(),
        offset.dy.clamp(-maxOffsetY, maxOffsetY).toDouble(),
      );
    });
  }

  void _resetCrop() {
    setState(() {
      _zoom = 1;
      _offset = Offset.zero;
    });
  }

  Future<void> _usePhoto(Size cropSize) async {
    final image = _sourceImage;
    if (image == null ||
        _isExporting ||
        cropSize.width <= 0 ||
        cropSize.height <= 0) {
      return;
    }

    setState(() {
      _isExporting = true;
      _errorMessage = null;
    });

    try {
      final effectiveScale = _baseScale(image, cropSize) * _zoom;
      final sourceWidth = cropSize.width / effectiveScale;
      final sourceHeight = cropSize.height / effectiveScale;
      final maxLeft = math.max(0.0, image.width - sourceWidth);
      final maxTop = math.max(0.0, image.height - sourceHeight);
      final left = ((image.width - sourceWidth) / 2 -
              _offset.dx / effectiveScale)
          .clamp(0.0, maxLeft)
          .toDouble();
      final top = ((image.height - sourceHeight) / 2 -
              _offset.dy / effectiveScale)
          .clamp(0.0, maxTop)
          .toDouble();

      final adjusted = await PhotoAdjustmentDialog._renderCrop(
        image,
        Rect.fromLTWH(left, top, sourceWidth, sourceHeight),
      );

      if (!mounted) return;
      Navigator.of(context).pop(adjusted);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _errorMessage = 'The crop could not be saved. Please try again.';
      });
    }
  }

  Widget _buildCropViewport({
    required ui.Image image,
    required Size cropSize,
    required FixbackColors colors,
  }) {
    final scale = _baseScale(image, cropSize) * _zoom;
    final width = image.width * scale;
    final height = image.height * scale;

    return ClipRRect(
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      child: ColoredBox(
        color: Colors.black,
        child: Listener(
          onPointerSignal: (event) => _handlePointerSignal(event, cropSize),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            trackpadScrollCausesScale: true,
            onScaleStart: _onScaleStart,
            onScaleUpdate: (details) => _onScaleUpdate(details, cropSize),
            child: SizedBox(
              width: cropSize.width,
              height: cropSize.height,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                    left: (cropSize.width - width) / 2 + _offset.dx,
                    top: (cropSize.height - height) / 2 + _offset.dy,
                    width: width,
                    height: height,
                    child: RawImage(
                      key: const ValueKey('photo-adjustment-image'),
                      image: image,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: colors.info,
                            width: 2,
                          ),
                          borderRadius: BorderRadius.circular(
                            FixbackSizes.radiusMedium,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(440.0, math.max(0.0, screen.width - 32));
    final height = math.min(640.0, math.max(0.0, screen.height - 32));
    final image = _sourceImage;

    return Dialog(
      insetPadding: const EdgeInsets.all(FixbackSizes.space4),
      child: SizedBox(
        width: width,
        height: height,
        child: Padding(
          padding: const EdgeInsets.all(FixbackSizes.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Adjust Photo',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close photo editor',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space1),
              Text(
                _errorMessage ??
                    'Drag to reposition. Pinch or scroll to zoom.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _errorMessage == null
                      ? colors.textSecondary
                      : theme.colorScheme.error,
                ),
              ),
              const SizedBox(height: FixbackSizes.space3),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const footerHeight = 44.0;
                    final availableWidth = constraints.maxWidth;
                    final availableHeight = math.max(
                      0.0,
                      constraints.maxHeight -
                          footerHeight -
                          FixbackSizes.space3,
                    );
                    final cropWidth = math.min(
                      availableWidth,
                      availableHeight * widget.aspectRatio,
                    );
                    final cropSize = Size(
                      cropWidth,
                      cropWidth / widget.aspectRatio,
                    );

                    return Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: _isLoading || image == null
                                ? const CircularProgressIndicator()
                                : _buildCropViewport(
                                    image: image,
                                    cropSize: cropSize,
                                    colors: colors,
                                  ),
                          ),
                        ),
                        const SizedBox(height: FixbackSizes.space3),
                        Row(
                          children: [
                            TextButton.icon(
                              onPressed: image == null || _isExporting
                                  ? null
                                  : _resetCrop,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('RESET'),
                            ),
                            const Spacer(),
                            SizedBox(
                              height: footerHeight,
                              child: FilledButton(
                                onPressed: image == null ||
                                        _isLoading ||
                                        _isExporting ||
                                        _errorMessage != null
                                    ? null
                                                    : () => _usePhoto(cropSize),
                                child: _isExporting
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Text('USE PHOTO'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
