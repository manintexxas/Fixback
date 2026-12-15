import 'package:flutter/material.dart';

import 'package:user/features/activity/presentation/pages/activity_page.dart';
import 'package:user/features/home/presentation/pages/home_page.dart';
import 'package:user/features/maps/presentation/pages/maps_page.dart';
import 'package:user/features/message/presentation/pages/message_page.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';
import 'widgets/floating_navigation_dock.dart';

/// Hosts authenticated feature pages and preserves their state across tabs.
class AppShell extends StatefulWidget {
  const AppShell({
    required this.onLogoutTap,
    this.isLoggingOut = false,
    super.key,
  });

  final VoidCallback onLogoutTap;
  final bool isLoggingOut;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _homeIndex = 0;
  static const int _activityIndex = 1;
  static const int _mapsIndex = 2;
  static const int _messageIndex = 3;
  static const int _profileIndex = 4;

  int _selectedIndex = _homeIndex;

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _selectedIndex,
          children: [
            const HomePage(),
            const ActivityPage(),
            const MapsPage(),
            const MessagePage(),
            ProfilePage(
              onLogoutTap: widget.onLogoutTap,
              isLoggingOut: widget.isLoggingOut,
            ),
          ],
        ),
      ),
      bottomNavigationBar: FloatingNavigationDock(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectTab,
      ),
    );
  }
}
