import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/core/location/photo_capture_location_service.dart';

class PhotoCaptureResult {
  const PhotoCaptureResult({
    required this.bytes,
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.gpsFixAtUtc,
    required this.capturedAtUtc,
  });

  final Uint8List bytes;
  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime gpsFixAtUtc;
  final DateTime capturedAtUtc;
}

/// In-app camera. A photo cannot be captured without a fresh, accurate GPS fix.
class PhotoCapturePage extends StatefulWidget {
  const PhotoCapturePage({super.key});

  @override
  State<PhotoCapturePage> createState() => _PhotoCapturePageState();
}

class _PhotoCapturePageState extends State<PhotoCapturePage>
    with WidgetsBindingObserver {
  final PhotoCaptureLocationService _locationService =
      PhotoCaptureLocationService();

  CameraController? _cameraController;
  StreamSubscription<PhotoCaptureLocationFix>? _locationSubscription;
  Timer? _freshnessTimer;

  PhotoCaptureLocationFix? _latestFix;
  bool _isInitializing = true;
  bool _isCapturing = false;
  bool _isDisposed = false;
  String? _errorMessage;

  bool get _canCapture {
    final controller = _cameraController;
    final fix = _latestFix;
    return !_isInitializing &&
        !_isCapturing &&
        controller != null &&
        controller.value.isInitialized &&
        fix != null &&
        fix.isUsableAt(DateTime.now());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _freshnessTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (mounted) setState(() {});
      },
    );
    unawaited(_initializeCapture());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_releaseCameraAndLocation());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_initializeCapture());
    }
  }

  Future<void> _initializeCapture() async {
    if (!mounted || _isDisposed || _isInitializing) return;

    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    try {
      final fix = await _locationService.acquireInitialFix();
      if (!mounted || _isDisposed) return;
      _latestFix = fix;

      await _locationSubscription?.cancel();
      _locationSubscription = _locationService.watch().listen(
        (position) {
          if (!mounted || _isDisposed) return;
          setState(() => _latestFix = position);
        },
        onError: (Object _) {
          if (!mounted || _isDisposed) return;
          setState(() {
            _errorMessage =
                'GPS updates are unavailable. Retry before taking a photo.';
          });
        },
      );

      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw const CameraException(
          'NoCamera',
          'No camera is available on this device.',
        );
      }

      final selectedCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        selectedCamera,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await controller.initialize();

      if (!mounted || _isDisposed) {
        await controller.dispose();
        return;
      }

      setState(() {
        _cameraController = controller;
        _isInitializing = false;
        _errorMessage = null;
      });
    } on PhotoCaptureLocationException catch (error) {
      if (!mounted || _isDisposed) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = error.message;
      });
    } on CameraException catch (error) {
      if (!mounted || _isDisposed) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = _cameraErrorMessage(error);
      });
    } catch (_) {
      if (!mounted || _isDisposed) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Unable to initialize the camera. Please try again.';
      });
    }
  }

  String _cameraErrorMessage(CameraException error) {
    if (error.code.toLowerCase().contains('denied')) {
      return 'Camera permission is required to take a photo.';
    }
    if (error.code == 'NoCamera') {
      return 'No camera is available on this device.';
    }
    return 'Unable to open the camera. Please try again.';
  }

  Future<void> _releaseCameraAndLocation() async {
    final controller = _cameraController;
    _cameraController = null;
    await _locationSubscription?.cancel();
    _locationSubscription = null;
    if (controller != null) {
      await controller.dispose();
    }
    if (mounted && !_isDisposed) {
      setState(() {
        _isInitializing = false;
        _latestFix = null;
      });
    }
  }

  Future<void> _capture() async {
    final controller = _cameraController;
    final fix = _latestFix;
    final capturedAt = DateTime.now().toUtc();

    if (controller == null ||
        fix == null ||
        !fix.isUsableAt(capturedAt) ||
        !_canCapture) {
      return;
    }

    setState(() => _isCapturing = true);

    try {
      final image = await controller.takePicture();
      final bytes = await image.readAsBytes();
      if (!mounted || _isDisposed) return;

      Navigator.of(context).pop(
        PhotoCaptureResult(
          bytes: bytes,
          latitude: fix.latitude,
          longitude: fix.longitude,
          accuracyMeters: fix.accuracyMeters,
          gpsFixAtUtc: fix.timestampUtc,
          capturedAtUtc: capturedAt,
        ),
      );
    } catch (_) {
      if (!mounted || _isDisposed) return;
      setState(() {
        _isCapturing = false;
        _errorMessage = 'Unable to capture the photo. Please try again.';
      });
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _freshnessTimer?.cancel();
    unawaited(_locationSubscription?.cancel());
    _cameraController?.dispose();
    _cameraController = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _cameraController;
    final fix = _latestFix;
    final fixIsUsable = fix?.isUsableAt(DateTime.now()) ?? false;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Take Photo'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (controller != null && controller.value.isInitialized)
              Center(child: CameraPreview(controller))
            else
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            Positioned(
              left: FixbackSizes.space4,
              right: FixbackSizes.space4,
              bottom: FixbackSizes.space4,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LocationStatus(
                    fix: fix,
                    isUsable: fixIsUsable,
                    errorMessage: _errorMessage,
                  ),
                  const SizedBox(height: FixbackSizes.space4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Semantics(
                        button: true,
                        label: 'Take photo',
                        child: GestureDetector(
                          key: const ValueKey('photo-capture-shutter'),
                          onTap: _canCapture ? _capture : null,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _canCapture
                                  ? Colors.white
                                  : Colors.white38,
                              border: Border.all(
                                color: Colors.white,
                                width: 5,
                              ),
                            ),
                            child: _isCapturing
                                ? const Padding(
                                    padding: EdgeInsets.all(22),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.camera_alt_rounded,
                                    color: Colors.black,
                                    size: 30,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_errorMessage != null && controller == null)
              Positioned(
                left: FixbackSizes.space4,
                right: FixbackSizes.space4,
                top: FixbackSizes.space4,
                child: Column(
                  children: [
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space3),
                    FilledButton(
                      onPressed: _isInitializing ? null : _initializeCapture,
                      child: const Text('RETRY'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LocationStatus extends StatelessWidget {
  const _LocationStatus({
    required this.fix,
    required this.isUsable,
    required this.errorMessage,
  });

  final PhotoCaptureLocationFix? fix;
  final bool isUsable;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final message = errorMessage ??
        (fix == null
            ? 'Waiting for GPS...'
            : isUsable
                ? 'GPS locked · ±${fix.accuracyMeters.toStringAsFixed(0)} m'
                : 'GPS signal is not accurate or fresh enough');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space3,
        vertical: FixbackSizes.space2,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
