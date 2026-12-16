import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/activity/presentation/pages/activity_page.dart';
import 'package:user/features/home/presentation/pages/home_page.dart';
import 'package:user/features/maps/presentation/pages/maps_page.dart';
import 'package:user/features/message/presentation/pages/message_page.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';
import 'package:user/features/profile/presentation/pages/settings_page.dart';
import 'widgets/floating_navigation_dock.dart';

/// Hosts authenticated feature pages and preserves their state across tabs.
/// Authentication stays in AppEntryPoint.
class AppShell extends StatefulWidget {
  const AppShell({
    required this.onLogoutTap,
    super.key,
  });

  final Future<bool> Function() onLogoutTap;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _homeIndex = 0;

  int _selectedIndex = _homeIndex;
  final ValueNotifier<int> _homeComposerRequest = ValueNotifier<int>(0);
  bool _hasUnreadActivity = activityPreviewNotifications.any(
    (notification) => notification.isUnread,
  );
  final bool _hasUnreadMessages = messagePreviewConversations.any(
    (conversation) => conversation.hasUnreadMessages,
  );

  @override
  void dispose() {
    _homeComposerRequest.dispose();
    super.dispose();
  }

  void _handleActivityUnreadChanged(bool hasUnread) {
    if (_hasUnreadActivity == hasUnread) return;
    setState(() => _hasUnreadActivity = hasUnread);
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() => _selectedIndex = index);
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(onLogoutTap: widget.onLogoutTap),
      ),
    );
  }

  void _openCreatePost() {
    if (_selectedIndex != _homeIndex) {
      setState(() => _selectedIndex = _homeIndex);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _homeComposerRequest.value += 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            bottom: false,
            child: IndexedStack(
              index: _selectedIndex,
              children: [
                HomePage(composerRequest: _homeComposerRequest),
                ActivityPage(onUnreadChanged: _handleActivityUnreadChanged),
                const MapsPage(),
                const MessagePage(),
                ProfilePage(
                  onSettingsTap: _openSettings,
                  onCreatePostTap: _openCreatePost,
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottomInset + FixbackSizes.space3,
            child: FloatingNavigationDock(
              selectedIndex: _selectedIndex,
              hasUnreadActivity: _hasUnreadActivity,
              hasUnreadMessages: _hasUnreadMessages,
              onDestinationSelected: _selectTab,
            ),
          ),
        ],
      ),
    );
  }
}
