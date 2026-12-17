import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/app/shell/widgets/photo_source_popover.dart';
import 'package:image_picker/image_picker.dart';

import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/core/location/photo_capture_page.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_anchored_dialog.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_floating_notification.dart';
import 'package:user/features/auth/presentation/shared/widgets/auth_icon_action_button.dart';
import 'package:user/core/media/photo_adjustment_dialog.dart';
import 'package:user/core/network/api_exception.dart';
import 'package:user/features/media/data/media_inspection_api.dart';
import 'package:user/features/posts/data/posts_api.dart';
import 'package:user/features/social/data/social_api.dart';
import 'package:user/features/media/presentation/widgets/media_inspection_details.dart';
import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/home/presentation/widgets/home_post_composer_card.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';
import 'package:user/features/home/presentation/widgets/home_profile_motion.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.composerRequest,
    this.postDetailExpanded,
    this.inspectMedia,
    this.postsApi,
    this.socialApi,
    @visibleForTesting this.initialFeedForTesting = const <HomePreviewPostData>[],
  });

  final ValueListenable<int>? composerRequest;
  final ValueNotifier<bool>? postDetailExpanded;
  final Future<MediaInspectionResult> Function(Uint8List originalBytes)? inspectMedia;
  final PostsApi? postsApi;
  final SocialApi? socialApi;

  /// Test seam. The authenticated runtime feed is always loaded from PostsApi.
  @visibleForTesting
  final List<HomePreviewPostData> initialFeedForTesting;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with TickerProviderStateMixin {
  final _accountSearchController = TextEditingController();
  final _composerAddButtonKey = GlobalKey();
  final _selectedPhotoPreviewKey = GlobalKey();
  final _imagePicker = ImagePicker();
  final _locationPermissionService = LocationPermissionService();
  final _postLocationLabelController = TextEditingController();

  final PhotoSourcePopoverController _photoSourcePopover =
      PhotoSourcePopoverController();
  OverlayEntry? _profileOverlayEntry;
  Uint8List? _originalSelectedPhoto;
  Uint8List? _selectedPhoto;
  PhotoCaptureResult? _selectedCaptureEvidence;
  PostLocation? _selectedPostLocation;
  bool _isResolvingPostLocation = false;
  int _postLocationRequestGeneration = 0;
  bool _isPickingPhoto = false;
  int _lastComposerRequest = 0;
  String? _selectedClientRequestID;
  List<HomePreviewPostData> _feedPosts = <HomePreviewPostData>[];
  OverlayEntry? _notificationEntry;
  Timer? _notificationDismissTimer;
  Timer? _notificationRemoveTimer;
  bool _notificationVisible = false;

  final GlobalKey _explorationHostKey = GlobalKey();
  final HomeProfileSheetController _profileSheetController =
      HomeProfileSheetController();
  late final AnimationController _postTransitionController;
  late final AnimationController _profileTransitionController;

  HomePreviewPostData? _activePost;
  HomeProfilePreviewData? _activeProfile;
  Rect? _postSourceRect;
  bool _isProfileClosing = false;
  bool _focusCommentsOnNextPostOpen = false;
  bool _socialActionsEnabled = false;
  bool _isFeedLoading = false;
  bool _feedLoadFailed = false;

  @override
  void initState() {
    super.initState();
    _feedPosts = List<HomePreviewPostData>.of(widget.initialFeedForTesting);
    _isFeedLoading = widget.postsApi != null;
    _postTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1320),
      reverseDuration: const Duration(milliseconds: 1200),
    );
    _profileTransitionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 720),
      reverseDuration: const Duration(milliseconds: 620),
    );
    _lastComposerRequest = widget.composerRequest?.value ?? 0;
    widget.composerRequest?.addListener(_handleComposerRequest);
    if (widget.postsApi != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadFeed());
      });
    }
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.postsApi != widget.postsApi) {
      if (widget.postsApi == null) {
        setState(() {
        _feedPosts = <HomePreviewPostData>[];
        _socialActionsEnabled = false;
        _isFeedLoading = false;
        _feedLoadFailed = false;
      });
      } else {
        unawaited(_loadFeed());
      }
    }
    if (oldWidget.composerRequest == widget.composerRequest) return;
    oldWidget.composerRequest?.removeListener(_handleComposerRequest);
    _lastComposerRequest = widget.composerRequest?.value ?? 0;
    widget.composerRequest?.addListener(_handleComposerRequest);
  }

  void _setPostDetailExpanded(bool expanded) {
    final notifier = widget.postDetailExpanded;
    if (notifier != null && notifier.value != expanded) {
      notifier.value = expanded;
    }
  }

  void _handleComposerRequest() {
    final request = widget.composerRequest?.value ?? _lastComposerRequest;
    if (request == _lastComposerRequest) return;
    _lastComposerRequest = request;

    if (mounted) unawaited(_showPhotoSourcePopover());
  }

  @override
  void dispose() {
    widget.composerRequest?.removeListener(_handleComposerRequest);
    _removePhotoSourcePopover();
    _removeProfileOverlay();
    _notificationDismissTimer?.cancel();
    _notificationRemoveTimer?.cancel();
    _notificationEntry?.remove();
    _notificationEntry = null;
    if (widget.postDetailExpanded?.value == true) {
      widget.postDetailExpanded!.value = false;
    }
    _postLocationRequestGeneration++;
    _accountSearchController.dispose();
    _postLocationLabelController.dispose();
    _postTransitionController.dispose();
    _profileTransitionController.dispose();
    super.dispose();
  }

  Future<void> _showPhotoSourcePopover() async {
    if (_isPickingPhoto ||
        _selectedPhoto != null ||
        _photoSourcePopover.isOpen) {
      return;
    }

    final action = await _photoSourcePopover.show(
      context: context,
      anchorKey: _composerAddButtonKey,
    );
    if (!mounted || action == null) return;
    _handleComposerAction(action);
  }

  void _removePhotoSourcePopover() {
    _photoSourcePopover.dismiss();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_isPickingPhoto || _selectedPhoto != null) return;
    setState(() => _isPickingPhoto = true);

    try {
      late final Uint8List originalBytes;
      PhotoCaptureResult? captureEvidence;

      if (source == ImageSource.camera) {
        final access =
            await _locationPermissionService.requestForegroundAccess();
        if (access != ForegroundLocationAccess.available) {
          if (mounted) await showLocationAccessGuidance(context, access);
          return;
        }

        if (!mounted) return;
        final capture = await Navigator.of(context).push<PhotoCaptureResult>(
          MaterialPageRoute<PhotoCaptureResult>(
            builder: (_) => const PhotoCapturePage(),
          ),
        );
        if (!mounted || capture == null) return;

        originalBytes = capture.bytes;
        captureEvidence = capture;
      } else {
        // Keep the original gallery bytes intact for the later SecureImage
        // evidence inspection. Only the local preview is cropped/re-encoded.
        final file = await _imagePicker.pickImage(source: source);
        if (file == null) return;
        originalBytes = await file.readAsBytes();
      }

      if (!mounted) return;
      final adjustedPreview = await PhotoAdjustmentDialog.show(
        context,
        originalBytes,
        aspectRatio: 16 / 10,
      );
      if (!mounted || adjustedPreview == null) return;

      setState(() {
        _originalSelectedPhoto = originalBytes;
        _selectedPhoto = adjustedPreview;
        _selectedCaptureEvidence = captureEvidence;
        _postLocationRequestGeneration++;
        _isResolvingPostLocation = false;
        _selectedPostLocation = null;
        _postLocationLabelController.clear();
        _selectedClientRequestID = widget.postsApi?.newClientRequestID();
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to open or adjust the selected photo.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  Future<void> _editSelectedPhoto() async {
    final originalBytes = _originalSelectedPhoto;
    if (originalBytes == null || _isPickingPhoto) return;

    setState(() => _isPickingPhoto = true);
    try {
      final adjustedPreview = await PhotoAdjustmentDialog.show(
        context,
        originalBytes,
        aspectRatio: 16 / 10,
      );
      if (!mounted || adjustedPreview == null) return;

      setState(() => _selectedPhoto = adjustedPreview);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to adjust this photo. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  Future<void> _togglePostLocation() async {
    if (_isResolvingPostLocation || _isPickingPhoto) return;

    if (_selectedPostLocation != null) {
      _postLocationRequestGeneration++;
      setState(() {
        _isResolvingPostLocation = false;
        _selectedPostLocation = null;
        _postLocationLabelController.clear();
      });
      return;
    }

    final requestGeneration = ++_postLocationRequestGeneration;
    final selectedRequestID = _selectedClientRequestID;
    setState(() => _isResolvingPostLocation = true);
    try {
      final capture = _selectedCaptureEvidence;
      late final double latitude;
      late final double longitude;

      if (capture != null) {
        latitude = capture.latitude;
        longitude = capture.longitude;
        if (!capture.accuracyMeters.isFinite ||
            capture.accuracyMeters <= 0 ||
            capture.accuracyMeters > 50) {
          throw const _PostLocationException(
            'The captured GPS accuracy is too low. Remove the photo and capture it again in a clearer area.',
          );
        }
      } else {
        final access =
            await _locationPermissionService.requestForegroundAccess();
        if (access != ForegroundLocationAccess.available) {
          if (mounted) await showLocationAccessGuidance(context, access);
          return;
        }

        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        );
        final age = DateTime.now().difference(position.timestamp);
        if (!position.latitude.isFinite ||
            !position.longitude.isFinite ||
            !position.accuracy.isFinite ||
            position.accuracy <= 0 ||
            position.accuracy > 50 ||
            age.isNegative ||
            age > const Duration(minutes: 1)) {
          throw const _PostLocationException(
            'FIXBACK could not get an accurate, recent location. Try again in an open area.',
          );
        }
        latitude = position.latitude;
        longitude = position.longitude;
      }

      if (!mounted ||
          requestGeneration != _postLocationRequestGeneration ||
          selectedRequestID != _selectedClientRequestID) {
        return;
      }
      setState(() {
        _selectedPostLocation = PostLocation(
          latitude: latitude,
          longitude: longitude,
        );
      });
    } on _PostLocationException catch (error) {
      if (!mounted || requestGeneration != _postLocationRequestGeneration) return;
      _showFloatingNotification(
        AuthNotificationData(
          title: 'Location unavailable',
          message: error.message,
          tone: AuthNotificationTone.warning,
        ),
      );
    } on LocationServiceDisabledException {
      if (!mounted || requestGeneration != _postLocationRequestGeneration) return;
      await showLocationAccessGuidance(
        context,
        ForegroundLocationAccess.serviceDisabled,
      );
    } on PermissionDeniedException {
      if (!mounted || requestGeneration != _postLocationRequestGeneration) return;
      await showLocationAccessGuidance(
        context,
        ForegroundLocationAccess.permissionDenied,
      );
    } catch (_) {
      if (!mounted || requestGeneration != _postLocationRequestGeneration) return;
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Location unavailable',
          message: 'FIXBACK could not read your current location. Please try again.',
          tone: AuthNotificationTone.warning,
        ),
      );
    } finally {
      if (mounted &&
          requestGeneration == _postLocationRequestGeneration) {
        setState(() => _isResolvingPostLocation = false);
      }
    }
  }

  Future<void> _confirmPhotoUpload() async {
    final original = _originalSelectedPhoto;
    if (original == null || _selectedPhoto == null || _isPickingPhoto) return;

    if (widget.postsApi != null) {
      await _analyzeAndPreviewPost(original);
      return;
    }

    final inspectMedia = widget.inspectMedia;
    if (inspectMedia == null) {
      await _showMediaInspectionFailure('Media inspection is not configured.');
      return;
    }

    setState(() => _isPickingPhoto = true);
    MediaInspectionResult? result;
    Object? failure;
    try {
      result = await inspectMedia(original);
    } catch (error) {
      failure = error;
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }

    if (!mounted) return;
    if (result != null && result.isProcessable) {
      await _showMediaInspectionSuccess(result);
      return;
    }
    await _showMediaInspectionFailure(_mediaInspectionMessage(failure));
  }

  Future<void> _analyzeAndPreviewPost(Uint8List originalBytes) async {
    final api = widget.postsApi;
    if (api == null) return;

    setState(() => _isPickingPhoto = true);
    PostAnalysisResult? result;
    Object? failure;
    try {
      final requestID = _selectedClientRequestID ?? api.newClientRequestID();
      _selectedClientRequestID = requestID;
      final selectedLocation = _selectedPostLocation;
      result = await api.analyze(
        imageBytes: originalBytes,
        clientRequestId: requestID,
        location: selectedLocation?.copyWith(
          label: _postLocationLabelController.text.trim(),
        ),
      );
    } catch (error) {
      failure = error;
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }

    if (!mounted) return;
    if (failure != null) {
      await _handlePostAnalysisFailure(failure);
      return;
    }
    if (result == null) {
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Analysis unavailable',
          message: 'FIXBACK did not receive a valid analysis result. Please try again.',
          tone: AuthNotificationTone.error,
        ),
      );
      return;
    }

    if (result.status != 'ISSUE_ELIGIBLE' ||
        !result.issueEligible ||
        !result.persisted ||
        result.post == null) {
      await _showPostAnalysisBlocked(result.status);
      return;
    }

    await _showAnalyzedPostPreview(result.post!);
  }

  Future<void> _showAnalyzedPostPreview(AnalyzedPostDraft draft) async {
    final api = widget.postsApi;
    if (api == null) return;

    late final Uint8List sanitizedBytes;
    try {
      sanitizedBytes = await api.loadMedia(draft.mediaUrl);
    } catch (error) {
      try {
        await api.discardDraft(draft.id);
      } catch (_) {
        // A private draft may remain if cleanup also fails.
      }
      if (mounted) await _handlePostAnalysisFailure(error);
      return;
    }
    if (!mounted) return;

    final confirmed = await showAuthAnchoredDialog<bool>(
      context: context,
      cardAnchorKey: _selectedPhotoPreviewKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);
        final theme = Theme.of(dialogContext);
        return AuthAnchoredDialog(
          icon: Icons.auto_awesome_outlined,
          foregroundColor: colors.info,
          iconBackground: colors.infoContainer,
          title: 'Review Post Card',
          description:
              'FIXBACK AI has prepared the post content. The title and description are generated automatically and cannot be edited.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close post preview',
            semanticLabel: 'Close post preview',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          extra: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                child: AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Image.memory(
                    sanitizedBytes,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => ColoredBox(
                      color: colors.surfaceContainer,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: FixbackSizes.space3),
              Text(
                draft.titleDisplay,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                draft.descDisplay,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: FixbackSizes.space2),
              Text(
                draft.civicCategory.replaceAll('_', ' '),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: FixbackSizes.space2),
              Row(
                children: [
                  Icon(
                    draft.location == null
                        ? Icons.location_off_outlined
                        : Icons.location_on_outlined,
                    size: FixbackSizes.iconSmall,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: FixbackSizes.space1),
                  Expanded(
                    child: Text(
                      draft.location == null
                          ? 'Not attached to Maps'
                          : 'Will appear on Maps after publishing · '
                              '${draft.location!.label.isEmpty ? 'GPS pin' : draft.location!.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('home-post-preview-cancel'),
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('CANCEL'),
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('home-post-preview-publish'),
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('PUBLISH'),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted) return;

    if (confirmed != true) {
      try {
        await api.discardDraft(draft.id);
      } catch (_) {
        _showFloatingNotification(
          const AuthNotificationData(
            title: 'Draft cleanup failed',
            message: 'The preview was closed, but its private draft could not be removed.',
            tone: AuthNotificationTone.warning,
          ),
        );
      }
      _clearSelectedPhoto();
      return;
    }

    setState(() => _isPickingPhoto = true);
    try {
      await api.publish(draft.id);
      _clearSelectedPhoto();
      await _loadFeed(notifyOnError: false);
      if (!mounted) return;
      _showFloatingNotification(
        const AuthNotificationData(
          title: 'Post published',
          message: 'Your post is now available in the FIXBACK Feed.',
          tone: AuthNotificationTone.success,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.code == 'duplicate_active_report') {
        try {
          await api.discardDraft(draft.id);
        } catch (_) {
          // A failed cleanup leaves only a private, unpublished draft.
        }
      }
      await _handlePostAnalysisFailure(error);
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  Future<void> _showPostAnalysisBlocked(String status) async {
    final colors = FixbackColors.of(context);
    final message = switch (status) {
      'EARLY_EXIT' =>
        'This image did not pass the initial relevance check for a public issue report. Choose a different photo.',
      'NEEDS_REVIEW' =>
        'The AI could not confirm the report confidently. This post cannot be published yet.',
      'REJECTED' =>
        'The image or its accompanying information does not meet the issue-report requirements.',
      _ =>
        'The report could not be prepared for publication. Please try again with a clearer, relevant photo.',
    };
    await showAuthAnchoredDialog<void>(
      context: context,
      cardAnchorKey: _selectedPhotoPreviewKey,
      builder: (dialogContext) => AuthAnchoredDialog(
        icon: Icons.info_outline_rounded,
        foregroundColor: colors.warning,
        iconBackground: colors.warningContainer,
        title: 'Post Cannot Continue',
        description: message,
        headerAction: AuthIconActionButton(
          icon: Icons.close_rounded,
          tooltip: 'Close analysis result',
          semanticLabel: 'Close analysis result',
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
        actions: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('GOT IT'),
          ),
        ),
      ),
    );
  }

  Future<void> _handlePostAnalysisFailure(Object error) async {
    if (error is ApiException && error.code == 'duplicate_active_report') {
      final activeID = error.details?['active_post_id'];
      final detail = activeID is String && activeID.isNotEmpty
          ? 'An identical active report already exists in your account. Existing report reference: $activeID.'
          : 'An identical active report already exists in your account.';
      final colors = FixbackColors.of(context);
      await showAuthAnchoredDialog<void>(
        context: context,
        cardAnchorKey: _selectedPhotoPreviewKey,
        builder: (dialogContext) => AuthAnchoredDialog(
          icon: Icons.content_copy_rounded,
          foregroundColor: colors.warning,
          iconBackground: colors.warningContainer,
          title: 'Active Report Already Exists',
          description: detail,
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close duplicate report information',
            semanticLabel: 'Close duplicate report information',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          actions: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('GOT IT'),
            ),
          ),
        ),
      );
      return;
    }

    final code = error is ApiException ? error.code : 'posts_unavailable';
    final message = switch (code) {
      'request_timeout' || 'ai_timeout' =>
        'AI analysis took too long to finish. Your selected photo is still available. Please try again.',
      'network_unavailable' =>
        'FIXBACK could not connect to the post service. Check your connection and try again.',
      'unauthorized' =>
        'Your session is no longer valid. Sign in again before creating a post.',
      'ai_unavailable' || 'posts_unavailable' =>
        'The post service is temporarily unavailable. Your selected photo has not been published.',
      _ =>
        'FIXBACK could not complete this post. Your selected photo has not been published.',
    };
    _showFloatingNotification(
      AuthNotificationData(
        title: 'Post not completed',
        message: message,
        tone: AuthNotificationTone.error,
      ),
    );
  }

  Future<void> _loadFeed({bool notifyOnError = true}) async {
    final api = widget.postsApi;
    if (api == null) return;
    if (mounted) {
      setState(() {
        _isFeedLoading = true;
        _feedLoadFailed = false;
      });
    }

    try {
      final entries = await api.loadFeed(limit: 20);
      final socialActionsEnabled = widget.socialApi != null && api.isMockMode;
      final posts = await Future.wait(entries.map((entry) async {
        Uint8List? imageBytes;
        try {
          imageBytes = await api.loadMedia(entry.mediaUrl);
        } catch (_) {
          // Keep the post visible with the existing image placeholder.
        }
        final age = DateTime.now().difference(entry.publishedAt);
        final safeAge = age.isNegative ? Duration.zero : age;
        final status = switch (entry.reportStatus) {
          'CONFIRMED' => HomePostStatus.confirmed,
          'FIXED' => HomePostStatus.fixed,
          'ARCHIVED' => HomePostStatus.archived,
          _ => HomePostStatus.cycle,
        };
        final username = entry.username;
        final initialsParts = username
            .split(RegExp(r'[._\s-]+'))
            .where((part) => part.isNotEmpty)
            .toList(growable: false);
        final initials = initialsParts.length > 1
            ? '${initialsParts[0][0]}${initialsParts[1][0]}'.toUpperCase()
            : (username.length > 1 ? username.substring(0, 2) : username).toUpperCase();
        return HomePreviewPostData(
          id: entry.id,
          username: username,
          authorInitials: initials,
          freshnessLabel: _freshnessLabel(safeAge),
          locationLabel: 'Location not attached',
          title: entry.titleDisplay,
          description: entry.descDisplay,
          contributionLevel: 'Report',
          contextColorRole: status == HomePostStatus.confirmed
              ? FixbackSemanticColorRole.warning
              : FixbackSemanticColorRole.primary,
          freshnessAge: safeAge,
          likeCount: 0,
          shareCount: 0,
          postCount: 0,
          locationCount: 0,
          markerIcon: _categoryIcon(entry.civicCategory),
          categoryLabel: _categoryLabel(entry.civicCategory),
          status: status,
          imageBytes: imageBytes,
          isLivePost: true,
        );
      }).toList(growable: false));

      if (!mounted) return;
      setState(() {
        _feedPosts = posts;
        _socialActionsEnabled = socialActionsEnabled;
        _isFeedLoading = false;
        _feedLoadFailed = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _isFeedLoading = false;
          _feedLoadFailed = true;
        });
      }
      if (notifyOnError && mounted) {
        _showFloatingNotification(
          const AuthNotificationData(
            title: 'Feed could not be loaded',
            message: 'FIXBACK could not retrieve published posts. Check your connection and try again.',
            tone: AuthNotificationTone.error,
          ),
        );
      }
    }
  }

  String _freshnessLabel(Duration age) {
    if (age.inMinutes < 1) return 'Just now';
    if (age.inHours < 1) return '${age.inMinutes}m ago';
    if (age.inDays < 1) return '${age.inHours}h ago';
    return '${age.inDays}d ago';
  }

  String _categoryLabel(String value) {
    final normalized = value.replaceAll('_', ' ').toLowerCase().trim();
    if (normalized.isEmpty) return 'Civic issue';
    return normalized[0].toUpperCase() + normalized.substring(1);
  }

  IconData _categoryIcon(String value) {
    return switch (value.toUpperCase()) {
      'ROAD_DAMAGE' => Icons.add_road_rounded,
      'DRAINAGE' => Icons.water_drop_outlined,
      'PUBLIC_LIGHTING' => Icons.lightbulb_outline_rounded,
      'WASTE' || 'ILLEGAL_DUMPING' => Icons.delete_outline_rounded,
      'PEDESTRIAN_ACCESS' => Icons.directions_walk_outlined,
      _ => Icons.report_problem_outlined,
    };
  }

  void _clearSelectedPhoto() {
    if (!mounted) return;
    setState(() {
      _originalSelectedPhoto = null;
      _selectedPhoto = null;
      _selectedCaptureEvidence = null;
      _postLocationRequestGeneration++;
      _isResolvingPostLocation = false;
      _selectedPostLocation = null;
      _postLocationLabelController.clear();
      _selectedClientRequestID = null;
    });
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
    _notificationRemoveTimer = Timer(const Duration(milliseconds: 260), () {
      _notificationEntry?.remove();
      _notificationEntry = null;
    });
  }

  Future<void> _showMediaInspectionSuccess(MediaInspectionResult result) async {
    await showAuthAnchoredDialog<void>(
      context: context,
      cardAnchorKey: _selectedPhotoPreviewKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);
        final theme = Theme.of(dialogContext);
        return AuthAnchoredDialog(
          icon: Icons.verified_outlined,
          foregroundColor: colors.info,
          iconBackground: colors.infoContainer,
          title: 'Photo Can Be Processed',
          description:
              'SecureImage successfully decoded, sanitized, and verified the original image. '
              'This is a test inspection only. No file was saved and no post was created.',
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close inspection result',
            semanticLabel: 'Close inspection result',
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          extra: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(FixbackSizes.space3),
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
              border: Border.all(color: colors.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Original: ${result.originalFormat.toUpperCase()} · ${_formatMediaBytes(result.originalSizeBytes)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: FixbackSizes.space2),
                Text(
                  'Sanitized: ${result.sanitizedFormat.toUpperCase()} · ${_formatMediaBytes(result.sanitizedSizeBytes)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: FixbackSizes.space2),
                Text(
                  'Output: ${result.sanitizedWidth} × ${result.sanitizedHeight}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: FixbackSizes.space2),
                const Divider(height: FixbackSizes.space4),
                MediaInspectionDetails(result: result),
              ],
            ),
          ),
          actions: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('home-photo-inspection-success-done'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('DONE'),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showMediaInspectionFailure(String message) async {
    final removePhoto = await showAuthAnchoredDialog<bool>(
      context: context,
      cardAnchorKey: _selectedPhotoPreviewKey,
      builder: (dialogContext) {
        final colors = FixbackColors.of(dialogContext);
        return AuthAnchoredDialog(
          icon: Icons.broken_image_outlined,
          foregroundColor: colors.info,
          iconBackground: colors.infoContainer,
          title: 'Photo Cannot Be Processed',
          description: message,
          headerAction: AuthIconActionButton(
            icon: Icons.close_rounded,
            tooltip: 'Close inspection result',
            semanticLabel: 'Close inspection result',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          actions: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('home-photo-inspection-failure-close'),
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('CLOSE'),
                ),
              ),
              const SizedBox(width: FixbackSizes.space2),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('home-photo-inspection-remove'),
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('REMOVE PHOTO'),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted || removePhoto != true) return;
    setState(() {
      _originalSelectedPhoto = null;
      _selectedPhoto = null;
      _selectedCaptureEvidence = null;
    });
  }

  String _mediaInspectionMessage(Object? error) {
    if (error is ApiException) {
      return switch (error.code) {
        'unsupported_image_format' =>
          'This file format is not supported. Choose a JPEG, PNG, or WebP image.',
        'image_too_large' =>
          'The selected image exceeds the 32 MiB processing limit.',
        'image_unprocessable' =>
          'The image is damaged or its internal structure could not be processed.',
        'image_required' || 'multipart_image_required' =>
          'No valid image was received. Select the photo again.',
        'request_timeout' =>
          'Image inspection took too long. Please try again.',
        'network_unavailable' =>
          'FIXBACK could not reach the media inspection service. Check your connection.',
        'unauthorized' =>
          'Your session is no longer valid. Sign in again to inspect this photo.',
        _ =>
          'FIXBACK could not process this photo right now. Please try again.',
      };
    }
    return 'FIXBACK could not process this photo right now. Please try again.';
  }

  String _formatMediaBytes(int bytes) {
    if (bytes < 1024) return '${bytes} B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  void _handleComposerAction(PhotoSourceAction action) {
    switch (action) {
      case PhotoSourceAction.takePhoto:
        _pickPhoto(ImageSource.camera);
        break;
      case PhotoSourceAction.uploadPhoto:
        _pickPhoto(ImageSource.gallery);
        break;
    }
  }

  void _searchAccounts(String query) {
    if (query.trim().isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Account search is not connected yet.')),
    );
  }

  double get _sourceCardContentOpacity {
    final progress = _postTransitionController.value;
    if (progress >= 0.18) return 0;
    final fade = (progress / 0.18).clamp(0.0, 1.0);
    return 1 - Curves.easeInCubic.transform(fade);
  }

  void _openProfile(HomeProfilePreviewData profile) {
    if (_activeProfile == profile || _activeProfile != null) return;
    setState(() => _activeProfile = profile);
    _profileTransitionController.value = 0;
    _insertProfileOverlay();
    unawaited(_profileTransitionController.forward());
  }

  Future<void> _handleProfileConnection(String username, bool connect) async {
    final api = widget.socialApi;
    if (api == null) throw StateError('Social actions are unavailable in this feed mode.');
    final state = connect
        ? await api.requestConnection(username)
        : await api.cancelConnection(username);
    if (!mounted) return;
    final current = _activeProfile;
    if (current == null || current.username.toLowerCase() != username.toLowerCase()) {
      return;
    }
    setState(() {
      _activeProfile = current.copyWith(
        isConnected: state == 'CONNECTED',
        isConnectionPending: state == 'OUTGOING_PENDING',
      );
    });
    _profileOverlayEntry?.markNeedsBuild();
  }

  void _insertProfileOverlay() {
    if (!mounted || _activeProfile == null || _profileOverlayEntry != null) {
      return;
    }

    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (_) {
        final profile = _activeProfile;
        if (profile == null) return const SizedBox.shrink();
        return _buildProfileOverlay(profile);
      },
    );
    _profileOverlayEntry = entry;
    overlay.insert(entry);
  }

  void _removeProfileOverlay() {
    final entry = _profileOverlayEntry;
    if (entry == null) return;
    entry.remove();
    entry.dispose();
    _profileOverlayEntry = null;
  }

  void _openPostDetail(
    HomePreviewPostData post, {
    bool focusComments = false,
    Rect? sourceRect,
  }) {
    if (_activePost != null) return;
    _setPostDetailExpanded(true);
    setState(() {
      _activePost = post;
      _postSourceRect = sourceRect;
      _focusCommentsOnNextPostOpen = focusComments;
    });
    unawaited(_postTransitionController.forward(from: 0));
  }

  Future<void> _closeProfile() async {
    if (_isProfileClosing || _activeProfile == null) return;
    _isProfileClosing = true;
    try {
      await _profileTransitionController.reverse();
      if (!mounted) return;
      _removeProfileOverlay();
      setState(() => _activeProfile = null);
      _setPostDetailExpanded(_activePost != null);
    } finally {
      _isProfileClosing = false;
    }
  }

  Future<void> _closePostToHome() async {
    if (_activePost == null) return;
    await _postTransitionController.reverse();
    if (!mounted) return;
    setState(() {
      _activePost = null;
      _postSourceRect = null;
      _focusCommentsOnNextPostOpen = false;
    });
    _setPostDetailExpanded(false);
  }

  Future<void> _handlePostBack() => _closePostToHome();

  Rect _postSourceRectInHost(Size hostSize) {
    final source = _postSourceRect;
    final hostObject = _explorationHostKey.currentContext?.findRenderObject();
    if (source == null || hostObject is! RenderBox || !hostObject.hasSize) {
      return Offset.zero & hostSize;
    }
    final origin = hostObject.localToGlobal(Offset.zero);
    return source.shift(Offset(-origin.dx, -origin.dy));
  }

  Widget _buildPostExpansionLayer(Size hostSize) {
    final post = _activePost;
    if (post == null) return const SizedBox.shrink();

    final value = _postTransitionController.value;
    final hostRect = Offset.zero & hostSize;
    final sourceRect = _postSourceRectInHost(hostSize);
    final morphValue = Interval(0.06, 0.94).transform(value);
    final morph = Curves.easeInOutCubic.transform(morphValue);
    final rect = Rect.lerp(sourceRect, hostRect, morph)!;
    final radius = lerpDouble(FixbackSizes.cardRadius, 0, morph)!;
    final surfaceOpacity = Interval(
      0,
      0.18,
      curve: Curves.easeOutCubic,
    ).transform(value);
    final detailOpacity = Interval(
      0.56,
      0.92,
      curve: Curves.easeOutCubic,
    ).transform(value);
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Positioned(
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(
          color: theme.colorScheme.surface.withValues(alpha: surfaceOpacity),
          elevation: lerpDouble(2, 0, morph)!,
          shadowColor: fixback.shadow.withValues(alpha: 0.18),
          child: Opacity(
            opacity: detailOpacity,
            child: HomePreviewPostCard.detail(
              key: ValueKey<String>(
                'home-exploration-post-${post.transitionTag}',
              ),
              post: post,
              onOpenProfile: _openProfile,
              socialApi: _socialActionsEnabled ? widget.socialApi : null,
              onBackDetail: _handlePostBack,
              onCloseDetail: _closePostToHome,
              focusCommentsOnOpen: _focusCommentsOnNextPostOpen,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProfileOverlay(HomeProfilePreviewData profile) {
    final animation = CurvedAnimation(
      parent: _profileTransitionController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('home-profile-host-backdrop'),
              behavior: HitTestBehavior.opaque,
              onTap: _closeProfile,
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, child) => ColoredBox(
                  color: theme.colorScheme.scrim.withValues(
                    alpha: 0.36 * animation.value,
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).animate(animation),
                  child: HomeProfileBottomSheet(
                    key: ValueKey<String>(
                      'home-profile-modal-${profile.username}',
                    ),
                    profile: profile,
                    initiallyExpanded: false,
                    onBack: _closeProfile,
                    controller: _profileSheetController,
                    onConnectionAction: _socialActionsEnabled
                        ? _handleProfileConnection
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }


  Widget _buildFeedEmptyState(BuildContext context, FixbackColors fixback) {
    final theme = Theme.of(context);
    final disconnected = widget.postsApi == null;
    final title = disconnected
        ? 'Feed is not connected'
        : _isFeedLoading
            ? 'Loading reports'
            : _feedLoadFailed
                ? 'Feed is unavailable'
                : 'No reports yet';
    final message = disconnected
        ? 'Published reports will appear here when the Posts service is connected.'
        : _isFeedLoading
            ? 'Retrieving published reports from FIXBACK.'
            : _feedLoadFailed
                ? 'FIXBACK could not retrieve the feed. Check your connection and retry.'
                : 'Published reports will appear here once users share them.';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FixbackSizes.space7),
      child: Column(
        children: [
          Icon(
            disconnected ? Icons.cloud_off_outlined : Icons.article_outlined,
            size: 36,
            color: fixback.textSecondary,
          ),
          const SizedBox(height: FixbackSizes.space2),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: FixbackSizes.space1),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: fixback.textSecondary,
            ),
          ),
          if (_feedLoadFailed && widget.postsApi != null) ...[
            const SizedBox(height: FixbackSizes.space2),
            TextButton(
              onPressed: () => unawaited(_loadFeed()),
              child: const Text('TRY AGAIN'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);
    final feedPosts = _feedPosts;

    return PopScope<Object?>(
      canPop: _activeProfile == null && _activePost == null,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_activeProfile != null) {
          _profileSheetController.handleBack();
        } else if (_activePost != null) {
          unawaited(_handlePostBack());
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          return AnimatedBuilder(
            animation: Listenable.merge([
              _postTransitionController,
              _profileTransitionController,
            ]),
            builder: (context, child) {
              final sourceOpacity = _sourceCardContentOpacity;
              return Stack(
                key: _explorationHostKey,
                fit: StackFit.expand,
                clipBehavior: Clip.hardEdge,
                children: [
                  Column(
                    children: [
                      _HomeHeader(
                        controller: _accountSearchController,
                        onSearchSubmitted: _searchAccounts,
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('home-feed-scroll-view'),
                          padding: EdgeInsets.fromLTRB(
                            FixbackSizes.pagePadding,
                            FixbackSizes.space3,
                            FixbackSizes.pagePadding,
                            FixbackSizes.space8 +
                                FixbackSizes.space6 +
                                FixbackSizes.space7 +
                                MediaQuery.viewPaddingOf(context).bottom,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              HomePostComposerCard(
                                addButtonKey: _composerAddButtonKey,
                                onAddTap: _showPhotoSourcePopover,
                                isBusy: _isPickingPhoto,
                                isVisible: _originalSelectedPhoto == null,
                              ),
                              if (_isPickingPhoto) ...[
                                const SizedBox(height: FixbackSizes.space2),
                                const LinearProgressIndicator(),
                              ],
                              if (_selectedPhoto != null) ...[
                                const SizedBox(height: FixbackSizes.space3),
                                _SelectedPhotoPreview(
                                  key: _selectedPhotoPreviewKey,
                                  photo: _selectedPhoto!,
                                  hasCaptureEvidence:
                                      _selectedCaptureEvidence != null,
                                  location: _selectedPostLocation,
                                  locationLabelController:
                                      _postLocationLabelController,
                                  isResolvingLocation: _isResolvingPostLocation,
                                  onToggleLocation: _togglePostLocation,
                                  onRemove: () {
                                    setState(() {
                                      _originalSelectedPhoto = null;
                                      _selectedPhoto = null;
                                      _selectedCaptureEvidence = null;
                                      _postLocationRequestGeneration++;
                                      _isResolvingPostLocation = false;
                                      _selectedPostLocation = null;
                                      _postLocationLabelController.clear();
                                    });
                                  },
                                  onEdit: _editSelectedPhoto,
                                  onUpload: _confirmPhotoUpload,
                                  isBusy: _isPickingPhoto,
                                ),
                              ],
                              const SizedBox(height: FixbackSizes.space4),
                              Divider(color: fixback.borderSubtle, height: 1),
                              const SizedBox(height: FixbackSizes.space4),
                              if (feedPosts.isEmpty)
                                _buildFeedEmptyState(context, fixback)
                              else
                              for (final post in feedPosts) ...[
                                HomePreviewPostCard(
                                  key: ValueKey<String>(
                                    'home-preview-post-${post.id ?? post.username}',
                                  ),
                                  post: post,
                                  onOpenProfile: _openProfile,
                                  socialApi: _socialActionsEnabled ? widget.socialApi : null,
                                   onExpandPost: _openPostDetail,
                                  cardContentOpacity:
                                      _activePost?.transitionTag ==
                                          post.transitionTag
                                      ? sourceOpacity
                                      : 1,
                                ),
                                const SizedBox(height: FixbackSizes.space4),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_activePost != null)
                    _buildPostExpansionLayer(constraints.biggest),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.controller,
    required this.onSearchSubmitted,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSearchSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return AppMenuHeader(
      key: const ValueKey('home-header'),
      child: Row(
        children: [
          Text(
            'Home',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: FixbackSizes.space4),
          Expanded(
            child: SizedBox(
              height: 36,
              child: TextField(
                key: const ValueKey('home-account-search'),
                controller: controller,
                textInputAction: TextInputAction.search,
                onSubmitted: onSearchSubmitted,
                style: theme.textTheme.bodySmall,
                decoration: InputDecoration(
                  hintText: 'Search',
                  hintStyle: theme.textTheme.bodySmall?.copyWith(
                    color: fixback.textSecondary,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: FixbackSizes.iconMedium,
                    color: fixback.textSecondary,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: fixback.surfaceContainer,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: FixbackSizes.space3,
                    vertical: FixbackSizes.space2,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusLarge,
                    ),
                    borderSide: BorderSide(color: fixback.borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusLarge,
                    ),
                    borderSide: BorderSide(color: fixback.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusLarge,
                    ),
                    borderSide: BorderSide(
                      color: theme.colorScheme.primary,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PostLocationException implements Exception {
  const _PostLocationException(this.message);

  final String message;
}

class _SelectedPhotoPreview extends StatelessWidget {
  const _SelectedPhotoPreview({
    required this.photo,
    required this.hasCaptureEvidence,
    required this.location,
    required this.locationLabelController,
    required this.isResolvingLocation,
    required this.onToggleLocation,
    required this.onRemove,
    required this.onEdit,
    required this.onUpload,
    required this.isBusy,
    super.key,
  });

  final Uint8List photo;
  final bool hasCaptureEvidence;
  final PostLocation? location;
  final TextEditingController locationLabelController;
  final bool isResolvingLocation;
  final VoidCallback onToggleLocation;
  final VoidCallback onRemove;
  final VoidCallback onEdit;
  final VoidCallback onUpload;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      padding: const EdgeInsets.all(FixbackSizes.space2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        border: Border.all(color: fixback.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                child: Image.memory(
                  photo,
                  width: 52,
                  height: 64,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: FixbackSizes.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Photo selected',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (hasCaptureEvidence) ...[
                      const SizedBox(height: 2),
                      Text(
                        'GPS capture evidence attached',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: fixback.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey('home-photo-edit'),
                tooltip: 'Adjust photo',
                onPressed: isBusy ? null : onEdit,
                icon: const Icon(Icons.tune_rounded),
              ),
              IconButton(
                key: const ValueKey('home-photo-remove'),
                tooltip: 'Remove photo',
                onPressed: isBusy ? null : onRemove,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: FixbackSizes.space2),
          OutlinedButton.icon(
            key: const ValueKey('home-post-location-toggle'),
            onPressed: isBusy || isResolvingLocation ? null : onToggleLocation,
            icon: isResolvingLocation
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    location == null
                        ? Icons.add_location_alt_outlined
                        : Icons.location_off_outlined,
                  ),
            label: Text(
              isResolvingLocation
                  ? 'GETTING LOCATION'
                  : location == null
                      ? 'ADD TO MAPS'
                      : 'REMOVE MAP LOCATION',
            ),
          ),
          if (location != null) ...[
            const SizedBox(height: FixbackSizes.space1),
            Text(
              'This report will be visible at the attached map pin after it is published.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
            const SizedBox(height: FixbackSizes.space2),
            TextField(
              key: const ValueKey('home-post-location-label'),
              controller: locationLabelController,
              enabled: !isBusy,
              maxLength: 160,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Place or area (optional)',
                hintText: 'Example: Jalan Sudirman',
                counterText: '',
                prefixIcon: Icon(Icons.place_outlined),
              ),
            ),
          ],
          const SizedBox(height: FixbackSizes.space2),
          SizedBox(
            height: 44,
            child: FilledButton.icon(
              key: const ValueKey('home-photo-upload-button'),
              onPressed: isBusy ? null : onUpload,
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('CHECK IMAGE'),
            ),
          ),
        ],
      ),
    );
  }
}
