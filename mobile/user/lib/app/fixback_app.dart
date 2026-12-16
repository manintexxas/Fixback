import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../features/auth/application/auth_controller.dart';
import '../features/auth/presentation/coordinator/auth_coordinator.dart';
import '../features/profile/data/profile_photo_api.dart';
import 'app_entry_point.dart';

class FixbackApp extends StatefulWidget {
  const FixbackApp({
    this.authController,
    this.profilePhotoApi,
    super.key,
  });

  final AuthController? authController;
  final ProfilePhotoApi? profilePhotoApi;

  @override
  State<FixbackApp> createState() => _FixbackAppState();
}

class _FixbackAppState extends State<FixbackApp> {
  @override
  void dispose() {
    widget.authController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FIXBACK',
      debugShowCheckedModeBanner: false,
      theme: FixbackTheme.light,
      darkTheme: FixbackTheme.dark,
      themeMode: ThemeMode.system,
      home: widget.authController == null
          ? const AuthCoordinator()
          : AppEntryPoint(
              controller: widget.authController!,
              profilePhotoApi: widget.profilePhotoApi,
            ),
    );
  }
}