import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:image_picker/image_picker.dart';

import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';
import 'package:user/features/home/presentation/widgets/home_preview_post_card.dart';

enum _ComposerAction { takePhoto, uploadPhoto }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _accountSearchController = TextEditingController();
  final _imagePicker = ImagePicker();
  final _locationPermissionService = LocationPermissionService();

  Uint8List? _selectedPhoto;
  bool _isPickingPhoto = false;

  @override
  void dispose() {
    _accountSearchController.dispose();
    super.dispose();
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
                  onActionSelected: _handleComposerAction,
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
                const HomePreviewPostCard(),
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
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        FixbackSizes.pagePadding,
        FixbackSizes.space2,
        FixbackSizes.pagePadding,
        FixbackSizes.space2,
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
          const SizedBox(width: FixbackSizes.space3),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: 184,
                height: 42,
                child: TextField(
                  key: const ValueKey('home-account-search'),
                  controller: controller,
                  textInputAction: TextInputAction.search,
                  onSubmitted: onSearchSubmitted,
                  style: theme.textTheme.bodySmall,
                  decoration: InputDecoration(
                    hintText: 'Search accounts...',
                    hintStyle: theme.textTheme.bodySmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: FixbackSizes.iconMedium,
                      color: fixback.textSecondary,
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 42,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: fixback.surfaceContainer,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: FixbackSizes.space2,
                      vertical: FixbackSizes.space2,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusPill,
                      ),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusPill,
                      ),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusPill,
                      ),
                      borderSide: BorderSide(
                        color: theme.colorScheme.primary,
                      ),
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
    required this.onActionSelected,
    required this.isBusy,
  });

  final ValueChanged<_ComposerAction> onActionSelected;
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
            PopupMenuButton<_ComposerAction>(
              key: const ValueKey('home-composer-add-button'),
              tooltip: 'Add a photo',
              enabled: !isBusy,
              onSelected: onActionSelected,
              offset: const Offset(0, -8),
              color: theme.colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 8,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(FixbackSizes.radiusLarge),
                side: BorderSide(color: fixback.borderSubtle),
              ),
              itemBuilder: (context) => [
                const PopupMenuItem<_ComposerAction>(
                  value: _ComposerAction.takePhoto,
                  child: _ComposerMenuItem(
                    icon: Icons.camera_alt_outlined,
                    label: 'Take Photo',
                  ),
                ),
                const PopupMenuItem<_ComposerAction>(
                  value: _ComposerAction.uploadPhoto,
                  child: _ComposerMenuItem(
                    icon: Icons.photo_library_outlined,
                    label: 'Upload Photo',
                  ),
                ),
              ],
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

class _ComposerMenuItem extends StatelessWidget {
  const _ComposerMenuItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return SizedBox(
      height: 38,
      child: Row(
        children: [
          Icon(icon, size: FixbackSizes.iconMedium),
          const SizedBox(width: FixbackSizes.space3),
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const Spacer(),
          Icon(
            Icons.arrow_outward_rounded,
            size: FixbackSizes.iconSmall,
            color: fixback.textSecondary,
          ),
        ],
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
