enum ApiFailureType { network, timeout, server, invalidResponse }

class ApiValidationViolation {
  const ApiValidationViolation({required this.cause, required this.contains});

  final String cause;
  final int contains;
}

class ApiException implements Exception {
  const ApiException({
    required this.message,
    required this.type,
    this.statusCode,
    this.cause,
    this.code,
    this.totalViolations,
    this.violations = const [],
  });

  final String message;
  final ApiFailureType type;
  final int? statusCode;
  final Object? cause;

  final String? code;
  final int? totalViolations;
  final List<ApiValidationViolation> violations;

  @override
  String toString() {
    return 'ApiException($type, $statusCode): $message';
  }
}
