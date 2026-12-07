class ApiConfig {
  const ApiConfig({required this.baseUrl});

  static const String environmentBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );

  factory ApiConfig.fromEnvironment() {
    return ApiConfig(baseUrl: environmentBaseUrl);
  }

  final String baseUrl;

  Uri get baseUri {
    final uri = Uri.tryParse(baseUrl.trim());

    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError.value(baseUrl, 'baseUrl', 'Invalid API base URL');
    }

    final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';

    return uri.replace(path: path);
  }

  Uri endpoint(String path) {
    final normalizedPath = path.startsWith('/') ? path.substring(1) : path;

    return baseUri.resolve(normalizedPath);
  }
}
