import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_anchored_dialog.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/profile/presentation/models/profile_location_cooldown.dart';
import '../widgets/settings_field.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    required this.onLogoutTap,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.onManageLocationPermission,
    this.onManageCameraPermission,
    this.onManagePhotosPermission,
    this.currentLocation = '',
    this.locationCooldown,
    this.onSetLocation,
    this.onChangeUsername,
    this.onChangePassword,
    super.key,
  });

  final Future<bool> Function() onLogoutTap;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode)? onThemeModeChanged;
  final Future<AuthNotificationData> Function()? onManageLocationPermission;
  final Future<AuthNotificationData> Function()? onManageCameraPermission;
  final Future<AuthNotificationData> Function()? onManagePhotosPermission;

  final String currentLocation;
  final ProfileLocationCooldown? locationCooldown;
  final Future<ProfileLocationUpdateResult> Function(String locationLabel)?
      onSetLocation;
  final VoidCallback? onChangeUsername;
  final VoidCallback? onChangePassword;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late ThemeMode _selectedThemeMode;
  bool _isLoggingOut = false;
  String? _busyPermissionAction;

  OverlayEntry? _notificationEntry;
  Timer? _notificationDismissTimer;
  Timer? _notificationRemoveTimer;
  bool _notificationVisible = false;

  ProfileLocationCooldown get _locationCooldown =>
      widget.locationCooldown ?? ProfileLocationCooldown.initial();

  @override
  void initState() {
    super.initState();
    _selectedThemeMode = widget.themeMode;
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeMode != widget.themeMode) {
      _selectedThemeMode = widget.themeMode;
    }
  }

  @override
  void dispose() {
    _notificationDismissTimer?.cancel();
    _notificationRemoveTimer?.cancel();
    _notificationEntry?.remove();
    _notificationEntry = null;
    super.dispose();
  }

  Future<void> _handleThemeModeChanged(ThemeMode mode) async {
    final onChanged = widget.onThemeModeChanged;
    if (onChanged == null || mode == _selectedThemeMode) return;

    final previousMode = _selectedThemeMode;
    setState(() => _selectedThemeMode = mode);
    try {
      await onChanged(mode);
    } catch (_) {
      if (!mounted) return;
      setState(() => _selectedThemeMode = previousMode);
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Appearance not saved',
          message: 'Unable to save your appearance preference. Please try again.',
          tone: AuthNotificationTone.error,
        ),
      );
    }
  }

  Future<void> _handlePermissionAction(
    String action,
    Future<AuthNotificationData> Function()? callback,
  ) async {
    if (_busyPermissionAction != null || callback == null) return;

    setState(() => _busyPermissionAction = action);
    try {
      final notification = await callback();
      if (!mounted) return;
      _showFloatingNotification(notification);
    } catch (_) {
      if (!mounted) return;
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Permission request failed',
          message: 'FIXBACK could not complete this permission action.',
          tone: AuthNotificationTone.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyPermissionAction = null);
    }
  }

  void _showFloatingNotification(AuthNotificationData notification) {
    _notificationDismissTimer?.cancel();
    _notificationRemoveTimer?.cancel();
    _notificationEntry?.remove();

    _notificationVisible = true;

    _notificationEntry = OverlayEntry(
      builder: (overlayContext) {
        final top = MediaQuery.viewPaddingOf(overlayContext).top;
        return Positioned(
          top: top + FixbackSizes.space2,
          left: FixbackSizes.space3,
          right: FixbackSizes.space3,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AuthFloatingNotification(
                data: notification,
                visible: _notificationVisible,
                onDismiss: _dismissFloatingNotification,
              ),
            ),
          ),
        );
      },
    );

    Overlay.of(context, rootOverlay: true).insert(_notificationEntry!);
    _notificationDismissTimer = Timer(
      const Duration(seconds: 4),
      _dismissFloatingNotification,
    );
  }

  void _dismissFloatingNotification() {
    _notificationDismissTimer?.cancel();
    if (!_notificationVisible) return;

    _notificationVisible = false;
    _notificationEntry?.markNeedsBuild();
    _notificationRemoveTimer?.cancel();
    _notificationRemoveTimer = Timer(
      const Duration(milliseconds: 260),
      () {
        _notificationEntry?.remove();
        _notificationEntry = null;
              },
    );
  }

  Future<void> _handleSetLocationTap() async {
    final onSave = widget.onSetLocation;
    if (onSave == null) return;

    final controller = TextEditingController(text: widget.currentLocation);
    var isSaving = false;
    final result = await showAuthAnchoredDialog<ProfileLocationUpdateResult>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final cooldown = _locationCooldown;
            final nextAvailableAt = cooldown.nextAvailableAt;
            final isRestricted = !cooldown.canChange &&
                nextAvailableAt != null;
            final trimmedValue = controller.text.trim();
            final hasChanged = trimmedValue.isNotEmpty &&
                trimmedValue != widget.currentLocation.trim();
            final localNextAvailable = nextAvailableAt?.toLocal();
            final dateLabel = localNextAvailable == null
                ? null
                : MaterialLocalizations.of(dialogContext).formatMediumDate(
                    localNextAvailable,
                  );
            final timeLabel = localNextAvailable == null
                ? null
                : MaterialLocalizations.of(dialogContext).formatTimeOfDay(
                    TimeOfDay.fromDateTime(localNextAvailable),
                  );

            return AuthAnchoredDialog(
              icon: isRestricted
                  ? Icons.lock_clock_outlined
                  : Icons.place_outlined,
              foregroundColor: isRestricted
                  ? FixbackColors.of(dialogContext).warning
                  : Theme.of(dialogContext).colorScheme.primary,
              iconBackground: isRestricted
                  ? FixbackColors.of(dialogContext).warningContainer
                  : Theme.of(dialogContext)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.10),
              title: isRestricted ? 'Location change unavailable' : 'Set Location',
              description: isRestricted
                  ? 'Your profile location was recently changed. You can update it again after the cooldown ends.'
                  : 'Choose the area or city that will appear on your profile. This is a display label, not GPS tracking.',
              extra: isRestricted
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AuthDialogInformationOption(
                          title: 'Current location',
                          description: widget.currentLocation.isEmpty
                              ? 'Not set'
                              : widget.currentLocation,
                        ),
                        if (dateLabel != null && timeLabel != null) ...[
                          const SizedBox(height: FixbackSizes.space3),
                          AuthDialogInformationOption(
                            title: 'Available again',
                            description: '$dateLabel at $timeLabel',
                          ),
                        ],
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AuthDialogInformationOption(
                          title: 'Current location',
                          description: widget.currentLocation.isEmpty
                              ? 'Not set'
                              : widget.currentLocation,
                        ),
                        const SizedBox(height: FixbackSizes.space3),
                        TextField(
                          key: const ValueKey('settings-location-input'),
                          controller: controller,
                          autofocus: true,
                          maxLength: 80,
                          textCapitalization: TextCapitalization.words,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Location',
                            hintText: 'e.g. Jakarta Selatan',
                            counterText: '',
                          ),
                          onChanged: (_) => setDialogState(() {}),
                        ),
                        const SizedBox(height: FixbackSizes.space1),
                        Text(
                          'You can change this again after 14 days.',
                          style: Theme.of(dialogContext).textTheme.labelSmall?.copyWith(
                            color: FixbackColors.of(dialogContext).textSecondary,
                          ),
                        ),
                      ],
                    ),
              headerAction: IconButton(
                tooltip: 'Close dialog',
                onPressed: isSaving
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
              actions: isRestricted
                  ? Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        child: const Text('CLOSE'),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: const Text('CANCEL'),
                        ),
                        const SizedBox(width: FixbackSizes.space2),
                        FilledButton(
                          key: const ValueKey('settings-location-save'),
                          onPressed: !hasChanged || isSaving
                              ? null
                              : () async {
                                  setDialogState(() => isSaving = true);
                                  try {
                                    final updated = await onSave(trimmedValue);
                                    if (!dialogContext.mounted) return;
                                    Navigator.of(dialogContext).pop(updated);
                                  } catch (error) {
                                    if (!dialogContext.mounted) return;
                                    Navigator.of(dialogContext).pop();
                                    if (mounted) {
                                      _showFloatingNotification(
                                        _locationUpdateFailure(error),
                                      );
                                    }
                                  } finally {
                                    if (dialogContext.mounted) {
                                      setDialogState(() => isSaving = false);
                                    }
                                  }
                                },
                          child: const Text('SAVE'),
                        ),
                      ],
                    ),
            );
          },
        );
      },
    );
    controller.dispose();

    if (!mounted || result == null) return;
    if (result.changed) {
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Location updated',
          message: 'Your profile location has been saved.',
          tone: AuthNotificationTone.success,
        ),
      );
    } else {
      final next = result.cooldown.nextAvailableAt?.toLocal();
      final deadline = next == null
          ? 'after the current cooldown ends'
          : MaterialLocalizations.of(context).formatMediumDate(next);
      _showFloatingNotification(
        AuthNotificationData(
          title: 'Location change unavailable',
          message: 'Your current location was kept. You can change it again $deadline.',
          tone: AuthNotificationTone.warning,
        ),
      );
    }
  }

  AuthNotificationData _locationUpdateFailure(Object error) {
    if (error is ApiException) {
      if (error.code == 'request_timeout') {
        return const AuthNotificationData(
          title: 'Request timed out',
          message: 'The server took too long to update your location.',
          tone: AuthNotificationTone.warning,
        );
      }
      if (error.isNetworkFailure) {
        return const AuthNotificationData(
          title: 'Connection problem',
          message: 'Unable to reach FIXBACK. Check your connection and retry.',
          tone: AuthNotificationTone.error,
        );
      }
      if (error.code == 'invalid_profile_location') {
        return const AuthNotificationData(
          title: 'Invalid location',
          message: 'Use a location label with no more than 80 characters.',
          tone: AuthNotificationTone.warning,
        );
      }
    }
    return const AuthNotificationData(
      title: 'Location update failed',
      message: 'FIXBACK could not save this location. Please try again.',
      tone: AuthNotificationTone.error,
    );
  }

  Future<void> _handleLogoutTap() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);

    var didLogout = false;
    try {
      // AppEntryPoint owns the confirmation dialog and backend revocation.
      didLogout = await widget.onLogoutTap();
    } catch (_) {
      didLogout = false;
    }

    if (!mounted) return;
    if (didLogout) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      setState(() => _isLoggingOut = false);
    }
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Padding(
      padding: const EdgeInsets.only(
        left: FixbackSizes.space1,
        bottom: FixbackSizes.space2,
      ),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.textSecondary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.75,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final effectiveThemeMode = _selectedThemeMode == ThemeMode.system
        ? (theme.brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light)
        : _selectedThemeMode;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            AppMenuHeader(
              key: const ValueKey('settings-header'),
              child: Row(
                children: [
                  Text(
                    'Settings',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  AppIconActionButton(
                    key: const ValueKey('settings-close-button'),
                    icon: Icons.close_rounded,
                    tooltip: 'Close settings',
                    semanticLabel: 'Close settings',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('settings-scroll-view'),
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  FixbackSizes.space4,
                  FixbackSizes.pagePadding,
                  FixbackSizes.space6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSectionTitle(context, 'Appearance'),
                    SettingsField(
                      fieldKey: const ValueKey('settings-theme-field'),
                      icon: Icons.palette_outlined,
                      title: 'Theme',
                      description: 'Choose your preferred appearance.',
                      trailing: SegmentedButton<ThemeMode>(
                        key: const ValueKey('settings-theme-selector'),
                        segments: const [
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.light,
                            label: Text('Light'),
                            icon: Icon(Icons.light_mode_outlined, size: 15),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.dark,
                            label: Text('Dark'),
                            icon: Icon(Icons.dark_mode_outlined, size: 15),
                          ),
                        ],
                        selected: {effectiveThemeMode},
                        showSelectedIcon: false,
                        onSelectionChanged: widget.onThemeModeChanged == null
                            ? null
                            : (selection) {
                                if (selection.isNotEmpty) {
                                  _handleThemeModeChanged(selection.first);
                                }
                              },
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: WidgetStateProperty.all(
                            const EdgeInsets.symmetric(
                              horizontal: FixbackSizes.space2,
                              vertical: FixbackSizes.space1,
                            ),
                          ),
                          textStyle: WidgetStateProperty.all(
                            theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space4),
                    _buildSectionTitle(context, 'Account'),
                    SettingsField(
                      fieldKey: const ValueKey('settings-change-username-field'),
                      icon: Icons.alternate_email_rounded,
                      title: 'Change Username',
                      description: 'Verify your account before editing credentials.',
                      trailing: SettingsFieldAction(
                        label: 'OPEN',
                        buttonKey: const ValueKey('settings-change-username-button'),
                        onPressed: widget.onChangeUsername,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: const ValueKey('settings-change-password-field'),
                      icon: Icons.lock_outline_rounded,
                      title: 'Change Password',
                      description: 'Verify your account before editing credentials.',
                      trailing: SettingsFieldAction(
                        label: 'OPEN',
                        buttonKey: const ValueKey('settings-change-password-button'),
                        onPressed: widget.onChangePassword,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: const ValueKey('settings-set-location-field'),
                      icon: Icons.place_outlined,
                      title: 'Set Location',
                      description: 'Choose the location displayed on your profile.',
                      trailing: SettingsFieldAction(
                        label: widget.currentLocation.isEmpty ? 'SET' : 'EDIT',
                        buttonKey: const ValueKey('settings-set-location-button'),
                        onPressed: widget.onSetLocation == null
                            ? null
                            : _handleSetLocationTap,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space4),
                    _buildSectionTitle(context, 'Permissions'),
                    SettingsField(
                      fieldKey: const ValueKey('settings-device-location-field'),
                      icon: Icons.my_location_outlined,
                      title: 'Device Location',
                      description: 'Allow foreground access to location features.',
                      trailing: SettingsFieldAction(
                        label: 'MANAGE',
                        buttonKey: const ValueKey('settings-location-manage'),
                        isBusy: _busyPermissionAction == 'location',
                        onPressed: widget.onManageLocationPermission == null
                            ? null
                            : () => _handlePermissionAction(
                                'location',
                                widget.onManageLocationPermission,
                              ),
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: const ValueKey('settings-camera-field'),
                      icon: Icons.camera_alt_outlined,
                      title: 'Camera',
                      description: 'Manage camera access for profile photos.',
                      trailing: SettingsFieldAction(
                        label: 'MANAGE',
                        buttonKey: const ValueKey('settings-camera-manage'),
                        isBusy: _busyPermissionAction == 'camera',
                        onPressed: widget.onManageCameraPermission == null
                            ? null
                            : () => _handlePermissionAction(
                                'camera',
                                widget.onManageCameraPermission,
                              ),
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: const ValueKey('settings-photos-field'),
                      icon: Icons.photo_library_outlined,
                      title: 'Photos',
                      description: 'Manage photo library access for profile photos.',
                      trailing: SettingsFieldAction(
                        label: 'MANAGE',
                        buttonKey: const ValueKey('settings-photos-manage'),
                        isBusy: _busyPermissionAction == 'photos',
                        onPressed: widget.onManagePhotosPermission == null
                            ? null
                            : () => _handlePermissionAction(
                                'photos',
                                widget.onManagePhotosPermission,
                              ),
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space4),
                    _buildSectionTitle(context, 'Session'),
                    SettingsField(
                      fieldKey: const ValueKey('settings-logout-field'),
                      icon: Icons.logout_rounded,
                      title: 'Log Out',
                      description: 'Sign out from this device.',
                      trailing: SettingsFieldAction(
                        label: 'LOG OUT',
                        buttonKey: const ValueKey('settings-logout-button'),
                        isDestructive: true,
                        isBusy: _isLoggingOut,
                        onPressed: _handleLogoutTap,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space3),
                    Divider(
                      key: const ValueKey('settings-bottom-divider'),
                      height: 1,
                      color: fixback.borderSubtle,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
