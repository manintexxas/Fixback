import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../features/auth/application/auth_controller.dart';
import '../features/auth/presentation/pages/auth_gate.dart';
import '../features/auth/presentation/pages/login_page.dart';

class FixbackApp extends StatefulWidget {
  const FixbackApp({this.authController, super.key});

  final AuthController? authController;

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
          ? const LoginPage()
          : AuthGate(controller: widget.authController!),
    );
  }
}
