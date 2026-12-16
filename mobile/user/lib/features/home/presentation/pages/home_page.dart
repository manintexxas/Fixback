import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:image_picker/image_picker.dart';

import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';

enum _ComposerAction { takePhoto, uploadPhoto }

const _homePreviewPosts = <HomePreviewPostData>[
  HomePreviewPostData(
    username: '@mayaputri',
    displayName: 'Maya Putri',
    authorInitials: 'MP',
    freshnessLabel: '2h ago',
    locationLabel: 'North District · Sector 04',
    title: 'Damaged pedestrian walkway near the market',
    description:
        'Several paving blocks are loose and the path is difficult to use. '
        'Please take care when passing this area.',
    contributionLevel: 'Level 1',
    contextColor: Color(0xFFE58A35),
    freshnessAge: Duration(hours: 2),
    likeCount: 18,
    postCount: 18,
    locationCount: 6,
  ),
  HomePreviewPostData(
    username: '@dimaspratama',
    displayName: 'Dimas Pratama',
    authorInitials: 'DP',
    freshnessLabel: '4h ago',
    locationLabel: 'Central District · Sector 02',
    title: 'Streetlight outage near the school',
    description:
        'The streetlight along the pedestrian route is not working after '
        'sunset. The area becomes difficult to see.',
    contributionLevel: 'Level 2',
    contextColor: Color(0xFFD6AE43),
    freshnessAge: Duration(hours: 4),
    likeCount: 32,
    postCount: 27,
    locationCount: 11,
  ),
  HomePreviewPostData(
    username: '@alyanabila',
    displayName: 'Alya Nabila',
    authorInitials: 'AN',
    freshnessLabel: '6h ago',
    locationLabel: 'East District · Sector 07',
    title: 'Drainage blocked after heavy rainfall',
    description:
        'Water is collecting near the crossing because the drainage looks '
        'blocked. Pedestrians are moving into the road to pass.',
    contributionLevel: 'Level 1',
    contextColor: Color(0xFF4B9BAD),
    freshnessAge: Duration(hours: 6),
    likeCount: 9,
    postCount: 8,
    locationCount: 3,
  ),
];

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const double _photoPopoverWidth = 240;
  static const double _photoPopoverHeight = 128;

  final _accountSearchController = TextEditingController();
  final _composerAddButtonKey = GlobalKey();
  final _imagePicker = ImagePicker();
  final _locationPermissionService = LocationPermissionService();

  OverlayEntry? _photoSourceOverlay;
  Uint8List? _selectedPhoto;
  bool _isPickingPhoto = false;

  @override
  void dispose() {
    _removePhotoSourcePopover();
    _accountSearchController.dispose();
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

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);

    return Column(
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
                _PostComposerCard(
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
                    onRemove: () => setState(() => _selectedPhoto = null),
                  ),
                ],
                const SizedBox(height: FixbackSizes.space4),
                Divider(color: fixback.borderSubtle, height: 1),
                const SizedBox(height: FixbackSizes.space4),
                for (final post in _homePreviewPosts) ...[
                  HomePreviewPostCard(
                    key: ValueKey<String>('home-preview-post-${post.username}'),
                    post: post,
                  ),
                  const SizedBox(height: FixbackSizes.space4),
                ],
              ],
            ),
          ),
        ),
      ],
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

    return Container(
      key: const ValueKey('home-header'),
      width: double.infinity,
      height: 64,
      padding: const EdgeInsets.symmetric(
        horizontal: FixbackSizes.pagePadding,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: fixback.borderSubtle, width: 1),
        ),
      ),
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

class _PostComposerCard extends StatelessWidget {
  const _PostComposerCard({
    required this.addButtonKey,
    required this.onAddTap,
    required this.isBusy,
  });

  final GlobalKey addButtonKey;
  final VoidCallback onAddTap;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return CustomPaint(
      foregroundPainter: _DashedBorderPainter(
        color: fixback.borderSubtle,
        radius: FixbackSizes.cardRadius,
      ),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 164),
        padding: const EdgeInsets.symmetric(
          horizontal: FixbackSizes.space4,
          vertical: FixbackSizes.space4,
        ),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'What do you want to share?',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FixbackSizes.space4),
            InkWell(
              key: addButtonKey,
              onTap: isBusy ? null : onAddTap,
              customBorder: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
              ),
              child: Container(
                width: 58,
                height: 58,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: fixback.surfaceContainer,
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusLarge,
                  ),
                  border: Border.all(color: fixback.borderSubtle),
                ),
                child: isBusy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.add_rounded,
                        size: 32,
                        color: theme.colorScheme.onSurface,
                      ),
              ),
            ),
          ],
        ),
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

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    required this.radius,
  });

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 5).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + 4;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
