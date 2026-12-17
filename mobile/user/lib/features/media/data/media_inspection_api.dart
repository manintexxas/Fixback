import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class MediaInspectionResult {
  const MediaInspectionResult({
    required this.status,
    required this.originalFormat,
    required this.originalSizeBytes,
    required this.originalWidth,
    required this.originalHeight,
    required this.sanitizedFormat,
    required this.sanitizedSizeBytes,
    required this.sanitizedWidth,
    required this.sanitizedHeight,
    required this.sanitizationState,
    required this.verificationState,
    required this.footprintStatus,
    required this.footprintIndicatorCount,
  });

  final String status;
  final String originalFormat;
  final int originalSizeBytes;
  final int originalWidth;
  final int originalHeight;
  final String sanitizedFormat;
  final int sanitizedSizeBytes;
  final int sanitizedWidth;
  final int sanitizedHeight;
  final String sanitizationState;
  final String verificationState;
  final String footprintStatus;
  final int footprintIndicatorCount;

  bool get isProcessable =>
      status == 'PROCESSABLE' &&
      sanitizationState == 'passed' &&
      verificationState == 'passed';

  factory MediaInspectionResult.fromResponse(Map<String, dynamic> response) {
    final rawData = response['data'];
    if (rawData is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }
    final data = Map<String, dynamic>.from(rawData);
    final original = _readMap(data['original']);
    final sanitized = _readMap(data['sanitized']);
    final footprint = _readMap(data['editing_footprint']);

    return MediaInspectionResult(
      status: _readString(data, 'status'),
      originalFormat: _readString(original, 'format'),
      originalSizeBytes: _readInt(original, 'size_bytes'),
      originalWidth: _readInt(original, 'width'),
      originalHeight: _readInt(original, 'height'),
      sanitizedFormat: _readString(sanitized, 'format'),
      sanitizedSizeBytes: _readInt(sanitized, 'size_bytes'),
      sanitizedWidth: _readInt(sanitized, 'width'),
      sanitizedHeight: _readInt(sanitized, 'height'),
      sanitizationState: _readString(sanitized, 'sanitization_state'),
      verificationState: _readString(sanitized, 'verification_state'),
      footprintStatus: _readString(footprint, 'status'),
      footprintIndicatorCount: _readInt(footprint, 'indicator_count'),
    );
  }

  static Map<String, dynamic> _readMap(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const ApiException(code: 'invalid_server_response');
  }

  static String _readString(Map<String, dynamic> value, String key) {
    final result = value[key];
    if (result is String) return result;
    throw const ApiException(code: 'invalid_server_response');
  }

  static int _readInt(Map<String, dynamic> value, String key) {
    final result = value[key];
    if (result is num) return result.toInt();
    throw const ApiException(code: 'invalid_server_response');
  }
}

/// Authenticated API client for the temporary, in-memory SecureImage check.
class MediaInspectionApi {
  const MediaInspectionApi({
    required ApiClient apiClient,
    required Future<String?> Function() accessTokenProvider,
  }) : _apiClient = apiClient,
       _accessTokenProvider = accessTokenProvider;

  final ApiClient _apiClient;
  final Future<String?> Function() _accessTokenProvider;

  Future<MediaInspectionResult> inspect(Uint8List originalBytes) async {
    if (originalBytes.isEmpty) {
      throw const ApiException(code: 'image_required');
    }

    final accessToken = await _accessTokenProvider();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(code: 'unauthorized', statusCode: 401);
    }

    final response = await _apiClient.postMultipartBytes(
      'v1/media/inspect',
      fieldName: 'image',
      fileName: 'selected-image',
      bytes: originalBytes,
      bearerToken: accessToken,
    );
    final result = MediaInspectionResult.fromResponse(response);
    if (!result.isProcessable) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return result;
  }
}
