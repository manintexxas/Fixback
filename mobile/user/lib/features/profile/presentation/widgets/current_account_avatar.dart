import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show FontFeature;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_user_avatar.dart';
import 'package:user/app/shell/widgets/photo_source_popover.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_anchored_dialog.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_icon_action_button.dart';
import 'package:user/features/profile/data/profile_photo_store.dart';
import 'package:user/features/profile/presentation/models/profile_photo_cooldown.dart';
import 'package:user/features/profile/presentation/widgets/profile_photo_crop_dialog.dart';
import 'package:user/features/profile/presentation/widgets/web_profile_camera_dialog.dart';

class CurrentAccountAvatar extends StatefulWidget {
  const CurrentAccountAvatar({
    required this.userID,
    required this.username,
    required this.cooldown,
    required this.refreshCooldown,
    required this.changePhoto,
    required this.isActive,
    this.onCooldownChanged,
    super.key,
  });

  final String userID;
  final String username;
  final ProfilePhotoCooldown cooldown;
  final Future<ProfilePhotoCooldown> Function() refreshCooldown;
  final Future<ProfilePhotoChangeResult> Function() changePhoto;
  final bool isActive;
  final ValueChanged<ProfilePhotoCooldown>? onCooldownChanged;

  @override
  State<CurrentAccountAvatar> createState() => _CurrentAccountAvatarState();
}

class _CurrentAccountAvatarState extends State<CurrentAccountAvatar> {
  static const double _avatarSize = 76;

  final GlobalKey _avatarAnchorKey = GlobalKey();
  final ImagePicker _imagePicker = ImagePicker();
  final ProfilePhotoStore _photoStore = ProfilePhotoStore.instance;
  final PhotoSourcePopoverController _photoSourcePopover =
      PhotoSourcePopoverController();

  late ProfilePhotoCooldown _cooldown;
  bool _isWorking = false;
  bool _isRecoveringLostPhoto = false;
  OverlayEntry? _notificationEntry;
  bool _notificationIsVisible = false;
  Timer? _notificationAutoDismissTimer;
  Timer? _notificationRemovalTimer;

  @override
  void initState() {
    super.initState();
    _cooldown = widget.cooldown;
    unawaited(_loadPhotoSafely());
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_recoverLostProfilePhoto());
      });
    }
  }


  @override
  void dispose() {
    _photoSourcePopover.dismiss();
    _removeNotificationImmediately();
    super.dispose();
  }

  void _removeNotificationImmediately() {
    _notificationAutoDismissTimer?.cancel();
    _notificationRemovalTimer?.cancel();
    _notificationAutoDismissTimer = null;
    _notificationRemovalTimer = null;
    final entry = _notificationEntry;
    _notificationEntry = null;
    _notificationIsVisible = false;
    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
  }

  Future<void> _loadPhotoSafely() async {
    try {
      await _photoStore.loadPhoto(widget.userID);
    } catch (_) {
      // A local-storage read failure falls back to the account initials.
    }
  }

  @override
  void didUpdateWidget(covariant CurrentAccountAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.userID != widget.userID) {
      unawaited(_loadPhotoSafely());
    }

    if (!oldWidget.isActive && widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_recoverLostProfilePhoto());
      });
    }

    if (oldWidget.cooldown != widget.cooldown) {
      _cooldown = widget.cooldown;
    }
  }

  Future<void> _handleTap() async {
    if (_isWorking) return;

    setState(() => _isWorking = true);
    Uint8List? stagedPhoto;
    var browserCameraRequested = false;
    try {
      // Refresh only when the cached state says a cooldown is active. This
      // handles an open app that remains running past the 14-day deadline.
      if (!_cooldown.canChange) {
        _cooldown = await widget.refreshCooldown();
        widget.onCooldownChanged?.call(_cooldown);
        if (!mounted) return;
        if (!_cooldown.canChange) {
          await _showCooldownDialog(_cooldown);
          return;
        }
      }

      final source = await _choosePhotoSource();
      if (!mounted || source == null) return;

      XFile? selectedPhoto;
      if (kIsWeb && source == ImageSource.camera) {
        // Desktop browsers need a live camera preview. The image_picker web
        // capture attribute is only a browser hint and is not a camera UI.
        browserCameraRequested = true;
        selectedPhoto = await WebProfileCameraDialog.show(context);
      } else {
        // Android can destroy MainActivity while the native picker is open.
        if (!kIsWeb) {
          await _photoStore.markPickerRequest(widget.userID);
        }
        try {
          selectedPhoto = await _imagePicker.pickImage(
            source: source,
            maxWidth: 1600,
            maxHeight: 1600,
            imageQuality: 90,
          );
        } finally {
          if (!kIsWeb) {
            await _photoStore.clearPickerRequest(widget.userID);
          }
        }
      }

      if (!mounted || selectedPhoto == null) return;
      final photoBytes = await selectedPhoto.readAsBytes();
      if (photoBytes.isEmpty) {
        throw const FormatException('The selected photo is empty.');
      }

      // Uploaded photos can be positioned and zoomed by the user. Camera
      // captures use a predictable center crop so every avatar stays 1:1.
      final adjustedPhoto = source == ImageSource.gallery
          ? await ProfilePhotoCropDialog.show(context, photoBytes)
          : await ProfilePhotoCropDialog.cropToSquare(photoBytes);
      if (!mounted || adjustedPhoto == null) return;

      stagedPhoto = await _photoStore.stagePhoto(widget.userID, adjustedPhoto);
      final confirmed = await _showPhotoConfirmation(stagedPhoto);
      if (!mounted || confirmed != true) return;

      await _saveStagedPhoto(stagedPhoto);
      stagedPhoto = null;
    } on ApiException catch (error) {
      if (mounted) {
        _showNotification(
          title: 'Profile photo unavailable',
          message: _messageForApiError(error),
          tone: AuthNotificationTone.error,
        );
      }
    } on WebProfileCameraUnavailableException catch (error) {
      if (mounted) {
        _showNotification(
          title: 'Camera unavailable',
          message: error.message,
          tone: AuthNotificationTone.error,
        );
      }
    } on CameraException catch (error) {
      if (mounted) {
        _showNotification(
          title: 'Camera unavailable',
          message: _messageForCameraError(error.code),
          tone: AuthNotificationTone.error,
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        _showNotification(
          title: browserCameraRequested
              ? 'Camera unavailable'
              : 'Photo selection unavailable',
          message: browserCameraRequested
              ? _messageForCameraError(error.code)
              : _messageForPickerError(error.code),
          tone: AuthNotificationTone.error,
        );
      }
    } catch (_) {
      if (mounted) {
        _showNotification(
          title: 'Profile photo unavailable',
          message: 'We could not open or save that photo. Please try again.',
          tone: AuthNotificationTone.error,
        );
      }
    } finally {
      if (stagedPhoto != null) {
        try {
          await _photoStore.discardStagedPhoto(widget.userID);
        } catch (_) {
          // Keep a cleanup failure from masking the selection result.
        }
      }
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<void> _recoverLostProfilePhoto() async {
    if (kIsWeb || _isWorking || _isRecoveringLostPhoto) return;
    _isRecoveringLostPhoto = true;
    setState(() => _isWorking = true);

    Uint8List? stagedPhoto;
    try {
      if (!await _photoStore.hasPendingPickerRequest(widget.userID)) return;

      final lostData = await _imagePicker.retrieveLostData();
      await _photoStore.clearPickerRequest(widget.userID);
      if (lostData.isEmpty) return;

      final files = lostData.files;
      if (files == null || files.isEmpty) {
        if (lostData.exception != null && mounted) {
          _showNotification(
            title: 'Photo selection interrupted',
            message: 'Open Profile and choose your photo again.',
            tone: AuthNotificationTone.warning,
          );
        }
        return;
      }

      final photoBytes = await files.first.readAsBytes();
      final adjustedPhoto = await ProfilePhotoCropDialog.show(
        context,
        photoBytes,
      );
      if (!mounted || adjustedPhoto == null) return;

      stagedPhoto = await _photoStore.stagePhoto(widget.userID, adjustedPhoto);
      if (!mounted) return;

      final confirmed = await _showPhotoConfirmation(stagedPhoto);
      if (!mounted || confirmed != true) return;

      await _saveStagedPhoto(stagedPhoto);
      stagedPhoto = null;
    } catch (_) {
      if (mounted) {
        _showNotification(
          title: 'Photo selection interrupted',
          message: 'Open Profile and choose your photo again.',
          tone: AuthNotificationTone.warning,
        );
      }
    } finally {
      if (stagedPhoto != null) {
        try {
          await _photoStore.discardStagedPhoto(widget.userID);
        } catch (_) {
          // Ignore a secondary cleanup error.
        }
      }
      _isRecoveringLostPhoto = false;
      if (mounted) setState(() => _isWorking = false);
    }
  }

  String _messageForCameraError(String code) {
    final normalized = code.toLowerCase();
    if (normalized.contains('permission') || normalized.contains('denied')) {
      return 'Allow camera access in your browser settings, then try again.';
    }
    if (normalized.contains('notavailable') ||
        normalized.contains('notfound') ||
        normalized.contains('no_device')) {
      return 'No available camera was found on this device.';
    }
    if (normalized.contains('secure') || normalized.contains('https')) {
      return 'Browser camera access requires HTTPS or localhost.';
    }
    return 'The browser could not start the camera. Check camera permission and try again.';
  }

  String _messageForPickerError(String code) {
    final normalized = code.toLowerCase();
    if (normalized.contains('permission') || normalized.contains('denied')) {
      return 'Allow photo access in your browser or device settings, then try again.';
    }
    if (normalized.contains('cancel')) {
      return 'Photo selection was cancelled.';
    }
    return 'The browser could not open the photo selector. Please try again.';
  }

  String _messageForApiError(ApiException error) {
    switch (error.code) {
      case 'request_timeout':
        return 'The request timed out. Your current photo has not been changed.';
      case 'network_unavailable':
        return 'Check your connection and try again. Your current photo is unchanged.';
      case 'unauthorized':
        return 'Your session is no longer available. Sign in again to continue.';
      case 'profile_photo_change_unavailable':
        return 'The photo change could not be confirmed. Please try again.';
      default:
        return 'We could not save your profile photo. Please try again.';
    }
  }

  Future<ImageSource?> _choosePhotoSource() async {
    final action = await _photoSourcePopover.show(
      context: context,
      anchorKey: _avatarAnchorKey,
    );

    switch (action) {
      case PhotoSourceAction.takePhoto:
        return ImageSource.camera;
      case PhotoSourceAction.uploadPhoto:
        return ImageSource.gallery;
      case null:
        return null;
    }
  }

  Future<bool?> _showPhotoConfirmation(Uint8List photo) {
    return showAuthAnchoredDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);
        final theme = Theme.of(dialogContext);

        return AuthAnchoredDialog(
          icon: Icons.photo_camera_back_outlined,
          foregroundColor: colors.info,
          iconBackground: colors.infoContainer,
          title: 'Use This Photo?',
          description:
              'This will become your profile photo on this device. '
              'You can change it again after 14 days.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close photo confirmation',
            semanticLabel: 'Close photo confirmation',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          extra: ClipRRect(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            child: AspectRatio(
              aspectRatio: 1,
              child: Image.memory(
                photo,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => ColoredBox(
                  color: colors.surfaceContainer,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: colors.textSecondary,
                    size: 36,
                  ),
                ),
              ),
            ),
          ),
          actions: SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                'SAVE PHOTO',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showCooldownDialog(ProfilePhotoCooldown cooldown) async {
    final deadline = cooldown.nextAvailableAt;
    final colors = FixbackColors.of(context);

    await showAuthAnchoredDialog<void>(
      context: context,
      builder: (dialogContext) {
        final localDeadline = deadline?.toLocal();
        final dateText = localDeadline == null
            ? 'Your profile photo is available to change now.'
            : '${MaterialLocalizations.of(dialogContext).formatMediumDate(localDeadline)} '
                  'at ${MaterialLocalizations.of(dialogContext).formatTimeOfDay(TimeOfDay.fromDateTime(localDeadline))}.';

        return AuthAnchoredDialog(
          icon: Icons.lock_clock_rounded,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Profile Photo On Cooldown',
          description:
              'You can change your profile photo every 14 days. '
              'Next available: $dateText',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close cooldown information',
            semanticLabel: 'Close cooldown information',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          extra: deadline == null
              ? const SizedBox.shrink()
              : ProfilePhotoCooldownCountdown(cooldown: cooldown),
        );
      },
    );
  }

  Future<void> _saveStagedPhoto(Uint8List stagedPhoto) async {
    var serverAccepted = false;
    try {
      // Only the cooldown request reaches the API. Image bytes remain local.
      final result = await widget.changePhoto();
      if (!result.changed) {
        await _photoStore.discardStagedPhoto(widget.userID);
        if (!mounted) return;
        _cooldown = result.cooldown;
        widget.onCooldownChanged?.call(_cooldown);
        await _showCooldownDialog(result.cooldown);
        return;
      }

      serverAccepted = true;
      var localPersistenceSucceeded = true;
      try {
        await _photoStore.activateStagedPhoto(widget.userID);
      } catch (_) {
        // The backend has accepted the change. Keep the photo visible in this
        // running session even if the browser/device storage reports an error.
        localPersistenceSucceeded = false;
        _photoStore.publishPhoto(widget.userID, stagedPhoto);
      }

      if (!mounted) return;
      _cooldown = result.cooldown;
      widget.onCooldownChanged?.call(_cooldown);
      _showNotification(
        title: 'Profile Photo Updated',
        message: localPersistenceSucceeded
            ? 'Your profile photo has been changed on this device.'
            : 'The change was accepted, but this browser could not save the photo permanently.',
        tone: localPersistenceSucceeded
            ? AuthNotificationTone.success
            : AuthNotificationTone.warning,
      );
    } catch (_) {
      if (!serverAccepted) {
        try {
          await _photoStore.discardStagedPhoto(widget.userID);
        } catch (_) {
          // A failed cleanup must not mask the original change failure.
        }
      }
      rethrow;
    }
  }

  void _showNotification({
    required String title,
    required String message,
    required AuthNotificationTone tone,
  }) {
    _removeNotificationImmediately();

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _notificationIsVisible = true;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayContext) {
        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space3,
                    vertical: FixbackSizes.space2,
                  ),
                  child: AuthFloatingNotification(
                    key: ValueKey('$title:$message'),
                    data: AuthNotificationData(
                      title: title,
                      message: message,
                      tone: tone,
                    ),
                    visible: _notificationIsVisible,
                    onDismiss: _dismissNotification,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    _notificationEntry = entry;
    overlay.insert(entry);
    _notificationAutoDismissTimer = Timer(
      const Duration(seconds: 4),
      _dismissNotification,
    );
  }

  void _dismissNotification() {
    final entry = _notificationEntry;
    if (entry == null) return;

    _notificationAutoDismissTimer?.cancel();
    _notificationAutoDismissTimer = null;
    _notificationIsVisible = false;
    entry.markNeedsBuild();

    _notificationRemovalTimer?.cancel();
    _notificationRemovalTimer = Timer(
      const Duration(milliseconds: 240),
      () {
        if (!identical(_notificationEntry, entry)) return;
        _removeNotificationImmediately();
      },
    );
  }

  String _initials() {
    final value = widget.username.trim().replaceFirst(RegExp(r'^@'), '');
    if (value.isEmpty) return '?';
    final parts = value.split(RegExp(r'[._\s-]+'));
    if (parts.length > 1 && parts[1].isNotEmpty) {
      return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
    }
    return parts.first[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);
    final theme = Theme.of(context);
    final photo = _photoStore.listenableFor(widget.userID);

    return ValueListenableBuilder<Uint8List?>(
      valueListenable: photo,
      builder: (context, file, child) {
        return SizedBox(
          key: _avatarAnchorKey,
          width: _avatarSize,
          height: _avatarSize,
          child: Semantics(
            button: true,
            label: 'Change profile photo',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _isWorking ? null : _handleTap,
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AppUserAvatar(
                      size: _avatarSize,
                      backgroundColor: colors.surfaceContainer,
                      child: file == null
                          ? Text(
                              _initials(),
                              style: theme.textTheme.headlineMedium?.copyWith(
                                color: theme.colorScheme.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            )
                          : Image.memory(
                              file,
                              width: _avatarSize,
                              height: _avatarSize,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  Center(
                                child: Text(
                                  _initials(),
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(
                                    color: theme.colorScheme.onSurface,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    Positioned(
                      right: -4,
                      bottom: -4,
                      child: Container(
                        width: 27,
                        height: 27,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.borderSubtle),
                        ),
                        child: _isWorking
                            ? const SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                ),
                              )
                            : Icon(
                                Icons.photo_camera_outlined,
                                size: 15,
                                color: colors.textSecondary,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ProfilePhotoCooldownCountdown extends StatefulWidget {
  const ProfilePhotoCooldownCountdown({
    required this.cooldown,
    super.key,
  });

  final ProfilePhotoCooldown cooldown;

  @override
  State<ProfilePhotoCooldownCountdown> createState() =>
      _ProfilePhotoCooldownCountdownState();
}

class _ProfilePhotoCooldownCountdownState
    extends State<ProfilePhotoCooldownCountdown> {
  Timer? _timer;
  late Stopwatch _elapsedSinceSync;

  int _remainingHours = 0;

  @override
  void initState() {
    super.initState();
    _elapsedSinceSync = Stopwatch()..start();
    _updateRemaining();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(_updateRemaining);
    });
  }

  @override
  void didUpdateWidget(covariant ProfilePhotoCooldownCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cooldown.serverNow != widget.cooldown.serverNow ||
        oldWidget.cooldown.nextAvailableAt != widget.cooldown.nextAvailableAt) {
      _elapsedSinceSync
        ..reset()
        ..start();
      _updateRemaining();
    }
  }

  void _updateRemaining() {
    final deadline = widget.cooldown.nextAvailableAt;
    if (deadline == null) {
      _remainingHours = 0;
      return;
    }

    // Continue from the server timestamp rather than trusting the device
    // wall clock. Round up so zero is never shown before the server deadline.
    final elapsed = _elapsedSinceSync.elapsed;
    final estimatedServerNow = widget.cooldown.serverNow.add(elapsed);
    final remaining = deadline.difference(estimatedServerNow);
    _remainingHours = remaining <= Duration.zero
        ? 0
        : (remaining.inSeconds + Duration.secondsPerHour - 1) ~/
              Duration.secondsPerHour;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    if (_remainingHours <= 0) {
      return Text(
        'Available now',
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.success,
          fontWeight: FontWeight.w700,
        ),
      );
    }

    final days = _remainingHours ~/ 24;
    final hours = _remainingHours % 24;
    final display = '${days.toString().padLeft(2, '0')}:${hours.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space3,
        vertical: FixbackSizes.space3,
      ),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Remaining',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          _RollingTimeValue(
            value: display,
            color: colors.warning,
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 180),
          ),
        ],
      ),
    );
  }
}

class _ProfilePhotoCooldownCountdownState
    extends State<ProfilePhotoCooldownCountdown> {
  Timer? _timer;
  late Stopwatch _elapsedSinceSync;

  int _remainingHours = 0;

  @override
  void initState() {
    super.initState();
    _elapsedSinceSync = Stopwatch()..start();
    _updateRemaining();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(_updateRemaining);
    });
  }

  @override
  void didUpdateWidget(covariant ProfilePhotoCooldownCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cooldown.serverNow != widget.cooldown.serverNow ||
        oldWidget.cooldown.nextAvailableAt != widget.cooldown.nextAvailableAt) {
      _elapsedSinceSync
        ..reset()
        ..start();
      _updateRemaining();
    }
  }

  void _updateRemaining() {
    final deadline = widget.cooldown.nextAvailableAt;
    if (deadline == null) {
      _remainingHours = 0;
      return;
    }

    // Continue from the server timestamp rather than trusting the device
    // wall clock. Round up so zero is never shown before the server deadline.
    final elapsed = _elapsedSinceSync.elapsed;
    final estimatedServerNow = widget.cooldown.serverNow.add(elapsed);
    final remaining = deadline.difference(estimatedServerNow);
    _remainingHours = remaining <= Duration.zero
        ? 0
        : (remaining.inSeconds + Duration.secondsPerHour - 1) ~/
              Duration.secondsPerHour;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    if (_remainingHours <= 0) {
      return Text(
        'Available now',
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.success,
          fontWeight: FontWeight.w700,
        ),
      );
    }

    final days = _remainingHours ~/ 24;
    final hours = _remainingHours % 24;
    final animationDuration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return Container(
      key: const ValueKey('profile-photo-cooldown-countdown'),
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.space3,
        vertical: FixbackSizes.space3,
      ),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      ),
      child: Center(
        child: Semantics(
          label: 'Remaining $days days and $hours hours',
          child: Row(
            key: const ValueKey('profile-photo-cooldown-countdown-row'),
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'REMAINING',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.35,
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              _RollingTimeValue(
                value: days,
                unit: 'days',
                color: colors.warning,
                unitColor: colors.textSecondary,
                duration: animationDuration,
              ),
              const SizedBox(width: FixbackSizes.space1),
              Text(
                ':',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: FixbackSizes.space1),
              _RollingTimeValue(
                value: hours,
                unit: 'hours',
                color: colors.warning,
                unitColor: colors.textSecondary,
                duration: animationDuration,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RollingTimeValue extends StatelessWidget {
  const _RollingTimeValue({
    required this.value,
    required this.unit,
    required this.color,
    required this.unitColor,
    required this.duration,
  });

  final int value;
  final String unit;
  final Color color;
  final Color unitColor;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final display = value.toString().padLeft(2, '0');
    final numberStyle = theme.textTheme.titleMedium?.copyWith(
      color: color,
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => ClipRect(
            child: FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.5),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
          ),
          child: Text(
            display,
            key: ValueKey(display),
            style: numberStyle,
          ),
        ),
        const SizedBox(width: 3),
        Text(
          unit,
          style: theme.textTheme.labelSmall?.copyWith(
            color: unitColor,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
