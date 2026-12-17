import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../features/auth/application/auth_controller.dart';
import '../features/auth/presentation/coordinator/auth_coordinator.dart';
import '../features/profile/data/profile_photo_api.dart';
import '../features/profile/data/profile_location_api.dart';
import '../features/profile/data/account_settings_api.dart';
import '../features/media/data/media_inspection_api.dart';
import '../features/posts/data/posts_api.dart';
import '../features/social/data/social_api.dart';
import '../features/message/application/chat_controller.dart';
import 'app_entry_point.dart';

class FixbackApp extends StatefulWidget {
  const FixbackApp({
    this.authController,
    this.profilePhotoApi,
    this.profileLocationApi,
    this.accountSettingsApi,
    this.mediaInspectionApi,
    this.postsApi,
    this.socialApi,
    this.chatController,
    super.key,
  });

  final AuthController? authController;
  final ProfilePhotoApi? profilePhotoApi;
  final ProfileLocationApi? profileLocationApi;
  final AccountSettingsApi? accountSettingsApi;
  final MediaInspectionApi? mediaInspectionApi;
  final PostsApi? postsApi;
  final SocialApi? socialApi;
  final ChatController? chatController;

  @override
  State<FixbackApp> createState() => _FixbackAppState();
}

class _FixbackAppState extends State<FixbackApp> {
  static const String _themePreferenceKey = 'fixback.settings.theme_mode.v1';

  final FlutterSecureStorage _settingsStorage = const FlutterSecureStorage();
  ThemeMode _themeMode = ThemeMode.system;
  bool _themePreferenceWasChanged = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreThemeMode());
  }

  Future<void> _restoreThemeMode() async {
    try {
      final storedMode = await _settingsStorage.read(key: _themePreferenceKey);
      if (!mounted || _themePreferenceWasChanged) return;

      final restoredMode = switch (storedMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => null,
      };
      if (restoredMode != null) {
        setState(() => _themeMode = restoredMode);
      }
    } catch (_) {
      // Keep the platform theme when a preference cannot be read.
    }
  }

  Future<void> _changeThemeMode(ThemeMode mode) async {
    final previousMode = _themeMode;
    _themePreferenceWasChanged = true;
    setState(() => _themeMode = mode);

    try {
      await _settingsStorage.write(
        key: _themePreferenceKey,
        value: mode == ThemeMode.dark ? 'dark' : 'light',
      );
    } catch (_) {
      if (mounted) setState(() => _themeMode = previousMode);
      rethrow;
    }
  }

  @override
  void dispose() {
    widget.authController?.dispose();
    widget.chatController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FIXBACK',
      debugShowCheckedModeBanner: false,
      theme: FixbackTheme.light,
      darkTheme: FixbackTheme.dark,
      themeMode: _themeMode,
      home: widget.authController == null
          ? const AuthCoordinator()
          : AppEntryPoint(
              controller: widget.authController!,
              profilePhotoApi: widget.profilePhotoApi,
              profileLocationApi: widget.profileLocationApi,
              accountSettingsApi: widget.accountSettingsApi,
              mediaInspectionApi: widget.mediaInspectionApi,
              postsApi: widget.postsApi,
              socialApi: widget.socialApi,
              chatController: widget.chatController,
              themeMode: _themeMode,
              onThemeModeChanged: _changeThemeMode,
            ),
    );
  }
}