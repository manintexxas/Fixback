import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:image_picker/image_picker.dart';

/// Browser camera capture with an actual live preview.
/// Camera access requires a secure context (HTTPS or localhost) and permission.
class WebProfileCameraDialog extends StatefulWidget {
  const WebProfileCameraDialog({
    required this.cameras,
    super.key,
  });

  final List<CameraDescription> cameras;

  static Future<XFile?> show(BuildContext context) async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw const WebProfileCameraUnavailableException(
        'No available camera was found on this device.',
      );
    }

    final camera = cameras.firstWhere(
      (item) => item.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );

    return showDialog<XFile>(
      context: context,
      builder: (_) => WebProfileCameraDialog(cameras: [camera]),
    );
  }

  @override
  State<WebProfileCameraDialog> createState() => _WebProfileCameraDialogState();
}

class _WebProfileCameraDialogState extends State<WebProfileCameraDialog>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _isInitializing = true;
  bool _isCapturing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializeCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      final controller = _controller;
      _controller = null;
      if (controller != null) unawaited(controller.dispose());
      if (mounted) setState(() => _isInitializing = true);
      return;
    }

    if (state == AppLifecycleState.resumed &&
        _controller == null &&
        _errorMessage == null) {
      unawaited(_initializeCamera());
    }
  }

  Future<void> _initializeCamera() async {
    final previous = _controller;
    _controller = null;
    if (previous != null) {
      await previous.dispose();
    }

    if (!mounted) return;
    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    final controller = CameraController(
      widget.cameras.first,
      ResolutionPreset.high,
      enableAudio: false,
    );
    _controller = controller;

    try {
      await controller.initialize();
      if (!mounted || !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      setState(() => _isInitializing = false);
    } on CameraException catch (error) {
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = _messageForCameraError(error.code);
      });
    } catch (_) {
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {
        _isInitializing = false;
        _errorMessage =
            'The browser could not start the camera. Check camera permission and try again.';
      });
    }
  }

  String _messageForCameraError(String code) {
    final normalized = code.toLowerCase();
    if (normalized.contains('permission') || normalized.contains('denied')) {
      return 'Camera permission was denied. Allow camera access in your browser settings.';
    }
    if (normalized.contains('notavailable') ||
        normalized.contains('notfound') ||
        normalized.contains('no_device')) {
      return 'No available camera was found on this device.';
    }
    if (normalized.contains('secure') || normalized.contains('https')) {
      return 'Browser camera access requires HTTPS or localhost.';
    }
    return 'The browser could not start the camera. Check camera permission and try again.';
  }

  Future<void> _capturePhoto() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final photo = await controller.takePicture();
      if (!mounted) return;
      Navigator.of(context).pop(photo);
    } on CameraException catch (error) {
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _errorMessage = _messageForCameraError(error.code);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _errorMessage = 'The photo could not be captured. Please try again.';
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(520.0, math.max(0.0, screen.width - 40));
    final height = math.min(560.0, math.max(220.0, screen.height - 48));
    final controller = _controller;

    return Dialog(
      insetPadding: const EdgeInsets.all(FixbackSizes.space4),
      child: SizedBox(
        width: width,
        height: height,
        child: Padding(
          padding: const EdgeInsets.all(FixbackSizes.space4),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Take Photo',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close camera',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: FixbackSizes.space3),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
                  child: ColoredBox(
                    color: colors.surfaceContainer,
                    child: Center(
                      child: _isInitializing
                          ? const CircularProgressIndicator()
                          : _errorMessage != null
                              ? Padding(
                                  padding: const EdgeInsets.all(
                                    FixbackSizes.space4,
                                  ),
                                  child: Text(
                                    _errorMessage!,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                )
                              : controller != null &&
                                      controller.value.isInitialized
                                  ? CameraPreview(controller)
                                  : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: FixbackSizes.space3),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('CANCEL'),
                    ),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isInitializing
                          ? null
                          : _errorMessage != null
                              ? _initializeCamera
                              : _isCapturing
                                  ? null
                                  : _capturePhoto,
                      icon: _isCapturing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _errorMessage == null
                                  ? Icons.camera_alt_outlined
                                  : Icons.refresh_rounded,
                            ),
                      label: Text(
                        _errorMessage == null ? 'CAPTURE' : 'RETRY',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WebProfileCameraUnavailableException implements Exception {
  const WebProfileCameraUnavailableException(this.message);

  final String message;
}
