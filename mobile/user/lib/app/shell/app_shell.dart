import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/auth/data/auth_account.dart';
import 'package:user/features/experience/data/experience_snapshot.dart';
import 'package:user/features/activity/data/notification_models.dart';
import 'package:user/features/activity/presentation/pages/activity_page.dart';
import 'package:user/features/home/presentation/pages/home_page.dart';
import 'package:user/features/maps/presentation/pages/maps_page.dart';
import 'package:user/features/message/presentation/pages/message_page.dart';
import 'package:user/features/message/application/chat_controller.dart';
import 'package:user/features/message/data/chat_models.dart';
import 'package:user/features/message/presentation/pages/message_inbox_page.dart';
import 'package:user/features/message/presentation/pages/conversation_page.dart';
import 'package:user/features/profile/presentation/models/profile_location_cooldown.dart';
import 'package:user/features/profile/presentation/models/profile_photo_cooldown.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/profile/presentation/models/profile_statistics.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';
import 'package:user/features/profile/presentation/pages/settings_page.dart';
import 'package:user/features/profile/data/account_settings_api.dart';
import 'package:user/features/media/data/media_inspection_api.dart';
import 'package:user/features/posts/data/posts_api.dart';
import 'package:user/features/social/data/social_api.dart';
import 'widgets/floating_navigation_dock.dart';

/// Hosts authenticated feature pages and preserves their state across tabs.
/// Authentication stays in AppEntryPoint.
class AppShell extends StatefulWidget {
  const AppShell({
    required this.onLogoutTap,
    required this.loadCurrentAccount,
    required this.loadExperienceSnapshot,
    this.loadNotificationInbox,
    this.markNotificationRead,
    this.markAllNotificationsRead,
    this.updateProfileLocation,
    this.changeUsername,
    this.loadUsernameState,
    this.changePassword,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.changeProfilePhoto,
    this.inspectMedia,
    this.postsApi,
    this.socialApi,
    this.chatController,
    super.key,
  });

  final Future<bool> Function() onLogoutTap;
  final Future<AuthAccount> Function() loadCurrentAccount;
  final Future<ExperienceSnapshot> Function() loadExperienceSnapshot;
  final Future<NotificationInbox> Function()? loadNotificationInbox;
  final Future<void> Function(String notificationID)? markNotificationRead;
  final Future<int> Function()? markAllNotificationsRead;
  final Future<ProfileLocationUpdateResult> Function(String locationLabel)?
      updateProfileLocation;
  final Future<void> Function(String username)? changeUsername;
  final Future<AccountSettingsUsernameState> Function()? loadUsernameState;
  final Future<void> Function(String currentPassword, String newPassword)?
      changePassword;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode)? onThemeModeChanged;
  final Future<ProfilePhotoChangeResult> Function()? changeProfilePhoto;
  final Future<MediaInspectionResult> Function(Uint8List originalBytes)? inspectMedia;
  final PostsApi? postsApi;
  final SocialApi? socialApi;
  final ChatController? chatController;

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

  List<ActivityNotification> _activityNotifications =
      activityPreviewNotifications;
  bool _activityLoading = false;
  bool _activityLoadError = false;
  int _activityUnreadCount = activityPreviewNotifications
      .where((notification) => notification.isUnread)
      .length;
  bool _hasUnreadActivity = activityPreviewNotifications.any(
    (notification) => notification.isUnread,
  );
  bool _hasUnreadMessages = messagePreviewConversations.any(
    (conversation) => conversation.hasUnreadMessages,
  );

  @override
  void initState() {
    super.initState();
    widget.chatController?.addListener(_handleChatChanged);
    if (widget.chatController != null) {
      _hasUnreadMessages = false;
      unawaited(_loadChatInbox());
    }
    unawaited(_loadCurrentAccount());
    unawaited(_loadExperienceSnapshot());
    if (widget.loadNotificationInbox != null) {
      _activityNotifications = const [];
      _activityUnreadCount = 0;
      _hasUnreadActivity = false;
      _activityLoading = true;
      unawaited(_loadNotificationInbox());
    }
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

  Future<ProfileLocationUpdateResult> _updateProfileLocation(
    String locationLabel,
  ) async {
    final update = widget.updateProfileLocation;
    if (update == null) {
      throw StateError('Profile location updates are not configured.');
    }

    final result = await update(locationLabel);
    if (mounted) {
      final account = _currentAccount;
      if (account != null) {
        setState(() {
          _currentAccount = account.copyWith(
            locationLabel: result.locationLabel,
            locationCooldown: result.cooldown,
          );
        });
      }
    }
    return result;
  }

  Future<void> _changeProfileUsername(String username) async {
    final update = widget.changeUsername;
    if (update == null) {
      throw StateError('Account username updates are not configured.');
    }
    await update(username);
    if (!mounted) return;
    final account = _currentAccount;
    if (account != null) {
      setState(() {
        _currentAccount = account.copyWith(username: username);
      });
    }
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

  Future<void> _loadNotificationInbox({bool showLoading = true}) async {
    final loader = widget.loadNotificationInbox;
    if (loader == null) return;
    if (showLoading && mounted) {
      setState(() {
        _activityLoading = _activityNotifications.isEmpty;
        _activityLoadError = false;
      });
    }

    try {
      final inbox = await loader();
      if (!mounted) return;
      setState(() {
        _activityNotifications = inbox.items
            .map(ActivityNotification.fromRecord)
            .toList(growable: false);
        _activityUnreadCount = inbox.unreadCount;
        _hasUnreadActivity = inbox.unreadCount > 0;
        _activityLoading = false;
        _activityLoadError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _activityLoading = false;
        _activityLoadError = true;
      });
    }
  }

  Future<void> _markActivityNotificationRead(String notificationID) async {
    final markRead = widget.markNotificationRead;
    if (markRead == null) return;
    await markRead(notificationID);
    await _loadNotificationInbox(showLoading: false);
  }

  Future<void> _markAllActivityNotificationsRead() async {
    final markAll = widget.markAllNotificationsRead;
    if (markAll == null) return;
    await markAll();
    await _loadNotificationInbox(showLoading: false);
  }

  @override
  void dispose() {
    widget.chatController?.removeListener(_handleChatChanged);
    _homeComposerRequest.dispose();
    _homePostDetailExpanded.dispose();
    super.dispose();
  }

  void _handleActivityUnreadChanged(bool hasUnread) {
    if (_hasUnreadActivity == hasUnread) return;
    setState(() {
      _hasUnreadActivity = hasUnread;
      _activityUnreadCount = hasUnread
          ? (_activityUnreadCount > 0 ? _activityUnreadCount : 1)
          : 0;
    });
  }

  void _handleChatChanged() {
    final controller = widget.chatController;
    if (controller == null || !mounted) return;
    final hasUnread = controller.conversations.any((item) => item.unreadCount > 0);
    if (_hasUnreadMessages == hasUnread) return;
    setState(() => _hasUnreadMessages = hasUnread);
  }

  Future<void> _loadChatInbox() async {
    final controller = widget.chatController;
    if (controller == null) return;
    try {
      await controller.loadInbox(refresh: true);
    } catch (_) {
      // The Message tab owns the visible retry state.
    }
    _handleChatChanged();
  }

  Future<bool> _acceptActivityConnection(ActivityNotification notification) async {
    final controller = widget.chatController;
    final connectionID = notification.resourceId;
    if (controller == null || connectionID == null || connectionID.isEmpty) return false;
    await controller.acceptConnection(connectionID);
    await widget.markNotificationRead?.call(notification.id);
    await _loadNotificationInbox(showLoading: false);
    return true;
  }

  Future<bool> _declineActivityConnection(ActivityNotification notification) async {
    final controller = widget.chatController;
    final connectionID = notification.resourceId;
    if (controller == null || connectionID == null || connectionID.isEmpty) return false;
    await controller.declineConnection(connectionID);
    await widget.markNotificationRead?.call(notification.id);
    await _loadNotificationInbox(showLoading: false);
    return true;
  }

  Future<void> _handleActivityNotificationTap(ActivityNotification notification) async {
    final controller = widget.chatController;
    final conversationID = notification.resourceId;
    if (controller == null ||
        notification.kind != ActivityKind.messageReceived ||
        notification.resourceType != 'CHAT_CONVERSATION' ||
        conversationID == null || conversationID.isEmpty) {
      return;
    }
    try {
      await controller.loadInbox(refresh: true);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    ChatConversation? conversation;
    for (final item in controller.conversations) {
      if (item.id == conversationID) {
        conversation = item;
        break;
      }
    }
    final currentUserID = _currentAccount?.userID;
    if (conversation == null || currentUserID == null || currentUserID.isEmpty) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ConversationPage(
          controller: controller,
          conversation: conversation!,
          currentUserId: currentUserID,
        ),
      ),
    );
    if (mounted) _handleChatChanged();
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) {
      if (index == 1) unawaited(_loadNotificationInbox());
      if (index == 3) unawaited(_loadChatInbox());
      if (index == 4) unawaited(_loadExperienceSnapshot());
      return;
    }
    setState(() => _selectedIndex = index);
    if (index == 1) unawaited(_loadNotificationInbox());
    if (index == 3) unawaited(_loadChatInbox());
    if (index == 4) unawaited(_loadExperienceSnapshot());
  }

  Future<AuthNotificationData> _manageDeviceLocationPermission() async {
    try {
      final access = await LocationPermissionService().requestForegroundAccess();
      if (access == ForegroundLocationAccess.available) {
        return const AuthNotificationData(
          title: 'Location access allowed',
          message: 'FIXBACK can use foreground location when a feature needs it.',
          tone: AuthNotificationTone.success,
        );
      }

      final message = switch (access) {
        ForegroundLocationAccess.permissionDenied =>
          'Location access was denied. Allow it in your device settings.',
        ForegroundLocationAccess.permissionPermanentlyDenied =>
          'Location access is blocked. Enable it in your device settings.',
        ForegroundLocationAccess.serviceDisabled =>
          'Device location services are turned off. Turn them on to use GPS features.',
        ForegroundLocationAccess.available =>
          'Foreground location access is available.',
      };

      if (access == ForegroundLocationAccess.permissionPermanentlyDenied &&
          !kIsWeb) {
        await Geolocator.openAppSettings();
      }

      return AuthNotificationData(
        title: access == ForegroundLocationAccess.serviceDisabled
            ? 'Location services are off'
            : 'Location access blocked',
        message: message,
        tone: AuthNotificationTone.warning,
      );
    } catch (_) {
      return const AuthNotificationData(
        title: 'Permission request failed',
        message: 'FIXBACK could not check location access. Please try again.',
        tone: AuthNotificationTone.error,
      );
    }
  }

  Future<AuthNotificationData> _requestDevicePermission(
    Permission permission,
    String permissionName,
  ) async {
    try {
      var status = await permission.status;
      if (status.isGranted) {
        return AuthNotificationData(
          title: '$permissionName access allowed',
          message: 'FIXBACK already has permission to use $permissionName.',
          tone: AuthNotificationTone.success,
        );
      }
      if (status.isLimited) {
        return AuthNotificationData(
          title: '$permissionName access limited',
          message: 'FIXBACK can use the items you selected.',
          tone: AuthNotificationTone.success,
        );
      }

      status = await permission.request();
      if (status.isGranted) {
        return AuthNotificationData(
          title: '$permissionName access allowed',
          message: 'FIXBACK can now use $permissionName when you choose.',
          tone: AuthNotificationTone.success,
        );
      }
      if (status.isLimited) {
        return AuthNotificationData(
          title: '$permissionName access limited',
          message: 'FIXBACK can use the items you selected.',
          tone: AuthNotificationTone.success,
        );
      }

      if (status.isPermanentlyDenied) {
        if (!kIsWeb) {
          await Geolocator.openAppSettings();
        }
        return AuthNotificationData(
          title: '$permissionName access blocked',
          message: kIsWeb
              ? 'This permission is blocked. Allow it in your browser site settings.'
              : 'This permission is blocked. Enable it in FIXBACK app settings.',
          tone: AuthNotificationTone.warning,
        );
      }

      if (status.isDenied || status.isRestricted) {
        return AuthNotificationData(
          title: '$permissionName access denied',
          message: status.isRestricted
              ? 'The operating system restricts access to $permissionName on this device.'
              : 'Permission was denied. You can allow it in your device settings.',
          tone: AuthNotificationTone.warning,
        );
      }

      return AuthNotificationData(
        title: '$permissionName permission unavailable',
        message: 'FIXBACK could not confirm the permission state.',
        tone: AuthNotificationTone.error,
      );
    } catch (_) {
      return AuthNotificationData(
        title: '$permissionName permission failed',
        message: 'FIXBACK could not check or request $permissionName access.',
        tone: AuthNotificationTone.error,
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
              _requestDevicePermission(Permission.camera, 'Camera'),
          onManagePhotosPermission: () =>
              _requestDevicePermission(Permission.photos, 'Photos'),
          currentUsername: _currentAccount?.username ?? '',
          currentLocation: _currentAccount?.locationLabel ?? '',
          locationCooldown: _currentAccount?.locationCooldown ??
              ProfileLocationCooldown.initial(),
          onSetLocation: widget.updateProfileLocation == null
              ? null
              : _updateProfileLocation,
          loadUsernameState: widget.loadUsernameState,
          onChangeUsername: widget.changeUsername == null
              ? null
              : _changeProfileUsername,
          onChangePassword: widget.changePassword,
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
                  inspectMedia: widget.inspectMedia,
                  postsApi: widget.postsApi,
                  socialApi: widget.socialApi,
                ),
                ActivityPage(
                  notifications: _activityNotifications,
                  unreadCount: _activityUnreadCount,
                  isLoading: _activityLoading,
                  loadError: _activityLoadError,
                  onRetry: () => unawaited(_loadNotificationInbox()),
                  onMarkRead: _markActivityNotificationRead,
                  onMarkAllRead: _markAllActivityNotificationsRead,
                  onAcceptConnection: _acceptActivityConnection,
                  onDeclineConnection: _declineActivityConnection,
                  onNotificationTap: _handleActivityNotificationTap,
                  onUnreadChanged: _handleActivityUnreadChanged,
                ),
                MapsPage(
                  postsApi: widget.postsApi,
                  isActive: _selectedIndex == 2,
                ),
                widget.chatController != null && _currentAccount != null
                    ? MessageInboxPage(
                        controller: widget.chatController!,
                        currentUserId: _currentAccount!.userID,
                      )
                    : const MessagePage(),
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
                  locationLabel: (_currentAccount?.locationLabel ?? '').isEmpty
                      ? 'Unset'
                      : _currentAccount!.locationLabel,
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