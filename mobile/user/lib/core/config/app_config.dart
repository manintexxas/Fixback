import 'package:flutter/foundation.dart';

class AppConfig {
  AppConfig._();

  static const String _configuredApiBaseUrl = String.fromEnvironment(
    'FIXBACK_API_BASE_URL',
  );

  static const Duration requestTimeout = Duration(seconds: 12);

  static Uri get apiBaseUri {
    final configuredUrl = _configuredApiBaseUrl.trim();

    final baseUrl = configuredUrl.isNotEmpty
        ? configuredUrl
        : _defaultApiBaseUrl;

    final uri = Uri.tryParse(baseUrl);

    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw StateError('FIXBACK_API_BASE_URL is invalid.');
    }

    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw StateError('FIXBACK_API_BASE_URL must use HTTP or HTTPS.');
    }

    final normalizedPath = uri.path.endsWith('/') ? uri.path : '${uri.path}/';

    return uri.replace(path: normalizedPath);
  }

  static String get _defaultApiBaseUrl {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }

    return 'http://127.0.0.1:8080';
  }
}
