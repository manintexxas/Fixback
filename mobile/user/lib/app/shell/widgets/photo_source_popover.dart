import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

enum PhotoSourceAction { takePhoto, uploadPhoto }

/// Owns an anchored photo-source popover and its outside-dismiss behavior.
class PhotoSourcePopoverController {
  static const double _popoverWidth = 240;
  static const double _popoverHeight = 128;
  static const double _screenMargin = 12;

  OverlayEntry? _entry;
  Completer<PhotoSourceAction?>? _selectionCompleter;

  bool get isOpen => _entry != null;

  Future<PhotoSourceAction?> show({
    required BuildContext context,
    required GlobalKey anchorKey,
  }) {
    if (_entry != null) return Future.value(null);

    final anchorObject = anchorKey.currentContext?.findRenderObject();
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayObject = overlay.context.findRenderObject();

    if (anchorObject is! RenderBox ||
        !anchorObject.hasSize ||
        overlayObject is! RenderBox ||
        !overlayObject.hasSize) {
      return Future.value(null);
    }

    final anchorOffset = anchorObject.localToGlobal(
      Offset.zero,
      ancestor: overlayObject,
    );
    final anchorRect = anchorOffset & anchorObject.size;
    final overlaySize = overlayObject.size;

    final maximumLeft = math.max(
      _screenMargin,
      overlaySize.width - _popoverWidth - _screenMargin,
    );
    final left = (anchorRect.center.dx - _popoverWidth / 2)
        .clamp(_screenMargin, maximumLeft)
        .toDouble();

    final safeTop = MediaQuery.paddingOf(context).top + 8;
    final safeBottom = overlaySize.height -
        MediaQuery.paddingOf(context).bottom -
        8;
    final aboveTop = anchorRect.top - _popoverHeight - 12;
    final belowTop = anchorRect.bottom + 12;
    final maximumTop = math.max(safeTop, safeBottom - _popoverHeight);
    final top = aboveTop >= safeTop
        ? aboveTop
        : belowTop + _popoverHeight <= safeBottom
            ? belowTop
            : (safeBottom - _popoverHeight)
                .clamp(safeTop, maximumTop)
                .toDouble();

    final completer = Completer<PhotoSourceAction?>();
    _selectionCompleter = completer;

    _entry = OverlayEntry(
      builder: (overlayContext) {
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('photo-source-popover-dismiss'),
                behavior: HitTestBehavior.opaque,
                onTap: dismiss,
                child: const ColoredBox(color: Colors.transparent),
              ),
            ),
            Positioned(
              left: left,
              top: top,
              width: _popoverWidth,
              child: PhotoSourcePopover(
                onSelected: _completeSelection,
              ),
            ),
          ],
        );
      },
    );

    overlay.insert(_entry!);
    return completer.future;
  }

  void _completeSelection(PhotoSourceAction action) {
    _close(action);
  }

  void dismiss() {
    _close(null);
  }

  void _close(PhotoSourceAction? action) {
    final entry = _entry;
    _entry = null;

    if (entry != null) {
      entry.remove();
      entry.dispose();
    }

    final completer = _selectionCompleter;
    _selectionCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(action);
    }
  }
}

/// Shared visual treatment for Home composer and Profile photo selection.
class PhotoSourcePopover extends StatelessWidget {
  const PhotoSourcePopover({
    required this.onSelected,
    super.key,
  });

  final ValueChanged<PhotoSourceAction> onSelected;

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
                onTap: () => onSelected(PhotoSourceAction.takePhoto),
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
                onTap: () => onSelected(PhotoSourceAction.uploadPhoto),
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
