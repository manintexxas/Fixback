import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'api_exception.dart';

class ApiClient {
  ApiClient({
    required this._config,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final ApiConfig _config;
  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final uri = _config
        .endpoint(path)
        .replace(queryParameters: queryParameters);

    return _send(() => _client.get(uri, headers: _headers));
  }

  Future<Map<String, dynamic>> post(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    final uri = _config.endpoint(path);

    return _send(
      () => _client.post(uri, headers: _headers, body: jsonEncode(body)),
    );
  }

  Map<String, String> get _headers => const {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
  };

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
  ) async {
    try {
      final response = await request().timeout(timeout);
      final payload = _decodeResponse(response);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = _errorDetail(payload);

        throw ApiException(
          message:
              _extractErrorMessage(payload) ??
              'Request failed with HTTP ${response.statusCode}',
          type: ApiFailureType.server,
          statusCode: response.statusCode,
          code: _stringValue(error['code']),
          totalViolations: _intValue(error['total_violations']),
          violations: _extractViolations(error['violations']),
        );
      }

      return payload;
    } on ApiException {
      rethrow;
    } on TimeoutException catch (error) {
      throw ApiException(
        message: 'The server took too long to respond',
        type: ApiFailureType.timeout,
        cause: error,
      );
    } on http.ClientException catch (error) {
      throw ApiException(
        message: 'Unable to connect to the server',
        type: ApiFailureType.network,
        cause: error,
      );
    } on FormatException catch (error) {
      throw ApiException(
        message: 'The server returned an invalid response',
        type: ApiFailureType.invalidResponse,
        cause: error,
      );
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    if (response.body.isEmpty) {
      return const {};
    }

    final decoded = jsonDecode(response.body);

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object response');
    }

    return decoded;
  }

  Map<String, dynamic> _errorDetail(Map<String, dynamic> payload) {
    final error = payload['error'];

    if (error is Map<String, dynamic>) {
      return error;
    }

    return const {};
  }

  String? _extractErrorMessage(Map<String, dynamic> payload) {
    final message = _errorDetail(payload)['message'];

    if (message is String && message.isNotEmpty) {
      return message;
    }

    return null;
  }

  List<ApiValidationViolation> _extractViolations(Object? value) {
    if (value is! List) return const [];

    return value
        .whereType<Map<String, dynamic>>()
        .where((item) => item['cause'] is String)
        .map(
          (item) => ApiValidationViolation(
            cause: item['cause'] as String,
            contains: _intValue(item['contains']) ?? 0,
          ),
        )
        .toList(growable: false);
  }

  String? _stringValue(Object? value) {
    return value is String ? value : null;
  }

  int? _intValue(Object? value) {
    return value is num ? value.toInt() : null;
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
