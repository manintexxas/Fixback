import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app/fixback_app.dart';
import 'core/config/app_config.dart';
import 'core/network/api_client.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/profile/data/profile_photo_api.dart';
import 'features/profile/data/profile_location_api.dart';
import 'features/profile/data/account_settings_api.dart';
import 'features/media/data/media_inspection_api.dart';
import 'features/posts/data/posts_api.dart';
import 'features/social/data/social_api.dart';
import 'features/message/application/chat_controller.dart';
import 'features/message/data/chat_api.dart';
import 'features/message/data/chat_repository.dart';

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

  final profilePhotoApi = ProfilePhotoApi(
    apiClient: apiClient,
    accessTokenProvider: authRepository.currentAccessToken,
  );

  final accountSettingsApi = AccountSettingsApi(
    apiClient: apiClient,
    accessTokenProvider: authRepository.currentAccessToken,
  );

  final profileLocationApi = ProfileLocationApi(
    apiClient: apiClient,
    accessTokenProvider: authRepository.currentAccessToken,
  );

  final mediaInspectionApi = MediaInspectionApi(
    apiClient: apiClient,
    accessTokenProvider: authRepository.currentAccessToken,
  );

  final postsApi = PostsApi(
    apiClient: apiClient,
    accessTokenProvider: authRepository.currentAccessToken,
  );

  final socialApi = SocialApi(
    apiClient: apiClient,
    accessTokenProvider: authRepository.currentAccessToken,
  );

  final chatApi = ChatApi(
    apiClient: apiClient,
    accessTokenProvider: authRepository.currentAccessToken,
  );
  final chatController = ChatController(
    repository: ChatRepository(chatApi),
  );

  final authController = AuthController(repository: authRepository);

  runApp(
    FixbackApp(
      authController: authController,
      profilePhotoApi: profilePhotoApi,
      profileLocationApi: profileLocationApi,
      accountSettingsApi: accountSettingsApi,
      mediaInspectionApi: mediaInspectionApi,
      postsApi: postsApi,
      socialApi: socialApi,
      chatController: chatController,
    ),
  );
}