import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class MediaQualityAspectResult {
  const MediaQualityAspectResult({
    required this.status,
    required this.value,
    required this.unit,
    required this.note,
  });

  final String status;
  final double value;
  final String unit;
  final String note;

  factory MediaQualityAspectResult.fromJson(Map<String, dynamic> json) {
    return MediaQualityAspectResult(
      status: _readString(json, 'status'),
      value: _readDouble(json, 'value'),
      unit: _readString(json, 'unit'),
      note: _readOptionalString(json, 'note'),
    );
  }
}

class MediaQualityLightingResult {
  const MediaQualityLightingResult({
    required this.status,
    required this.meanLuminance,
    required this.underexposedPercent,
    required this.overexposedPercent,
    required this.note,
  });

  final String status;
  final double meanLuminance;
  final double underexposedPercent;
  final double overexposedPercent;
  final String note;

  factory MediaQualityLightingResult.fromJson(Map<String, dynamic> json) {
    return MediaQualityLightingResult(
      status: _readString(json, 'status'),
      meanLuminance: _readDouble(json, 'mean_luminance'),
      underexposedPercent: _readDouble(json, 'underexposed_percent'),
      overexposedPercent: _readDouble(json, 'overexposed_percent'),
      note: _readOptionalString(json, 'note'),
    );
  }
}

class MediaQualityReport {
  const MediaQualityReport({
    required this.status,
    required this.blur,
    required this.focus,
    required this.lighting,
    required this.contrast,
  });

  final String status;
  final MediaQualityAspectResult blur;
  final MediaQualityAspectResult focus;
  final MediaQualityLightingResult lighting;
  final MediaQualityAspectResult contrast;

  factory MediaQualityReport.fromJson(Map<String, dynamic> json) {
    return MediaQualityReport(
      status: _readString(json, 'status'),
      blur: MediaQualityAspectResult.fromJson(_readMap(json['blur'])),
      focus: MediaQualityAspectResult.fromJson(_readMap(json['focus'])),
      lighting: MediaQualityLightingResult.fromJson(_readMap(json['lighting'])),
      contrast: MediaQualityAspectResult.fromJson(_readMap(json['contrast'])),
    );
  }
}

class MediaFootprintCandidate {
  const MediaFootprintCandidate({
    required this.code,
    required this.category,
    required this.matchStrength,
  });

  final String code;
  final String category;
  final String matchStrength;

  String get categoryLabel => switch (category) {
    'IMAGE_EDITOR' => 'Image-editor software candidate',
    'AI_IMAGE_GENERATOR' => 'AI image-generator candidate',
    _ => 'Unclassified software candidate',
  };

  String get matchStrengthLabel => switch (matchStrength) {
    'STRONG_METADATA_MATCH' => 'Strong software-name match',
    _ => matchStrength.replaceAll('_', ' ').toLowerCase(),
  };

  factory MediaFootprintCandidate.fromJson(Map<String, dynamic> json) {
    return MediaFootprintCandidate(
      code: _readString(json, 'code'),
      category: _readString(json, 'category'),
      matchStrength: _readString(json, 'match_strength'),
    );
  }
}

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
    required this.footprintCandidates,
    required this.quality,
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
  final List<MediaFootprintCandidate> footprintCandidates;
  final MediaQualityReport quality;

  // Visual quality is advisory. Processability depends on image processing.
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
      footprintCandidates: _readCandidates(footprint['candidates']),
      quality: MediaQualityReport.fromJson(_readMap(data['quality'])),
    );
  }
}

Map<String, dynamic> _readMap(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const ApiException(code: 'invalid_server_response');
}

List<MediaFootprintCandidate> _readCandidates(Object? value) {
  if (value is! List) {
    throw const ApiException(code: 'invalid_server_response');
  }
  return value.map((candidate) {
    if (candidate is! Map) {
      throw const ApiException(code: 'invalid_server_response');
    }
    return MediaFootprintCandidate.fromJson(
      Map<String, dynamic>.from(candidate),
    );
  }).toList(growable: false);
}

String _readString(Map<String, dynamic> value, String key) {
  final result = value[key];
  if (result is String) return result;
  throw const ApiException(code: 'invalid_server_response');
}

String _readOptionalString(Map<String, dynamic> value, String key) {
  final result = value[key];
  if (result == null) return '';
  if (result is String) return result;
  throw const ApiException(code: 'invalid_server_response');
}

int _readInt(Map<String, dynamic> value, String key) {
  final result = value[key];
  if (result is num) return result.toInt();
  throw const ApiException(code: 'invalid_server_response');
}

double _readDouble(Map<String, dynamic> value, String key) {
  final result = value[key];
  if (result is num) return result.toDouble();
  throw const ApiException(code: 'invalid_server_response');
}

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
