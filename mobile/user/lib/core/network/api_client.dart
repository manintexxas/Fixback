import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'api_exception.dart';

class ApiClient {
  ApiClient({
    required Uri baseUri,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client(),
       _baseUri = _normalizeBaseUri(baseUri);

  final http.Client _client;
  final Uri _baseUri;
  final Duration requestTimeout;
  bool _closed = false;

  static Uri _normalizeBaseUri(Uri uri) {
    final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
    return uri.replace(path: path);
  }

  Uri _endpoint(String path) {
    if (_closed) throw StateError('API client is already closed.');
    final normalizedPath = path.replaceFirst(RegExp(r'^/+'), '');
    return _baseUri.resolve(normalizedPath);
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    required Map<String, Object?> body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (bearerToken != null && bearerToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }
    late final http.Response response;
    try {
      response = await _client
          .post(_endpoint(path), headers: headers, body: jsonEncode(body))
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const ApiException(code: 'request_timeout');
    } on http.ClientException {
      throw const ApiException(code: 'network_unavailable');
    }
    final payload = _decodeResponse(response.body, response.statusCode);
    if (response.statusCode >= 200 && response.statusCode < 300) return payload;
    throw ApiException(
      code: _readErrorCode(payload),
      statusCode: response.statusCode,
      retryAfterSeconds: _readRetryAfter(response.headers, payload),
      details: payload,
    );
  }

  Future<Map<String, dynamic>> postMultipartBytes(
    String path, {
    required String fieldName,
    required String fileName,
    required List<int> bytes,
    String? bearerToken,
    Map<String, String> fields = const <String, String>{},
    Duration? timeout,
  }) async {
    final request = http.MultipartRequest('POST', _endpoint(path))
      ..headers['Accept'] = 'application/json'
      ..fields.addAll(fields);
    if (bearerToken != null && bearerToken.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $bearerToken';
    }
    request.files.add(http.MultipartFile.fromBytes(fieldName, bytes, filename: fileName));

    final effectiveTimeout = timeout ?? requestTimeout;
    late final http.Response response;
    try {
      final streamedResponse = await _client.send(request).timeout(effectiveTimeout);
      response = await http.Response.fromStream(streamedResponse).timeout(effectiveTimeout);
    } on TimeoutException {
      throw const ApiException(code: 'request_timeout');
    } on http.ClientException {
      throw const ApiException(code: 'network_unavailable');
    }
    final payload = _decodeResponse(response.body, response.statusCode);
    if (response.statusCode >= 200 && response.statusCode < 300) return payload;
    throw ApiException(
      code: _readErrorCode(payload),
      statusCode: response.statusCode,
      retryAfterSeconds: _readRetryAfter(response.headers, payload),
      details: payload,
    );
  }

  Future<Map<String, dynamic>> patchJson(
    String path, {
    required Map<String, Object?> body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (bearerToken != null && bearerToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }
    late final http.Response response;
    try {
      response = await _client
          .patch(_endpoint(path), headers: headers, body: jsonEncode(body))
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const ApiException(code: 'request_timeout');
    } on http.ClientException {
      throw const ApiException(code: 'network_unavailable');
    }
    final payload = _decodeResponse(response.body, response.statusCode);
    if (response.statusCode >= 200 && response.statusCode < 300) return payload;
    throw ApiException(
      code: _readErrorCode(payload),
      statusCode: response.statusCode,
      retryAfterSeconds: _readRetryAfter(response.headers, payload),
      details: payload,
    );
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    String? bearerToken,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (bearerToken != null && bearerToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }
    late final http.Response response;
    try {
      response = await _client.get(_endpoint(path), headers: headers).timeout(requestTimeout);
    } on TimeoutException {
      throw const ApiException(code: 'request_timeout');
    } on http.ClientException {
      throw const ApiException(code: 'network_unavailable');
    }
    final payload = _decodeResponse(response.body, response.statusCode);
    if (response.statusCode >= 200 && response.statusCode < 300) return payload;
    throw ApiException(
      code: _readErrorCode(payload),
      statusCode: response.statusCode,
      retryAfterSeconds: _readRetryAfter(response.headers, payload),
      details: payload,
    );
  }

  Future<List<int>> getBytes(
    String path, {
    String? bearerToken,
    Duration? timeout,
  }) async {
    final headers = <String, String>{'Accept': 'image/*'};
    if (bearerToken != null && bearerToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }
    late final http.Response response;
    try {
      response = await _client
          .get(_endpoint(path), headers: headers)
          .timeout(timeout ?? requestTimeout);
    } on TimeoutException {
      throw const ApiException(code: 'request_timeout');
    } on http.ClientException {
      throw const ApiException(code: 'network_unavailable');
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return response.bodyBytes;
    final payload = _decodeResponse(response.body, response.statusCode);
    throw ApiException(
      code: _readErrorCode(payload),
      statusCode: response.statusCode,
      retryAfterSeconds: _readRetryAfter(response.headers, payload),
      details: payload,
    );
  }

  Future<void> delete(
    String path, {
    String? bearerToken,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (bearerToken != null && bearerToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }
    late final http.Response response;
    try {
      response = await _client.delete(_endpoint(path), headers: headers).timeout(requestTimeout);
    } on TimeoutException {
      throw const ApiException(code: 'request_timeout');
    } on http.ClientException {
      throw const ApiException(code: 'network_unavailable');
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    final payload = _decodeResponse(response.body, response.statusCode);
    throw ApiException(
      code: _readErrorCode(payload),
      statusCode: response.statusCode,
      retryAfterSeconds: _readRetryAfter(response.headers, payload),
      details: payload,
    );
  }

  Future<Map<String, dynamic>> deleteJson(
    String path, {
    String? bearerToken,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (bearerToken != null && bearerToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }
    late final http.Response response;
    try {
      response = await _client
          .delete(_endpoint(path), headers: headers)
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const ApiException(code: 'request_timeout');
    } on http.ClientException {
      throw const ApiException(code: 'network_unavailable');
    }
    final payload = _decodeResponse(response.body, response.statusCode);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return payload;
    }
    throw ApiException(
      code: _readErrorCode(payload),
      statusCode: response.statusCode,
      retryAfterSeconds: _readRetryAfter(response.headers, payload),
      details: payload,
    );
  }

  Map<String, dynamic> _decodeResponse(String body, int statusCode) {
    if (body.trim().isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw ApiException(code: 'invalid_server_response', statusCode: statusCode);
    }
    throw ApiException(code: 'invalid_server_response', statusCode: statusCode);
  }

  String _readErrorCode(Map<String, dynamic> payload) {
    final error = payload['error'];
    if (error is String && error.isNotEmpty) return error;
    return 'request_failed';
  }

  int? _readRetryAfter(Map<String, String> headers, Map<String, dynamic> payload) {
    final headerSeconds = int.tryParse(headers['retry-after'] ?? '');
    if (headerSeconds != null && headerSeconds > 0) return headerSeconds;
    final bodyValue = payload['retry_after_seconds'];
    if (bodyValue is num && bodyValue > 0) return bodyValue.ceil();
    return null;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _client.close();
  }
}
