import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/auth/data/auth_account.dart';
import 'package:user/features/experience/data/experience_snapshot.dart';
import 'package:user/features/activity/presentation/pages/activity_page.dart';
import 'package:user/features/home/presentation/pages/home_page.dart';
import 'package:user/features/maps/presentation/pages/maps_page.dart';
import 'package:user/features/message/presentation/pages/message_page.dart';
import 'package:user/features/profile/presentation/models/profile_photo_cooldown.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';
import 'package:user/features/profile/presentation/pages/settings_page.dart';
import 'widgets/floating_navigation_dock.dart';

/// Hosts authenticated feature pages and preserves their state across tabs.
/// Authentication stays in AppEntryPoint.
class AppShell extends StatefulWidget {
  const AppShell({
    required this.onLogoutTap,
    required this.loadCurrentAccount,
    required this.loadExperienceSnapshot,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.changeProfilePhoto,
    super.key,
  });

  final Future<bool> Function() onLogoutTap;
  final Future<AuthAccount> Function() loadCurrentAccount;
  final Future<ExperienceSnapshot> Function() loadExperienceSnapshot;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode)? onThemeModeChanged;
  final Future<ProfilePhotoChangeResult> Function()? changeProfilePhoto;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _homeIndex = 0;

  int _selectedIndex = _homeIndex;
  final ValueNotifier<int> _homeComposerRequest = ValueNotifier<int>(0);
  final ValueNotifier<bool> _homePostDetailExpanded =
      ValueNotifier<bool>(false);
  AuthAccount? _currentAccount;
  ExperienceSnapshot? _experienceSnapshot;
  bool _isLoadingCurrentAccount = true;

  bool _hasUnreadActivity = activityPreviewNotifications.any(
    (notification) => notification.isUnread,
  );
  final bool _hasUnreadMessages = messagePreviewConversations.any(
    (conversation) => conversation.hasUnreadMessages,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_loadCurrentAccount());
    unawaited(_loadExperienceSnapshot());
  }

  Future<void> _loadCurrentAccount() async {
    try {
      final account = await widget.loadCurrentAccount();
      if (!mounted) return;
      setState(() {
        _currentAccount = account;
        _isLoadingCurrentAccount = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingCurrentAccount = false);
    }
  }

  Future<ProfilePhotoCooldown> _refreshProfilePhotoCooldown() async {
    final account = await widget.loadCurrentAccount();
    if (mounted) {
      setState(() => _currentAccount = account);
    }
    return account.photoCooldown;
  }

  void _handleProfilePhotoCooldownChanged(ProfilePhotoCooldown cooldown) {
    final account = _currentAccount;
    if (account == null) return;
    setState(() {
      _currentAccount = account.copyWith(photoCooldown: cooldown);
    });
  }

  Future<void> _loadExperienceSnapshot() async {
    try {
      final snapshot = await widget.loadExperienceSnapshot();
      if (!mounted) return;
      setState(() => _experienceSnapshot = snapshot);
    } catch (_) {
      // Keep the last known reward indicator during transient API failures.
    }
  }

  @override
  void dispose() {
    _homeComposerRequest.dispose();
    _homePostDetailExpanded.dispose();
    super.dispose();
  }

  void _handleActivityUnreadChanged(bool hasUnread) {
    if (_hasUnreadActivity == hasUnread) return;
    setState(() => _hasUnreadActivity = hasUnread);
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) {
      if (index == 4) unawaited(_loadExperienceSnapshot());
      return;
    }
    setState(() => _selectedIndex = index);
    if (index == 4) unawaited(_loadExperienceSnapshot());
  }

  void _showPermissionMessage(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _manageDeviceLocationPermission() async {
    final access = await LocationPermissionService().requestForegroundAccess();
    if (!mounted) return;

    if (access == ForegroundLocationAccess.available) {
      _showPermissionMessage('Foreground location access is available.');
      return;
    }

    await showLocationAccessGuidance(context, access);
  }

  Future<void> _openDevicePermissionSettings(String permissionName) async {
    if (kIsWeb) {
      _showPermissionMessage(
        'Manage $permissionName access in your browser site settings.',
      );
      return;
    }

    try {
      final opened = await Geolocator.openAppSettings();
      if (!mounted || opened) return;
      _showPermissionMessage(
        'Unable to open app settings. Manage $permissionName access manually.',
      );
    } catch (_) {
      if (!mounted) return;
      _showPermissionMessage(
        'Unable to open app settings. Manage $permissionName access manually.',
      );
    }
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          onLogoutTap: widget.onLogoutTap,
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          onManageLocationPermission: _manageDeviceLocationPermission,
          onManageCameraPermission: () =>
              _openDevicePermissionSettings('camera'),
          onManagePhotosPermission: () =>
              _openDevicePermissionSettings('photos'),
        ),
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
                HomePage(
                  composerRequest: _homeComposerRequest,
                  postDetailExpanded: _homePostDetailExpanded,
                ),
                ActivityPage(onUnreadChanged: _handleActivityUnreadChanged),
                const MapsPage(),
                const MessagePage(),
                ProfilePage(
                  username: _currentAccount?.username ??
                      (_isLoadingCurrentAccount
                          ? 'Loading account…'
                          : 'Account unavailable'),
                  userID: _currentAccount?.userID,
                  photoCooldown: _currentAccount?.photoCooldown,
                  currentAccountPhotoChange: widget.changeProfilePhoto,
                  refreshProfilePhotoCooldown: _refreshProfilePhotoCooldown,
                  onProfilePhotoCooldownChanged:
                      _handleProfilePhotoCooldownChanged,
                  isActive: _selectedIndex == 4,
                  statistics: _currentAccount?.statistics ??
                      const ProfileStatistics.unavailable(),
                  experience: _experienceSnapshot,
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
            child: ValueListenableBuilder<bool>(
              valueListenable: _homePostDetailExpanded,
              builder: (context, isPostDetailExpanded, child) {
                final reduceMotion =
                    MediaQuery.maybeOf(context)?.disableAnimations ?? false;
                final slideDuration = reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 760);
                final fadeDuration = reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 640);

                return IgnorePointer(
                  ignoring: isPostDetailExpanded,
                  child: AnimatedSlide(
                    offset: isPostDetailExpanded
                        ? const Offset(0, 1.3)
                        : Offset.zero,
                    duration: slideDuration,
                    curve: Curves.easeInOutCubic,
                    child: AnimatedOpacity(
                      opacity: isPostDetailExpanded ? 0 : 1,
                      duration: fadeDuration,
                      curve: Curves.easeInOutCubic,
                      child: child,
                    ),
                  ),
                );
              },
              child: FloatingNavigationDock(
                selectedIndex: _selectedIndex,
                hasUnreadActivity: _hasUnreadActivity,
                hasUnreadMessages: _hasUnreadMessages,
                onDestinationSelected: _selectTab,
              ),
            ),
          ),
        ],
      ),
    );
  }
}