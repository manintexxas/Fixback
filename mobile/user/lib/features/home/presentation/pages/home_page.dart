import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:image_picker/image_picker.dart';

import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/home/presentation/data/home_preview_posts.dart';
import 'package:user/features/home/presentation/models/home_preview_post.dart';
import 'package:user/features/home/presentation/models/home_profile_preview.dart';
import 'package:user/features/home/presentation/widgets/home_post_composer_card.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';
import 'package:user/features/home/presentation/widgets/home_profile_motion.dart';

enum _ComposerAction { takePhoto, uploadPhoto }



class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.composerRequest,
    this.postDetailExpanded,
  });

  final ValueListenable<int>? composerRequest;
  final ValueNotifier<bool>? postDetailExpanded;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with TickerProviderStateMixin {
  static const double _photoPopoverWidth = 240;
  static const double _photoPopoverHeight = 128;

  final _accountSearchController = TextEditingController();
  final _composerAddButtonKey = GlobalKey();
  final _imagePicker = ImagePicker();
  final _locationPermissionService = LocationPermissionService();

  OverlayEntry? _photoSourceOverlay;
  OverlayEntry? _profileOverlayEntry;
  OverlayEntry? _historyPostOverlayEntry;
  Uint8List? _selectedPhoto;
  bool _isPickingPhoto = false;
  int _lastComposerRequest = 0;

  final GlobalKey _explorationHostKey = GlobalKey();
  final HomeProfileSheetController _profileSheetController =
      HomeProfileSheetController();
  late final AnimationController _postTransitionController;
  late final AnimationController _profileTransitionController;
  late final AnimationController _historyPostExitController;

  HomePreviewPostData? _activePost;
  HomeProfilePreviewData? _activeProfile;
  HomeProfilePreviewData? _profileCheckpoint;
  HomePreviewPostData? _profileOriginPost;
  Rect? _postSourceRect;
  bool _isProfileClosing = false;
  bool _profileUnderPost = false;
  bool _profileCheckpointWasExpanded = false;
  bool _focusCommentsOnNextPostOpen = false;
  bool _isHistoryPostTransitioning = false;

  @override
  void initState() {
    super.initState();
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
    _historyPostExitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
      reverseDuration: const Duration(milliseconds: 620),
    )..value = 1;
    _lastComposerRequest = widget.composerRequest?.value ?? 0;
    widget.composerRequest?.addListener(_handleComposerRequest);
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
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

    if (mounted) _showPhotoSourcePopover();
  }

  @override
  void dispose() {
    widget.composerRequest?.removeListener(_handleComposerRequest);
    _removePhotoSourcePopover();
    _removeHistoryPostOverlay();
    _removeProfileOverlay();
    if (widget.postDetailExpanded?.value == true) {
      widget.postDetailExpanded!.value = false;
    }
    _accountSearchController.dispose();
    _postTransitionController.dispose();
    _profileTransitionController.dispose();
    _historyPostExitController.dispose();
    super.dispose();
  }

  void _showPhotoSourcePopover() {
    if (_isPickingPhoto || _photoSourceOverlay != null) return;

    final buttonContext = _composerAddButtonKey.currentContext;
    final overlay = Overlay.of(context);
    final overlayObject = overlay.context.findRenderObject();
    final buttonObject = buttonContext?.findRenderObject();

    if (buttonObject is! RenderBox || overlayObject is! RenderBox) return;

    final buttonOffset = buttonObject.localToGlobal(
      Offset.zero,
      ancestor: overlayObject,
    );
    final buttonRect = buttonOffset & buttonObject.size;
    final overlaySize = overlayObject.size;

    final maxLeft = overlaySize.width - _photoPopoverWidth - 12;
    final left = (buttonRect.center.dx - _photoPopoverWidth / 2)
        .clamp(12.0, maxLeft)
        .toDouble();

    final safeTop = MediaQuery.paddingOf(context).top + 8;
    final safeBottom = overlaySize.height -
        MediaQuery.paddingOf(context).bottom -
        8;
    final aboveTop = buttonRect.top - _photoPopoverHeight - 12;
    final belowTop = buttonRect.bottom + 12;
    final top = aboveTop >= safeTop
        ? aboveTop
        : (belowTop + _photoPopoverHeight <= safeBottom
            ? belowTop
            : (safeBottom - _photoPopoverHeight)
                .clamp(safeTop, safeBottom - _photoPopoverHeight)
                .toDouble());

    _photoSourceOverlay = OverlayEntry(
      builder: (overlayContext) {
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('home-photo-popover-dismiss'),
                behavior: HitTestBehavior.opaque,
                onTap: _removePhotoSourcePopover,
                child: const ColoredBox(color: Colors.transparent),
              ),
            ),
            Positioned(
              left: left,
              top: top,
              width: _photoPopoverWidth,
              child: _PhotoSourcePopover(
                onSelected: (action) {
                  _removePhotoSourcePopover();
                  _handleComposerAction(action);
                },
              ),
            ),
          ],
        );
      },
    );

    overlay.insert(_photoSourceOverlay!);
  }

  void _removePhotoSourcePopover() {
    _photoSourceOverlay?.remove();
    _photoSourceOverlay?.dispose();
    _photoSourceOverlay = null;
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_isPickingPhoto) return;
    setState(() => _isPickingPhoto = true);

    try {
      if (source == ImageSource.camera) {
        final access =
            await _locationPermissionService.requestForegroundAccess();
        if (access != ForegroundLocationAccess.available) {
          if (mounted) await showLocationAccessGuidance(context, access);
          return;
        }
      }

      final file = await _imagePicker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 2400,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _selectedPhoto = bytes);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to open the selected photo source.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  void _handleComposerAction(_ComposerAction action) {
    switch (action) {
      case _ComposerAction.takePhoto:
        _pickPhoto(ImageSource.camera);
        break;
      case _ComposerAction.uploadPhoto:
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
    final isHistoryPostLayerActive = _historyPostOverlayEntry != null;
    setState(() {
      _activeProfile = profile;
      _profileUnderPost = false;
      if (!isHistoryPostLayerActive) {
        _profileCheckpoint = null;
        _profileCheckpointWasExpanded = false;
        _profileOriginPost = null;
      }
    });
    _profileTransitionController.value = 0;
    _insertProfileOverlay();
    unawaited(_profileTransitionController.forward());
  }

  void _insertProfileOverlay({bool belowHistoryPost = false}) {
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
    if (belowHistoryPost && _historyPostOverlayEntry != null) {
      overlay.insert(entry, below: _historyPostOverlayEntry);
    } else {
      overlay.insert(entry);
    }
  }

  void _removeProfileOverlay() {
    final entry = _profileOverlayEntry;
    if (entry == null) return;
    entry.remove();
    entry.dispose();
    _profileOverlayEntry = null;
  }

  void _insertHistoryPostOverlay() {
    if (!mounted || _activePost == null || _historyPostOverlayEntry != null) {
      return;
    }

    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (_) => _buildHistoryPostOverlay(),
    );
    _historyPostOverlayEntry = entry;
    overlay.insert(entry);
  }

  void _removeHistoryPostOverlay() {
    final entry = _historyPostOverlayEntry;
    if (entry == null) return;
    entry.remove();
    entry.dispose();
    _historyPostOverlayEntry = null;
  }

  Widget _buildHistoryPostOverlay() {
    final hostContext = _explorationHostKey.currentContext;
    final hostObject = hostContext?.findRenderObject();
    final overlayObject =
        Overlay.of(context, rootOverlay: true).context.findRenderObject();

    if (hostContext == null ||
        hostObject is! RenderBox ||
        overlayObject is! RenderBox ||
        !hostObject.hasSize ||
        !overlayObject.hasSize) {
      return const SizedBox.shrink();
    }

    final homeMediaQuery = MediaQuery.of(hostContext);
    final hostOrigin = hostObject.localToGlobal(Offset.zero);
    final overlayOrigin = overlayObject.localToGlobal(Offset.zero);
    final hostOffset = hostOrigin - overlayOrigin;
    final hostSize = hostObject.size;
    final exitAnimation = CurvedAnimation(
      parent: _historyPostExitController,
      curve: Curves.linear,
      reverseCurve: Curves.easeInCubic,
    );

    return MediaQuery(
      data: homeMediaQuery,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: hostOffset.dx,
            top: hostOffset.dy,
            width: hostSize.width,
            height: hostSize.height,
            child: ClipRect(
              child: FadeTransition(
                opacity: exitAnimation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.018),
                    end: Offset.zero,
                  ).animate(exitAnimation),
                  child: AnimatedBuilder(
                    animation: _postTransitionController,
                    builder: (context, child) => Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.hardEdge,
                      children: [_buildPostExpansionLayer(hostSize)],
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
      _profileCheckpoint = null;
      _profileCheckpointWasExpanded = false;
      _profileOriginPost = null;
      _profileUnderPost = false;
      _focusCommentsOnNextPostOpen = focusComments;
    });
    unawaited(_postTransitionController.forward(from: 0));
  }

  Future<void> _openHistoryPost(
    HomeProfileHistoryItem item,
    Rect? sourceRect,
  ) async {
    final profile = _activeProfile;
    if (profile == null || _isHistoryPostTransitioning) return;
    _isHistoryPostTransitioning = true;
    _setPostDetailExpanded(true);

    setState(() {
      _profileCheckpoint = profile;
      _profileCheckpointWasExpanded = true;
      _profileOriginPost = _activePost;
      _profileUnderPost = true;
      _activePost = item.detailPost;
      _postSourceRect = sourceRect;
      _focusCommentsOnNextPostOpen = false;
    });

    _postTransitionController.value = 0;
    _historyPostExitController.value = 1;
    _insertHistoryPostOverlay();
    await Future.wait<void>([
      _profileTransitionController.animateTo(
        0,
        duration: const Duration(milliseconds: 1120),
        curve: Curves.easeInOutCubic,
      ),
      _postTransitionController.forward(),
    ]);
    if (!mounted) return;

    _removeProfileOverlay();
    setState(() {
      _activeProfile = null;
      _profileUnderPost = false;
    });
    _isHistoryPostTransitioning = false;
  }

  Future<void> _closeProfile() async {
    if (_isProfileClosing ||
        _isHistoryPostTransitioning ||
        _activeProfile == null) {
      return;
    }
    _isProfileClosing = true;
    try {
      await _profileTransitionController.reverse();
      if (!mounted) return;
      _removeProfileOverlay();
      final isHistoryPostLayerActive = _historyPostOverlayEntry != null;
      setState(() {
        _activeProfile = null;
        _profileUnderPost = false;
        if (!isHistoryPostLayerActive) {
          _profileCheckpoint = null;
          _profileCheckpointWasExpanded = false;
          _profileOriginPost = null;
        }
      });
      _setPostDetailExpanded(_activePost != null);
    } finally {
      _isProfileClosing = false;
    }
  }

  Future<void> _closePostToHome() async {
    if (_activePost == null || _isHistoryPostTransitioning) return;

    if (_profileCheckpoint != null) {
      _isHistoryPostTransitioning = true;
      _setPostDetailExpanded(false);
      await _historyPostExitController.reverse();
      if (!mounted) return;

      _removeHistoryPostOverlay();
      _removeProfileOverlay();
      setState(() {
        _activePost = null;
        _activeProfile = null;
        _profileCheckpoint = null;
        _profileCheckpointWasExpanded = false;
        _profileOriginPost = null;
        _profileUnderPost = false;
        _postSourceRect = null;
        _focusCommentsOnNextPostOpen = false;
      });
      _postTransitionController.value = 0;
      _historyPostExitController.value = 1;
      _isHistoryPostTransitioning = false;
      return;
    }

    await _postTransitionController.reverse();
    if (!mounted) return;
    setState(() {
      _activePost = null;
      _activeProfile = null;
      _profileCheckpoint = null;
      _profileCheckpointWasExpanded = false;
      _profileOriginPost = null;
      _profileUnderPost = false;
      _postSourceRect = null;
      _focusCommentsOnNextPostOpen = false;
    });
    _setPostDetailExpanded(false);
  }

  Future<void> _handlePostBack() async {
    if (_activePost == null || _isHistoryPostTransitioning) return;
    final checkpoint = _profileCheckpoint;
    if (checkpoint == null) {
      await _closePostToHome();
      return;
    }

    _isHistoryPostTransitioning = true;
    final originPost = _profileOriginPost;
    setState(() {
      _activeProfile = checkpoint;
      _profileUnderPost = true;
      _profileCheckpointWasExpanded = true;
    });
    _profileTransitionController.value = 0;
    _insertProfileOverlay(belowHistoryPost: true);

    await Future.wait<void>([
      _profileTransitionController.animateTo(
        1,
        duration: const Duration(milliseconds: 1120),
        curve: Curves.easeInOutCubic,
      ),
      _postTransitionController.reverse(),
    ]);
    if (!mounted) return;

    _removeHistoryPostOverlay();
    setState(() {
      _activePost = originPost;
      _postSourceRect = null;
      _profileCheckpoint = null;
      _profileOriginPost = null;
      _profileCheckpointWasExpanded = false;
      _profileUnderPost = false;
      _focusCommentsOnNextPostOpen = false;
    });
    _postTransitionController.value = originPost == null ? 0 : 1;
    _isHistoryPostTransitioning = false;
  }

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
                    initiallyExpanded:
                        _profileUnderPost && _profileCheckpointWasExpanded,
                    onBack: _closeProfile,
                    onOpenPost: _openHistoryPost,
                    controller: _profileSheetController,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);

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
                              ),
                              if (_isPickingPhoto) ...[
                                const SizedBox(height: FixbackSizes.space2),
                                const LinearProgressIndicator(),
                              ],
                              if (_selectedPhoto != null) ...[
                                const SizedBox(height: FixbackSizes.space3),
                                _SelectedPhotoPreview(
                                  photo: _selectedPhoto!,
                                  onRemove: () =>
                                      setState(() => _selectedPhoto = null),
                                ),
                              ],
                              const SizedBox(height: FixbackSizes.space4),
                              Divider(color: fixback.borderSubtle, height: 1),
                              const SizedBox(height: FixbackSizes.space4),
                              for (final post in homePreviewPosts) ...[
                                HomePreviewPostCard(
                                  key: ValueKey<String>(
                                    'home-preview-post-${post.username}',
                                  ),
                                  post: post,
                                  onOpenProfile: _openProfile,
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
                  if (_activePost != null &&
                      _historyPostOverlayEntry == null)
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

class _PhotoSourcePopover extends StatelessWidget {
  const _PhotoSourcePopover({required this.onSelected});

  final ValueChanged<_ComposerAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.94, end: 1),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      builder: (context, scale, child) {
        return Opacity(
          opacity: scale,
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        );
      },
      child: Material(
        color: theme.colorScheme.surface,
        elevation: 9,
        shadowColor: fixback.shadow.withValues(alpha: 0.20),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
          side: BorderSide(color: fixback.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: FixbackSizes.space1,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PhotoSourceOption(
                icon: Icons.camera_alt_outlined,
                title: 'Take Photo',
                subtitle: 'Open camera',
                onTap: () => onSelected(_ComposerAction.takePhoto),
              ),
              Divider(
                height: 1,
                indent: FixbackSizes.space3,
                endIndent: FixbackSizes.space3,
                color: fixback.borderSubtle,
              ),
              _PhotoSourceOption(
                icon: Icons.photo_library_outlined,
                title: 'Upload Photo',
                subtitle: 'Choose from photos',
                onTap: () => onSelected(_ComposerAction.uploadPhoto),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoSourceOption extends StatelessWidget {
  const _PhotoSourceOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space3,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: fixback.surfaceContainer,
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusMedium,
                  ),
                ),
                child: Icon(
                  icon,
                  size: FixbackSizes.iconMedium,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: FixbackSizes.space3),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: FixbackSizes.iconMedium,
                color: fixback.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedPhotoPreview extends StatelessWidget {
  const _SelectedPhotoPreview({
    required this.photo,
    required this.onRemove,
  });

  final Uint8List photo;
  final VoidCallback onRemove;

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
      child: Row(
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
            child: Text(
              'Photo selected',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove photo',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}
