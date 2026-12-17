class ApiException implements Exception {
  const ApiException({
    required this.code,
    this.statusCode,
    this.retryAfterSeconds,
    this.details,
  });

  final String code;
  final int? statusCode;
  final int? retryAfterSeconds;
  final Map<String, dynamic>? details;

  bool get isUnauthorized => statusCode == 401;

  bool get isRateLimited => statusCode == 429;

  bool get isRequestTimeout =>
      code == 'request_timeout' || statusCode == 504;

  bool get isNetworkFailure => code == 'network_unavailable';

  @override
  String toString() {
    return 'ApiException('
        'code: $code, '
        'statusCode: $statusCode'
        ')';
  }
}