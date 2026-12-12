import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app/fixback_app.dart';
import 'core/config/app_config.dart';
import 'core/network/api_client.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/auth/data/auth_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final apiClient = ApiClient(
    baseUri: AppConfig.apiBaseUri,
    requestTimeout: AppConfig.requestTimeout,
  );

  final authRepository = AuthRepository(
    apiClient: apiClient,
    secureStorage: FlutterSecureStorage(),
  );

  final authController = AuthController(repository: authRepository);

  runApp(FixbackApp(authController: authController));
}
