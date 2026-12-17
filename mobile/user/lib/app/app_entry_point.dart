import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/auth/application/auth_controller.dart';
import 'package:user/app/shell/app_shell.dart';
import 'package:user/features/auth/presentation/coordinator/auth_coordinator.dart';
import 'package:user/features/profile/data/profile_photo_api.dart';
import 'package:user/features/profile/data/profile_location_api.dart';
import 'package:user/features/profile/data/account_settings_api.dart';
import 'package:user/features/media/data/media_inspection_api.dart';
import 'package:user/features/posts/data/posts_api.dart';
import 'package:user/features/social/data/social_api.dart';
import 'package:user/features/message/application/chat_controller.dart';

class AppEntryPoint extends StatefulWidget {
  const AppEntryPoint({
    required this.controller,
    this.profilePhotoApi,
    this.profileLocationApi,
    this.accountSettingsApi,
    this.mediaInspectionApi,
    this.postsApi,
    this.socialApi,
    this.chatController,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    super.key,
  });

  final AuthController controller;
  final ProfilePhotoApi? profilePhotoApi;
  final ProfileLocationApi? profileLocationApi;
  final AccountSettingsApi? accountSettingsApi;
  final MediaInspectionApi? mediaInspectionApi;
  final PostsApi? postsApi;
  final SocialApi? socialApi;
  final ChatController? chatController;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode)? onThemeModeChanged;

  @override
  State<AppEntryPoint> createState() => _AppEntryPointState();
}

class _AppEntryPointState extends State<AppEntryPoint> {
  static const Duration _transitionDuration = Duration(milliseconds: 320);

  bool _isLoggingOut = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.restoreSession());
  }

  void _retryRestoreSession() {
    unawaited(widget.controller.restoreSession());
  }

  Future<bool> _confirmAndLogout() async {
    // Settings owns the Auth-styled confirmation modal. This callback only
    // executes the confirmed session revocation and must not show a second
    // platform AlertDialog.
    if (_isLoggingOut) return false;
    setState(() => _isLoggingOut = true);
    try {
      await widget.controller.logout();
      return true;
    } catch (_) {
      return false;
    } finally {
      if (mounted) setState(() => _isLoggingOut = false);
    }
  }

  Widget _buildCurrentPage(AuthStatus status) {
    switch (status) {
      case AuthStatus.restoring:
        return const _SessionLoadingPage(key: ValueKey('session-restoring'));

      case AuthStatus.signedOut:
      case AuthStatus.loginPending:
        return AuthCoordinator(
          key: const ValueKey('auth-login'),
          authController: widget.controller,
        );

      case AuthStatus.signedIn:
        return AppShell(
          key: const ValueKey('auth-authenticated'),
          onLogoutTap: _confirmAndLogout,
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
          loadCurrentAccount: widget.controller.loadCurrentAccount,
          loadExperienceSnapshot: widget.controller.loadExperienceSnapshot,
          loadNotificationInbox: widget.controller.loadNotificationInbox,
          markNotificationRead: widget.controller.markNotificationRead,
          markAllNotificationsRead: widget.controller.markAllNotificationsRead,
          changeProfilePhoto: widget.profilePhotoApi?.changePhoto,
          inspectMedia: widget.mediaInspectionApi?.inspect,
          postsApi: widget.postsApi,
           socialApi: widget.socialApi,
          chatController: widget.chatController,
          updateProfileLocation: widget.profileLocationApi?.updateLocation,
          changeUsername: widget.accountSettingsApi?.changeUsername,
          loadUsernameState: widget.accountSettingsApi?.loadUsernameState,
          changePassword: widget.accountSettingsApi == null
              ? null
              : (currentPassword, newPassword) =>
                  widget.accountSettingsApi!.changePassword(
                    currentPassword: currentPassword,
                    newPassword: newPassword,
                  ),
        );

      case AuthStatus.unavailable:
        return _SessionUnavailablePage(
          key: const ValueKey('session-unavailable'),
          onRetry: _retryRestoreSession,
        );
    }
  }

  Widget _transitionBuilder(Widget child, Animation<double> animation) {
    final curvedAnimation = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.025),
      end: Offset.zero,
    ).animate(curvedAnimation);

    return FadeTransition(
      opacity: curvedAnimation,
      child: SlideTransition(position: slideAnimation, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          return AnimatedSwitcher(
            duration: _transitionDuration,
            reverseDuration: _transitionDuration,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: _transitionBuilder,
            layoutBuilder: (currentChild, previousChildren) {
              return Stack(
                fit: StackFit.expand,
                children: [...previousChildren, ?currentChild],
              );
            },
            child: _buildCurrentPage(widget.controller.status),
          );
        },
      ),
    );
  }
}

class _SessionLoadingPage extends StatelessWidget {
  const _SessionLoadingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      body: const Center(child: CircularProgressIndicator()),
    );
  }
}

class _SessionUnavailablePage extends StatelessWidget {
  const _SessionUnavailablePage({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(FixbackSizes.space5),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 42,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(height: FixbackSizes.space3),
                  Text(
                    'Unable to restore your session',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: FixbackSizes.space2),
                  Text(
                    'Check your connection and try again. '
                    'Your saved session has not been deleted.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: FixbackSizes.space4),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: onRetry,
                      child: const Text('RETRY'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}