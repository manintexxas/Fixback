import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:image_picker/image_picker.dart';

import 'package:user/core/location/location_access_dialog.dart';
import 'package:user/core/location/location_permission_service.dart';

/// Community photo-and-text feed surface. No sample posts are fabricated.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const double _postImageAspectRatio = 4 / 5;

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

  void _searchAccounts(String query) {
    if (query.trim().isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Account search is not connected yet.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            FixbackSizes.pagePadding,
            FixbackSizes.space3,
            FixbackSizes.pagePadding,
            FixbackSizes.space2,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Home',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              SizedBox(
                width: 184,
                child: TextField(
                  controller: _accountSearchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _searchAccounts,
                  style: theme.textTheme.bodySmall,
                  decoration: InputDecoration(
                    hintText: 'Search accounts...',
                    hintStyle: theme.textTheme.bodySmall?.copyWith(
                      color: fixback.textSecondary,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: FixbackSizes.iconMedium,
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
            ],
          ),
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
                Text(
                  'Share what\'s happening around you.',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: FixbackSizes.space3),
                Wrap(
                  spacing: FixbackSizes.space2,
                  runSpacing: FixbackSizes.space2,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isPickingPhoto
                          ? null
                          : () => _pickPhoto(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Take Photo'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isPickingPhoto
                          ? null
                          : () => _pickPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Upload Photo'),
                    ),
                  ],
                ),
                if (_isPickingPhoto) ...[
                  const SizedBox(height: FixbackSizes.space3),
                  const LinearProgressIndicator(),
                ],
                if (_selectedPhoto != null) ...[
                  const SizedBox(height: FixbackSizes.space4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      FixbackSizes.radiusLarge,
                    ),
                    child: AspectRatio(
                      aspectRatio: _postImageAspectRatio,
                      child: Image.memory(
                        _selectedPhoto!,
                        fit: BoxFit.cover,
                        width: double.infinity,
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _selectedPhoto = null),
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Remove photo'),
                    ),
                  ),
                ],
                const SizedBox(height: FixbackSizes.space4),
                Divider(color: fixback.borderSubtle, height: 1),
                const SizedBox(height: FixbackSizes.space5),
                const _EmptyFeedState(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyFeedState extends StatelessWidget {
  const _EmptyFeedState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 220),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(FixbackSizes.space4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.photo_library_outlined,
                size: 38,
                color: fixback.textSecondary.withValues(alpha: 0.72),
              ),
              const SizedBox(height: FixbackSizes.space3),
              Text(
                'Community posts will appear here',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: FixbackSizes.space1),
              Text(
                'There are no posts available to show yet.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: fixback.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
