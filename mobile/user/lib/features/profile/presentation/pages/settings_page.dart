import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_menu_header.dart';
import '../widgets/settings_field.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    required this.onLogoutTap,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.onManageLocationPermission,
    this.onManageCameraPermission,
    this.onManagePhotosPermission,
    super.key,
  });

  final Future<bool> Function() onLogoutTap;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode)? onThemeModeChanged;
  final Future<void> Function()? onManageLocationPermission;
  final Future<void> Function()? onManageCameraPermission;
  final Future<void> Function()? onManagePhotosPermission;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late ThemeMode _selectedThemeMode;
  bool _isLoggingOut = false;
  String? _busyPermissionAction;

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
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Unable to save your appearance preference.'),
        ),
      );
    }
  }

  Future<void> _handlePermissionAction(
    String action,
    Future<void> Function()? callback,
  ) async {
    if (_busyPermissionAction != null || callback == null) return;

    setState(() => _busyPermissionAction = action);
    try {
      await callback();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Unable to open permission settings.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyPermissionAction = null);
    }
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

  Widget _buildUnavailableStatus() {
    return const SettingsFieldStatus(label: 'SOON');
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
                      description: 'Update the public name shown on your profile.',
                      trailing: _buildUnavailableStatus(),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: const ValueKey('settings-change-password-field'),
                      icon: Icons.lock_outline_rounded,
                      title: 'Change Password',
                      description: 'Update the password used to sign in.',
                      trailing: _buildUnavailableStatus(),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: const ValueKey('settings-set-location-field'),
                      icon: Icons.place_outlined,
                      title: 'Set Location',
                      description: 'Choose the location displayed on your profile.',
                      trailing: _buildUnavailableStatus(),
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
                            : () {
                                _handlePermissionAction(
                                  'location',
                                  widget.onManageLocationPermission,
                                );
                              },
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
                            : () {
                                _handlePermissionAction(
                                  'camera',
                                  widget.onManageCameraPermission,
                                );
                              },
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
                            : () {
                                _handlePermissionAction(
                                  'photos',
                                  widget.onManagePhotosPermission,
                                );
                              },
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
