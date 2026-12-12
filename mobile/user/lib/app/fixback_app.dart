import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../features/auth/presentation/pages/login_page.dart';

class FixbackApp extends StatelessWidget {
  const FixbackApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FIXBACK',
      debugShowCheckedModeBanner: false,
      theme: FixbackTheme.light,
      darkTheme: FixbackTheme.dark,
      themeMode: ThemeMode.system,
      home: const LoginPage(),
    );
  }
}
