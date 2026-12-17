import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/presentation/shared/validation/auth_validators.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_anchored_dialog.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_field_frame.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_icon_action_button.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_morphing_button.dart';
import 'package:user/features/profile/data/indonesia_region_repository.dart';
import 'package:user/features/profile/data/account_settings_api.dart';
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
    this.currentUsername = '',
    this.currentLocation = '',
    this.locationCooldown,
    this.onSetLocation,
    this.onChangeUsername,
    this.loadUsernameState,
    this.onChangePassword,
    this.loadProvinces,
    this.loadRegencies,
    super.key,
  });

  final Future<bool> Function() onLogoutTap;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode mode)? onThemeModeChanged;
  final Future<AuthNotificationData> Function()? onManageLocationPermission;
  final Future<AuthNotificationData> Function()? onManageCameraPermission;
  final Future<AuthNotificationData> Function()? onManagePhotosPermission;

  final String currentUsername;
  final String currentLocation;
  final ProfileLocationCooldown? locationCooldown;
  final Future<ProfileLocationUpdateResult> Function(String locationLabel)?
      onSetLocation;

  /// These callbacks are intentionally separate from account recovery.
  final Future<void> Function(String newUsername)? onChangeUsername;
  final Future<AccountSettingsUsernameState> Function()? loadUsernameState;
  final Future<void> Function(String currentPassword, String newPassword)?
      onChangePassword;

  final Future<List<IndonesiaRegion>> Function()? loadProvinces;
  final Future<List<IndonesiaRegion>> Function(String provinceId)?
      loadRegencies;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with SingleTickerProviderStateMixin {
  late ThemeMode _selectedThemeMode;
  bool _isLoggingOut = false;
  String? _busyPermissionAction;

  final GlobalKey _usernameAnchorKey = GlobalKey();
  final GlobalKey _passwordAnchorKey = GlobalKey();
  final GlobalKey _locationAnchorKey = GlobalKey();
  final GlobalKey _logoutAnchorKey = GlobalKey();

  late final AnimationController _fieldPulseController;
  late final Animation<double> _fieldPulse;

  late final IndonesiaRegionRepository _regionRepository;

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
    _regionRepository = IndonesiaRegionRepository();
    _fieldPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _fieldPulse = TweenSequence<double>([
      TweenSequenceItem(tween: Tween<double>(begin: 0, end: 1), weight: 1),
      TweenSequenceItem(tween: Tween<double>(begin: 1, end: 0), weight: 1),
    ]).animate(CurvedAnimation(
      parent: _fieldPulseController,
      curve: Curves.easeInOutCubic,
    ));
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
    _regionRepository.dispose();
    _fieldPulseController.dispose();
    super.dispose();
  }

  Future<List<IndonesiaRegion>> _loadProvinces() {
    return widget.loadProvinces?.call() ?? _regionRepository.loadProvinces();
  }

  Future<List<IndonesiaRegion>> _loadRegencies(String provinceId) {
    return widget.loadRegencies?.call(provinceId) ??
        _regionRepository.loadRegencies(provinceId);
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

  Future<void> _showAuthResult({
    required String title,
    required String description,
    required IconData icon,
    required Color color,
    required Color background,
    String actionLabel = 'DONE',
  }) async {
    if (!mounted) return;
    await showAuthAnchoredDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AuthAnchoredDialog(
          icon: icon,
          foregroundColor: color,
          iconBackground: background,
          title: title,
          description: description,
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close notification',
            semanticLabel: 'Close notification',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          actions: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AuthFieldFrame.controlHeight),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                ),
              ),
              child: Text(actionLabel),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleChangeUsernameTap() async {
    AccountSettingsUsernameState? usernameState;
    final loadUsernameState = widget.loadUsernameState;
    if (loadUsernameState != null) {
      try {
        usernameState = await loadUsernameState().timeout(
          const Duration(seconds: 12),
        );
      } catch (error) {
        if (mounted) _showFloatingNotification(_credentialFailure(error));
        return;
      }
      if (!mounted) return;

      if (!usernameState.canChange) {
        final availableAt = usernameState.nextAvailableAt?.toLocal();
        final date = availableAt == null
            ? 'after the current 14-day cooldown ends'
            : MaterialLocalizations.of(context).formatMediumDate(availableAt);
        final time = availableAt == null
            ? ''
            : ' at ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(availableAt))}';
        final colors = FixbackColors.of(context);
        await showAuthAnchoredDialog<void>(
          context: context,
          stretch: true,
          builder: (dialogContext) => AuthAnchoredDialog(
            icon: Icons.lock_clock_outlined,
            foregroundColor: colors.warning,
            iconBackground: colors.warningContainer,
            title: 'Username change unavailable',
            description: 'Username changes are limited to once every 14 days.',
            headerAction: AuthIconActionButton(
              icon: Icons.close_rounded,
              tooltip: 'Close username information',
              semanticLabel: 'Close username information',
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
            extra: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthDialogInformationOption(
                  title: 'Current Username',
                  description: '@${usernameState!.username}',
                ),
                const SizedBox(height: FixbackSizes.space3),
                AuthDialogInformationOption(
                  title: 'Available again',
                  description: '$date$time',
                ),
              ],
            ),
            actions: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(AuthFieldFrame.controlHeight),
                ),
                child: const Text('GOT IT'),
              ),
            ),
          ),
        );
        return;
      }
    }

    final currentUsername = usernameState?.username ?? widget.currentUsername;
    final controller = TextEditingController(text: currentUsername);
    final onSave = widget.onChangeUsername;
    var isSaving = false;
    var isSuccess = false;
    var serverError = false;
    var validationError = false;
    String? cooldownHelper;

    await showAuthAnchoredDialog<void>(
      context: context,
      stretch: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final theme = Theme.of(dialogContext);
            final colors = FixbackColors.of(dialogContext);
            final normalized = controller.text.replaceAll(RegExp(r'\s+'), '').toLowerCase();
            final valid = AuthValidators.isUsernameLengthValid(normalized) &&
                normalized != currentUsername.toLowerCase() &&
                !isSaving &&
                cooldownHelper == null &&
                onSave != null;
            final helper = cooldownHelper ?? (validationError
                ? 'Must be between 3 - 30 characters.'
                : serverError
                    ? 'This username is unavailable. Choose another one.'
                    : normalized.isEmpty
                        ? 'Must be between 3 - 30 characters.'
                        : normalized == currentUsername.toLowerCase()
                            ? 'Choose a username different from your current one.'
                            : AuthValidators.isUsernameLengthValid(normalized)
                                ? 'Username format looks good.'
                                : 'Must be between 3 - 30 characters.');

            return AuthAnchoredDialog(
              icon: Icons.alternate_email_rounded,
              foregroundColor: theme.colorScheme.primary,
              iconBackground: theme.colorScheme.primary.withValues(alpha: 0.10),
              title: 'Change Username',
              description: 'Choose the public name displayed on your FIXBACK profile.',
              headerAction: AuthIconActionButton(
                icon: Icons.close_rounded,
                tooltip: 'Close Change Username',
                semanticLabel: 'Close Change Username',
                enabled: !isSaving,
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
              extra: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthDialogInformationOption(
                    title: 'Current Username',
                    description: currentUsername.isEmpty
                        ? 'Unavailable'
                        : '@$currentUsername',
                  ),
                  const SizedBox(height: FixbackSizes.space3),
                  AuthFieldFrame(
                    label: 'Choose Username',
                    placeholder: 'Enter new username',
                    helperText: helper,
                    helperColor: cooldownHelper != null
                        ? colors.warning
                        : validationError ||
                            serverError ||
                            (normalized.isNotEmpty &&
                                (!AuthValidators.isUsernameLengthValid(normalized) ||
                                    normalized == widget.currentUsername.toLowerCase()))
                        ? theme.colorScheme.error
                        : normalized.isNotEmpty &&
                                AuthValidators.isUsernameLengthValid(normalized) &&
                                normalized != widget.currentUsername.toLowerCase()
                            ? colors.success
                            : colors.textSecondary,
                    semanticBorderColor: cooldownHelper != null
                        ? colors.warning
                        : validationError ||
                            serverError ||
                            (normalized.isNotEmpty &&
                                (!AuthValidators.isUsernameLengthValid(normalized) ||
                                    normalized == widget.currentUsername.toLowerCase()))
                        ? theme.colorScheme.error
                        : normalized.isNotEmpty &&
                                AuthValidators.isUsernameLengthValid(normalized) &&
                                normalized != widget.currentUsername.toLowerCase()
                            ? colors.success
                            : null,
                    resetPulse: serverError || validationError ? _fieldPulse : null,
                    inputBuilder: (context, decoration) => TextField(
                      key: const ValueKey('settings-username-input'),
                      controller: controller,
                      enabled: !isSaving,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.none,
                      inputFormatters: [
                        TextInputFormatter.withFunction((oldValue, newValue) {
                          final value = newValue.text.replaceAll(RegExp(r'\s+'), '').toLowerCase();
                          return TextEditingValue(
                            text: value,
                            selection: TextSelection.collapsed(offset: value.length),
                          );
                        }),
                      ],
                      onChanged: (_) => setDialogState(() {
                        validationError = false;
                        serverError = false;
                        cooldownHelper = null;
                      }),
                      style: FixbackTypography.bodyMediumStyle.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                      decoration: decoration,
                    ),
                  ),
                  if (onSave == null) ...[
                    const SizedBox(height: FixbackSizes.space2),
                    Text(
                      'Credential update is not connected to the authenticated account service yet.',
                      style: FixbackTypography.bodySmallStyle.copyWith(
                        color: colors.warning,
                      ),
                    ),
                  ],
                ],
              ),
              actions: SizedBox(
                width: double.infinity,
                child: AuthMorphingButton(
                  buttonKey: const ValueKey('settings-username-save-change'),
                  isLoading: isSaving,
                  isSuccess: isSuccess,
                  isEnabled: valid,
                  onPressed: () async {
                    setDialogState(() {
                      isSaving = true;
                      validationError = false;
                    });
                    try {
                      await onSave!(normalized).timeout(const Duration(seconds: 12));
                      if (!dialogContext.mounted) return;
                      setDialogState(() => isSuccess = true);
                      await Future<void>.delayed(const Duration(milliseconds: 520));
                      if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                      if (mounted) {
                        await _showAuthResult(
                          title: 'Username updated',
                          description: 'Your new username is now active.',
                          icon: Icons.check_circle_outline_rounded,
                          color: colors.success,
                          background: colors.successContainer,
                        );
                      }
                    } catch (error) {
                      if (!dialogContext.mounted) return;
                      setDialogState(() {
                        isSaving = false;
                        isSuccess = false;
                        serverError = error is ApiException &&
                            (error.code == 'username_taken' ||
                                error.code == 'username_already_used');
                        validationError = error is ApiException &&
                            (error.code == 'invalid_username' ||
                                error.code == 'username_unchanged');
                        if (error is ApiException &&
                            error.code == 'username_change_cooldown') {
                          final rawDeadline = error.details?['next_available_at'];
                          final parsedDeadline = rawDeadline is String
                              ? DateTime.tryParse(rawDeadline)?.toLocal()
                              : null;
                          final date = parsedDeadline == null
                              ? 'after the current 14-day cooldown ends'
                              : MaterialLocalizations.of(dialogContext)
                                  .formatMediumDate(parsedDeadline);
                          cooldownHelper =
                              'Username changes are limited to once every 14 days. Available again $date.';
                        }
                      });
                      if (!serverError && !validationError && mounted) {
                        _showFloatingNotification(_credentialFailure(error));
                      }
                    }
                  },
                  idleChild: const Text('SAVE CHANGE'),
                  idleBackgroundColor: theme.colorScheme.primary,
                  idleForegroundColor: theme.colorScheme.onPrimary,
                  disabledIdleBackgroundColor: colors.surfaceContainer,
                  disabledIdleForegroundColor: colors.textSecondary,
                  morphBackgroundColor: colors.success,
                  morphForegroundColor: theme.colorScheme.onPrimary,
                ),
              ),
            );
          },
        );
      },
    );
    controller.dispose();
  }

  Future<void> _handleChangePasswordTap() async {
    final currentController = TextEditingController();
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();
    var obscure = true;
    var isSaving = false;
    var isSuccess = false;
    var serverError = false;

    await showAuthAnchoredDialog<void>(
      context: context,
      stretch: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final theme = Theme.of(dialogContext);
            final colors = FixbackColors.of(dialogContext);
            final currentValid = currentController.text.isNotEmpty;
            final newValid = AuthValidators.isPasswordPolicyValid(passwordController.text);
            final confirmValid = confirmController.text.isNotEmpty &&
                confirmController.text == passwordController.text;
            final canSave = currentValid && newValid && confirmValid &&
                !isSaving && widget.onChangePassword != null;

            Widget passwordField({
              required String label,
              required String hint,
              required TextEditingController controller,
              required String fieldKey,
              required String? helper,
              required bool valid,
              bool showSemanticState = true,
            }) {
              return AuthFieldFrame(
                label: label,
                placeholder: hint,
                helperText: helper,
                helperColor: helper == null || controller.text.isEmpty
                    ? null
                    : valid
                        ? colors.success
                        : theme.colorScheme.error,
                semanticBorderColor: showSemanticState && controller.text.isNotEmpty
                    ? valid
                        ? colors.success
                        : theme.colorScheme.error
                    : null,
                inputBuilder: (context, decoration) => TextField(
                  key: ValueKey(fieldKey),
                  controller: controller,
                  enabled: !isSaving,
                  obscureText: obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.none,
                  onChanged: (_) => setDialogState(() => serverError = false),
                  style: FixbackTypography.bodyMediumStyle.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                  decoration: decoration.copyWith(
                    suffixIcon: IconButton(
                      onPressed: isSaving
                          ? null
                          : () => setDialogState(() => obscure = !obscure),
                      tooltip: obscure ? 'Show password' : 'Hide password',
                      constraints: const BoxConstraints.tightFor(
                        width: AuthFieldFrame.iconControlSize,
                        height: AuthFieldFrame.iconControlSize,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        size: 20,
                        color: colors.textSecondary,
                      ),
                    ),
                    suffixIconConstraints: const BoxConstraints.tightFor(
                      width: AuthFieldFrame.iconControlSize,
                      height: AuthFieldFrame.iconControlSize,
                    ),
                  ),
                ),
              );
            }

            final currentField = passwordField(
              label: 'Current Password',
              hint: 'Enter current password',
              controller: currentController,
              fieldKey: 'settings-current-password-input',
              helper: null,
              valid: currentValid,
              showSemanticState: false,
            );
            final newField = passwordField(
              label: 'New Password',
              hint: 'Create a new password',
              controller: passwordController,
              fieldKey: 'settings-new-password-input',
              helper: passwordController.text.isEmpty
                  ? '8+ characters · Uppercase · Lowercase · Number · Symbol.'
                  : newValid
                      ? 'Password requirements satisfied.'
                      : 'Use 8+ characters with uppercase, lowercase, number and symbol.',
              valid: newValid,
            );
            final confirmField = passwordField(
              label: 'Confirm Password',
              hint: 'Re-enter new password',
              controller: confirmController,
              fieldKey: 'settings-confirm-password-input',
              helper: confirmController.text.isEmpty
                  ? 'Re-enter your new password.'
                  : confirmValid
                      ? 'Passwords match.'
                      : 'Passwords do not match.',
              valid: confirmValid,
            );

            return AuthAnchoredDialog(
              icon: Icons.lock_outline_rounded,
              foregroundColor: theme.colorScheme.primary,
              iconBackground: theme.colorScheme.primary.withValues(alpha: 0.10),
              title: 'Change Password',
              description: 'Enter your current password, then choose a new one.',
              headerAction: AuthIconActionButton(
                icon: Icons.close_rounded,
                tooltip: 'Close Change Password',
                semanticLabel: 'Close Change Password',
                enabled: !isSaving,
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
              extra: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  currentField,
                  const SizedBox(height: FixbackSizes.space2),
                  newField,
                  const SizedBox(height: FixbackSizes.space2),
                  confirmField,
                  if (serverError) ...[
                    const SizedBox(height: FixbackSizes.space2),
                    Text(
                      'The current password could not be verified.',
                      style: FixbackTypography.bodySmallStyle.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  if (widget.onChangePassword == null) ...[
                    const SizedBox(height: FixbackSizes.space2),
                    Text(
                      'Credential update is not connected to the authenticated account service yet.',
                      style: FixbackTypography.bodySmallStyle.copyWith(
                        color: colors.warning,
                      ),
                    ),
                  ],
                ],
              ),
              actions: SizedBox(
                width: double.infinity,
                child: AuthMorphingButton(
                  buttonKey: const ValueKey('settings-password-save-change'),
                  isLoading: isSaving,
                  isSuccess: isSuccess,
                  isEnabled: canSave,
                  onPressed: () async {
                    setDialogState(() => isSaving = true);
                    try {
                      await widget.onChangePassword!(
                        currentController.text,
                        passwordController.text,
                      ).timeout(const Duration(seconds: 12));
                      if (!dialogContext.mounted) return;
                      setDialogState(() => isSuccess = true);
                      await Future<void>.delayed(const Duration(milliseconds: 520));
                      if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                      if (mounted) {
                        await _showAuthResult(
                          title: 'Password updated',
                          description: 'Your account password has been changed.',
                          icon: Icons.check_circle_outline_rounded,
                          color: colors.success,
                          background: colors.successContainer,
                        );
                      }
                    } catch (error) {
                      if (!dialogContext.mounted) return;
                      setDialogState(() {
                        isSaving = false;
                        isSuccess = false;
                        serverError = error is ApiException &&
                            (error.code == 'invalid_current_password' ||
                                error.code == 'invalid_credentials');
                      });
                      if (!serverError && mounted) {
                        _showFloatingNotification(_credentialFailure(error));
                      }
                    }
                  },
                  idleChild: const Text('SAVE CHANGE'),
                  idleBackgroundColor: theme.colorScheme.primary,
                  idleForegroundColor: theme.colorScheme.onPrimary,
                  disabledIdleBackgroundColor: colors.surfaceContainer,
                  disabledIdleForegroundColor: colors.textSecondary,
                  morphBackgroundColor: colors.success,
                  morphForegroundColor: theme.colorScheme.onPrimary,
                ),
              ),
            );
          },
        );
      },
    );

    currentController.dispose();
    passwordController.dispose();
    confirmController.dispose();
  }

  AuthNotificationData _credentialFailure(Object error) {
    if (error is ApiException) {
      if (error.code == 'account_settings_migration_required') {
        return const AuthNotificationData(
          title: 'Settings database update required',
          message: 'The API database has not applied migration 000025. Apply the migration, then restart the API.',
          tone: AuthNotificationTone.error,
        );
      }
      if (error.code == 'invalid_current_password') {
        return const AuthNotificationData(
          title: 'Current password is incorrect',
          message: 'Check your current password and try again.',
          tone: AuthNotificationTone.warning,
        );
      }
      if (error.code == 'invalid_password') {
        return const AuthNotificationData(
          title: 'New password is invalid',
          message: 'Use at least 8 characters with uppercase, lowercase, number and symbol.',
          tone: AuthNotificationTone.warning,
        );
      }
      if (error.code == 'password_unchanged') {
        return const AuthNotificationData(
          title: 'Choose a new password',
          message: 'Your new password must be different from your current password.',
          tone: AuthNotificationTone.warning,
        );
      }
      if (error.code == 'credentials_changed_retry') {
        return const AuthNotificationData(
          title: 'Account changed elsewhere',
          message: 'Your credentials changed in another session. Reopen Settings and try again.',
          tone: AuthNotificationTone.warning,
        );
      }
      if (error.code == 'account_settings_unavailable') {
        return const AuthNotificationData(
          title: 'Account settings unavailable',
          message: 'The server could not complete this update. Check the API logs for auth.account_settings.',
          tone: AuthNotificationTone.error,
        );
      }
      if (error.isRequestTimeout) {
        return const AuthNotificationData(
          title: 'Request timed out',
          message: 'The server took too long to update your account.',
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
    }
    return const AuthNotificationData(
      title: 'Account update failed',
      message: 'FIXBACK could not save this change. Please try again.',
      tone: AuthNotificationTone.error,
    );
  }

  Future<void> _handleSetLocationTap() async {
    final onSave = widget.onSetLocation;
    if (onSave == null) {
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Location service unavailable',
          message: 'FIXBACK could not connect the location update service. Please retry after reconnecting.',
          tone: AuthNotificationTone.error,
        ),
      );
      return;
    }

    final cooldown = _locationCooldown;
    final nextAvailableAt = cooldown.nextAvailableAt;
    if (!cooldown.canChange && nextAvailableAt != null) {
      final next = nextAvailableAt.toLocal();
      final date = MaterialLocalizations.of(context).formatMediumDate(next);
      final time = MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(next),
      );
      final colors = FixbackColors.of(context);
      await showAuthAnchoredDialog<void>(
        context: context,
        stretch: true,
        builder: (dialogContext) => AuthAnchoredDialog(
          icon: Icons.lock_clock_outlined,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Location change unavailable',
          description: 'You can change your profile location once every 14 days.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close location information',
            semanticLabel: 'Close location information',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          extra: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthDialogInformationOption(
                title: 'Current Location',
                description: widget.currentLocation.isEmpty
                    ? 'Not set'
                    : widget.currentLocation,
              ),
              const SizedBox(height: FixbackSizes.space3),
              AuthDialogInformationOption(
                title: 'Available again',
                description: '$date at $time',
              ),
            ],
          ),
          actions: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AuthFieldFrame.controlHeight),
              ),
              child: const Text('GOT IT'),
            ),
          ),
        ),
      );
      return;
    }

    List<IndonesiaRegion> provinces;
    try {
      provinces = await _loadProvinces().timeout(const Duration(seconds: 12));
    } catch (_) {
      if (mounted) {
        _showFloatingNotification(
          const AuthNotificationData(
            title: 'Locations unavailable',
            message: 'The province list could not be loaded. Check your connection and retry.',
            tone: AuthNotificationTone.error,
          ),
        );
      }
      return;
    }

    if (!mounted) return;

    IndonesiaRegion? selectedProvince;
    IndonesiaRegion? selectedRegency;
    List<IndonesiaRegion> regencies = const [];
    String provinceQuery = '';
    String regencyQuery = '';
    bool loadingRegencies = false;
    bool regencyLoadFailed = false;
    bool isSaving = false;
    bool isSuccess = false;

    final result = await showAuthAnchoredDialog<ProfileLocationUpdateResult>(
      context: context,
      stretch: true,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final theme = Theme.of(dialogContext);
          final colors = FixbackColors.of(dialogContext);
          final chosenLabel = selectedProvince == null || selectedRegency == null
              ? ''
              : '${selectedRegency!.name}, ${selectedProvince!.name}';
          final hasChanged = chosenLabel.isNotEmpty &&
              chosenLabel.toLowerCase() != widget.currentLocation.trim().toLowerCase();

          return AuthAnchoredDialog(
            icon: Icons.place_outlined,
            foregroundColor: theme.colorScheme.primary,
            iconBackground: theme.colorScheme.primary.withValues(alpha: 0.10),
            title: 'Set Location',
            description: 'Choose the province and city or regency shown on your profile.',
            headerAction: AuthIconActionButton(
              icon: Icons.close_rounded,
              tooltip: 'Close Set Location',
              semanticLabel: 'Close Set Location',
              enabled: !isSaving,
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
            extra: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthDialogInformationOption(
                  title: 'Current Location',
                  description: widget.currentLocation.isEmpty
                      ? 'Not set'
                      : widget.currentLocation,
                ),
                const SizedBox(height: FixbackSizes.space3),
                _RegionAutocompleteField(
                  key: const ValueKey('settings-province-autocomplete'),
                  fieldKey: const ValueKey('settings-province-input'),
                  label: 'Province',
                  placeholder: 'Choose a province',
                  regions: provinces,
                  selectedRegion: selectedProvince,
                  onQueryChanged: (value) => setDialogState(() {
                    provinceQuery = value;
                    selectedProvince = null;
                    selectedRegency = null;
                    regencies = const [];
                    regencyQuery = '';
                  }),
                  onSelected: (region) async {
                    setDialogState(() {
                      selectedProvince = region;
                      selectedRegency = null;
                      regencies = const [];
                      loadingRegencies = true;
                      regencyLoadFailed = false;
                      regencyQuery = '';
                    });
                    try {
                      final loaded = await _loadRegencies(region.id)
                          .timeout(const Duration(seconds: 12));
                      if (!dialogContext.mounted) return;
                      setDialogState(() {
                        regencies = loaded;
                        loadingRegencies = false;
                        regencyLoadFailed = false;
                      });
                    } catch (_) {
                      if (!dialogContext.mounted) return;
                      setDialogState(() {
                        loadingRegencies = false;
                        regencyLoadFailed = true;
                      });
                    }
                  },
                  helperText: provinceQuery.trim().isNotEmpty &&
                          selectedProvince == null &&
                          !provinces.any((item) => item.name.toLowerCase().contains(provinceQuery.trim().toLowerCase()))
                      ? 'Province not found.'
                      : 'Select a province from the available list.',
                  helperColor: provinceQuery.trim().isNotEmpty &&
                          selectedProvince == null &&
                          !provinces.any((item) => item.name.toLowerCase().contains(provinceQuery.trim().toLowerCase()))
                      ? theme.colorScheme.error
                      : null,
                ),
                const SizedBox(height: FixbackSizes.space3),
                if (loadingRegencies)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: FixbackSizes.space2),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else
                  _RegionAutocompleteField(
                    key: const ValueKey('settings-regency-autocomplete'),
                    fieldKey: const ValueKey('settings-regency-input'),
                    label: 'City / Regency',
                    placeholder: selectedProvince == null
                        ? 'Choose a province first'
                        : 'Choose a city or regency',
                    regions: regencies,
                    enabled: selectedProvince != null && !isSaving,
                    selectedRegion: selectedRegency,
                    onQueryChanged: (value) => setDialogState(() {
                      regencyQuery = value;
                      selectedRegency = null;
                    }),
                    onSelected: (region) => setDialogState(() {
                      selectedRegency = region;
                    }),
                    helperText: selectedProvince == null
                        ? 'Select a province first.'
                        : regencyLoadFailed
                            ? 'City / regency list could not be loaded. Select the province again.'
                            : regencyQuery.trim().isNotEmpty &&
                                selectedRegency == null &&
                                !regencies.any((item) => item.name.toLowerCase().contains(regencyQuery.trim().toLowerCase()))
                            ? 'City / regency not found.'
                            : 'Select a city or regency from the list.',
                    helperColor: regencyLoadFailed ||
                            (selectedProvince != null &&
                            regencyQuery.trim().isNotEmpty &&
                            selectedRegency == null &&
                            !regencies.any((item) => item.name.toLowerCase().contains(regencyQuery.trim().toLowerCase())))
                        ? theme.colorScheme.error
                        : null,
                  ),
              ],
            ),
            actions: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: AuthMorphingButton(
                    buttonKey: const ValueKey('settings-location-save-change'),
                    isLoading: isSaving,
                    isSuccess: isSuccess,
                    isEnabled: hasChanged && !isSaving,
                    onPressed: () async {
                      setDialogState(() => isSaving = true);
                      try {
                        final updated = await onSave(chosenLabel)
                            .timeout(const Duration(seconds: 12));
                        if (!dialogContext.mounted) return;
                        setDialogState(() => isSuccess = true);
                        await Future<void>.delayed(const Duration(milliseconds: 520));
                        if (dialogContext.mounted) Navigator.of(dialogContext).pop(updated);
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        Navigator.of(dialogContext).pop();
                        if (mounted) _showFloatingNotification(_locationUpdateFailure(error));
                      }
                    },
                    idleChild: const Text('SAVE CHANGE'),
                    idleBackgroundColor: theme.colorScheme.primary,
                    idleForegroundColor: theme.colorScheme.onPrimary,
                    disabledIdleBackgroundColor: colors.surfaceContainer,
                    disabledIdleForegroundColor: colors.textSecondary,
                    morphBackgroundColor: colors.success,
                    morphForegroundColor: theme.colorScheme.onPrimary,
                  ),
                ),
                const SizedBox(height: FixbackSizes.space2),
                Text(
                  'You can change your profile location again after 14 days.',
                  textAlign: TextAlign.center,
                  style: FixbackTypography.bodySmallStyle.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (!mounted || result == null) return;
    if (result.changed) {
      final colors = FixbackColors.of(context);
      await _showAuthResult(
        title: 'Location updated',
        description: 'Your profile location is now ${result.locationLabel}.',
        icon: Icons.check_circle_outline_rounded,
        color: colors.success,
        background: colors.successContainer,
      );
    } else {
      final next = result.cooldown.nextAvailableAt?.toLocal();
      final date = next == null
          ? 'after the current cooldown ends'
          : MaterialLocalizations.of(context).formatMediumDate(next);
      final colors = FixbackColors.of(context);
      await _showAuthResult(
        title: 'Location change unavailable',
        description: 'Your current location was kept. You can change it again $date.',
        icon: Icons.lock_clock_outlined,
        color: colors.warning,
        background: colors.warningContainer,
        actionLabel: 'GOT IT',
      );
    }
  }

  AuthNotificationData _locationUpdateFailure(Object error) {
    if (error is ApiException) {
      if (error.code == 'request_timeout' || error.isRequestTimeout) {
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
          message: 'Choose a valid province and city or regency.',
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
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final confirmed = await showAuthAnchoredDialog<bool>(
      context: context,
      builder: (dialogContext) => AuthAnchoredDialog(
        icon: Icons.logout_rounded,
        foregroundColor: theme.colorScheme.error,
        iconBackground: colors.errorContainer,
        title: 'Log Out?',
        description: 'Are you sure you want to log out of this account?',
        headerAction: AuthIconActionButton(
          icon: Icons.close_rounded,
          tooltip: 'Close Log Out confirmation',
          semanticLabel: 'Close Log Out confirmation',
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        actions: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(AuthFieldFrame.controlHeight),
                ),
                child: const Text('CANCEL'),
              ),
            ),
            const SizedBox(width: FixbackSizes.space2),
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                  minimumSize: const Size.fromHeight(AuthFieldFrame.controlHeight),
                ),
                child: const Text('LOG OUT'),
              ),
            ),
          ],
        ),
      ),
    );

    if (!mounted || confirmed != true) return;
    setState(() => _isLoggingOut = true);

    var didLogout = false;
    try {
      didLogout = await widget.onLogoutTap();
    } catch (_) {
      didLogout = false;
    }

    if (!mounted) return;
    if (didLogout) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      setState(() => _isLoggingOut = false);
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Log out failed',
          message: 'FIXBACK could not end this session. Please try again.',
          tone: AuthNotificationTone.error,
        ),
      );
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
        ? (theme.brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light)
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
                      fieldKey: _usernameAnchorKey,
                      icon: Icons.alternate_email_rounded,
                      title: 'Change Username',
                      description: 'Update the public name shown on your profile.',
                      trailing: SettingsFieldAction(
                        label: 'CHANGE',
                        buttonKey: const ValueKey('settings-change-username-button'),
                        onPressed: _handleChangeUsernameTap,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: _passwordAnchorKey,
                      icon: Icons.lock_outline_rounded,
                      title: 'Change Password',
                      description: 'Update the password used to sign in.',
                      trailing: SettingsFieldAction(
                        label: 'CHANGE',
                        buttonKey: const ValueKey('settings-change-password-button'),
                        onPressed: _handleChangePasswordTap,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    SettingsField(
                      fieldKey: _locationAnchorKey,
                      icon: Icons.place_outlined,
                      title: 'Set Location',
                      description: 'Choose the province and city displayed on your profile.',
                      trailing: SettingsFieldAction(
                        label: widget.currentLocation.isEmpty ? 'SET' : 'CHANGE',
                        buttonKey: const ValueKey('settings-set-location-button'),
                        onPressed: _handleSetLocationTap,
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
                            : () => _handlePermissionAction('location', widget.onManageLocationPermission),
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
                            : () => _handlePermissionAction('camera', widget.onManageCameraPermission),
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
                            : () => _handlePermissionAction('photos', widget.onManagePhotosPermission),
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space4),
                    _buildSectionTitle(context, 'Session'),
                    SettingsField(
                      fieldKey: _logoutAnchorKey,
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

class _RegionAutocompleteField extends StatefulWidget {
  const _RegionAutocompleteField({
    required this.fieldKey,
    required this.label,
    required this.placeholder,
    required this.regions,
    required this.onQueryChanged,
    required this.onSelected,
    required this.helperText,
    this.helperColor,
    this.selectedRegion,
    this.enabled = true,
    super.key,
  });

  final Key fieldKey;
  final String label;
  final String placeholder;
  final List<IndonesiaRegion> regions;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<IndonesiaRegion> onSelected;
  final String helperText;
  final Color? helperColor;
  final IndonesiaRegion? selectedRegion;
  final bool enabled;

  @override
  State<_RegionAutocompleteField> createState() =>
      _RegionAutocompleteFieldState();
}

class _RegionAutocompleteFieldState extends State<_RegionAutocompleteField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.selectedRegion?.name ?? '',
    );
    _focusNode = FocusNode();
  }

  @override
  void didUpdateWidget(covariant _RegionAutocompleteField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = widget.selectedRegion;
    if (selected != null && selected.id != oldWidget.selectedRegion?.id) {
      _controller.value = TextEditingValue(
        text: selected.name,
        selection: TextSelection.collapsed(offset: selected.name.length),
      );
      _expanded = false;
    }
    if (!widget.enabled) {
      _expanded = false;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  List<IndonesiaRegion> get _matchingRegions {
    final query = _controller.text.trim().toLowerCase();
    return widget.regions.where((region) {
      return query.isEmpty || region.name.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  void _toggleOptions() {
    if (!widget.enabled) return;
    if (_expanded) {
      setState(() => _expanded = false);
      _focusNode.unfocus();
      return;
    }
    setState(() => _expanded = true);
    _focusNode.requestFocus();
  }

  void _selectRegion(IndonesiaRegion region) {
    _controller.value = TextEditingValue(
      text: region.name,
      selection: TextSelection.collapsed(offset: region.name.length),
    );
    setState(() => _expanded = false);
    _focusNode.unfocus();
    widget.onSelected(region);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final matches = _matchingRegions;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AuthFieldFrame(
          label: widget.label,
          placeholder: widget.placeholder,
          helperText: widget.helperText,
          helperColor: widget.helperColor,
          inputBuilder: (context, decoration) => TextField(
            key: widget.fieldKey,
            controller: _controller,
            focusNode: _focusNode,
            enabled: widget.enabled,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.words,
            onTap: () {
              if (!_expanded) setState(() => _expanded = true);
            },
            onChanged: (value) {
              widget.onQueryChanged(value);
              if (!_expanded) setState(() => _expanded = true);
            },
            style: FixbackTypography.bodyMediumStyle.copyWith(
              color: theme.colorScheme.onSurface,
            ),
            decoration: decoration.copyWith(
              suffixIcon: IconButton(
                onPressed: widget.enabled ? _toggleOptions : null,
                tooltip: _expanded ? 'Hide ${widget.label} options' : 'Show ${widget.label} options',
                icon: AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.expand_more_rounded,
                    color: widget.enabled
                        ? colors.textSecondary
                        : colors.textSecondary.withValues(alpha: 0.45),
                  ),
                ),
              ),
              suffixIconConstraints: const BoxConstraints.tightFor(
                width: AuthFieldFrame.iconControlSize,
                height: AuthFieldFrame.iconControlSize,
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_expanded || !widget.enabled
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: FixbackSizes.space1),
                  child: Material(
                    color: theme.colorScheme.surface,
                    elevation: 5,
                    shadowColor: theme.colorScheme.shadow.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 216),
                      child: matches.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(FixbackSizes.space3),
                              child: Text(
                                'No matching ${widget.label.toLowerCase()} found.',
                                style: FixbackTypography.bodySmallStyle.copyWith(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              physics: const ClampingScrollPhysics(),
                              itemCount: matches.length,
                              separatorBuilder: (_, _) => Divider(
                                height: 1,
                                thickness: 1,
                                color: colors.borderSubtle,
                              ),
                              itemBuilder: (context, index) {
                                final region = matches[index];
                                final selected =
                                    widget.selectedRegion?.id == region.id;
                                return Material(
                                  color: selected
                                      ? theme.colorScheme.primary.withValues(alpha: 0.08)
                                      : Colors.transparent,
                                  child: InkWell(
                                    onTap: () => _selectRegion(region),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: FixbackSizes.space3,
                                        vertical: FixbackSizes.space2,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              region.name,
                                              style: FixbackTypography.bodyMediumStyle.copyWith(
                                                color: theme.colorScheme.onSurface,
                                              ),
                                            ),
                                          ),
                                          if (selected)
                                            Icon(
                                              Icons.check_rounded,
                                              size: FixbackSizes.iconSmall,
                                              color: theme.colorScheme.primary,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
