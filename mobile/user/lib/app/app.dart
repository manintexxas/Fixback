import 'package:material_ui/material_ui.dart';

import 'package:user/core/config/app_config.dart';
import 'package:user/core/theme/app_theme.dart';
import 'package:user/shared/navigation/main_navigation.dart';

class FixbackApp extends StatelessWidget {
  const FixbackApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: AppConfig.debugShowCheckedModeBanner,
      theme: AppTheme.light,
      themeMode: ThemeMode.light,
      home: const MainNavigation(),
    );
  }
}
