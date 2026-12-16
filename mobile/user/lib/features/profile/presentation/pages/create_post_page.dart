import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:image_picker/image_picker.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';
import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';

typedef CreatePostCallback = Future<void> Function({
  required String caption,
  required Uint8List? photoBytes,
});

class CreatePostPage extends StatefulWidget {
  const CreatePostPage({
    this.onPublish,
    super.key,
  });

  /// Keep null until the authenticated post-creation API is connected.
  final CreatePostCallback? onPublish;

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  final _captionController = TextEditingController();
  final _imagePicker = ImagePicker();
  final _locationPermissionService = LocationPermissionService();

  Uint8List? _photoBytes;
  bool _isPickingPhoto = false;
  bool _isPublishing = false;

  @override
  void dispose() {
    _captionController.dispose();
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
      setState(() => _photoBytes = bytes);
    } catch (_) {
      if (!mounted) return;
      _showMessage('Unable to open the selected photo source.');
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  Future<void> _showPhotoSourceSheet() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              FixbackSizes.pagePadding,
              FixbackSizes.space2,
              FixbackSizes.pagePadding,
              FixbackSizes.space4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Upload Photo'),
                  subtitle: const Text('Choose from photos'),
                  onTap: () => Navigator.of(sheetContext).pop(
                    ImageSource.gallery,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.camera_alt_outlined),
                  title: const Text('Take Photo'),
                  subtitle: const Text('Open camera'),
                  onTap: () => Navigator.of(sheetContext).pop(
                    ImageSource.camera,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (source != null && mounted) await _pickPhoto(source);
  }

  Future<void> _publish() async {
    final callback = widget.onPublish;
    if (callback == null || _isPublishing) return;

    setState(() => _isPublishing = true);
    try {
      await callback(
        caption: _captionController.text.trim(),
        photoBytes: _photoBytes,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      _showMessage('Your post could not be published. Please try again.');
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final hasContent =
        _captionController.text.trim().isNotEmpty || _photoBytes != null;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            AppMenuHeader(
              key: const ValueKey('create-post-header'),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('create-post-close-button'),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  Text(
                    'Create Post',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const ValueKey('create-post-publish-button'),
                    onPressed: widget.onPublish == null ||
                            !hasContent ||
                            _isPublishing
                        ? null
                        : _publish,
                    child: _isPublishing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Publish'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(FixbackSizes.pagePadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const ValueKey('create-post-caption-input'),
                      controller: _captionController,
                      minLines: 4,
                      maxLines: 8,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                      style: theme.textTheme.bodyLarge,
                      decoration: InputDecoration(
                        hintText: 'What do you want to share?',
                        hintStyle: theme.textTheme.bodyLarge?.copyWith(
                          color: fixback.textSecondary,
                        ),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space4),
                    if (_photoBytes != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.cardRadius,
                        ),
                        child: Image.memory(
                          _photoBytes!,
                          width: double.infinity,
                          height: 280,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _photoBytes = null),
                          icon: const Icon(Icons.close_rounded, size: 18),
                          label: const Text('Remove photo'),
                        ),
                      ),
                    ] else
                      OutlinedButton.icon(
                        key: const ValueKey('create-post-add-photo-button'),
                        onPressed: _isPickingPhoto ? null : _showPhotoSourceSheet,
                        icon: _isPickingPhoto
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.photo_library_outlined),
                        label: Text(
                          _isPickingPhoto ? 'Opening photos…' : 'Add Photo',
                        ),
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          minimumSize: const Size.fromHeight(48),
                          foregroundColor: theme.colorScheme.primary,
                          side: BorderSide(color: fixback.borderSubtle),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.radiusMedium,
                            ),
                          ),
                        ),
                      ),
                    if (widget.onPublish == null) ...[
                      const SizedBox(height: FixbackSizes.space4),
                      Container(
                        padding: const EdgeInsets.all(FixbackSizes.space3),
                        decoration: BoxDecoration(
                          color: fixback.surfaceContainer,
                          borderRadius: BorderRadius.circular(
                            FixbackSizes.radiusMedium,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: fixback.textSecondary,
                            ),
                            const SizedBox(width: FixbackSizes.space2),
                            Expanded(
                              child: Text(
                                'Post publishing is not connected yet. '
                                'Your content will not be uploaded.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: fixback.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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
