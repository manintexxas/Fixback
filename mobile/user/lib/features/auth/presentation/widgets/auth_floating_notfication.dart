import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

enum AuthNotificationTone { info, warning, error, success }

class AuthNotificationData {
  const AuthNotificationData({
    required this.title,
    required this.message,
    this.tone = AuthNotificationTone.info,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final AuthNotificationTone tone;

  final String? actionLabel;
  final VoidCallback? onAction;
}

class AuthFloatingNotification extends StatelessWidget {
  const AuthFloatingNotification({
    required this.data,
    required this.visible,
    required this.onDismiss,
    super.key,
  });

  final AuthNotificationData data;
  final bool visible;
  final VoidCallback onDismiss;

  Color _foregroundColor(BuildContext context, FixbackColors colors) {
    switch (data.tone) {
      case AuthNotificationTone.info:
        return colors.info;

      case AuthNotificationTone.warning:
        return colors.warning;

      case AuthNotificationTone.error:
        return Theme.of(context).colorScheme.error;

      case AuthNotificationTone.success:
        return colors.success;
    }
  }

  Color _containerColor(FixbackColors colors) {
    switch (data.tone) {
      case AuthNotificationTone.info:
        return colors.infoContainer;

      case AuthNotificationTone.warning:
        return colors.warningContainer;

      case AuthNotificationTone.error:
        return colors.errorContainer;

      case AuthNotificationTone.success:
        return colors.successContainer;
    }
  }

  IconData _icon() {
    switch (data.tone) {
      case AuthNotificationTone.info:
        return Icons.info_outline_rounded;

      case AuthNotificationTone.warning:
        return Icons.warning_amber_rounded;

      case AuthNotificationTone.error:
        return Icons.error_outline_rounded;

      case AuthNotificationTone.success:
        return Icons.check_circle_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final foreground = _foregroundColor(context, colors);
    final containerColor = _containerColor(colors);

    return IgnorePointer(
      ignoring: !visible,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: visible ? 1 : 0),
        duration: Duration(milliseconds: visible ? 340 : 200),
        curve: visible ? Curves.easeOutCubic : Curves.easeInCubic,
        builder: (context, progress, child) {
          return Opacity(
            opacity: progress,
            child: FractionalTranslation(
              translation: Offset(0, -0.18 * (1 - progress)),
              child: child,
            ),
          );
        },
        child: Semantics(
          liveRegion: true,
          container: true,
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space3,
                vertical: FixbackSizes.space2,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                border: Border.all(
                  color: foreground.withValues(alpha: 0.28),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: colors.shadow,
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: containerColor,
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.radiusSmall,
                      ),
                    ),
                    child: Icon(
                      _icon(),
                      color: foreground,
                      size: FixbackSizes.iconMedium,
                    ),
                  ),

                  const SizedBox(width: FixbackSizes.space3),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          data.title,
                          style: FixbackTypography.labelLargeStyle.copyWith(
                            color: theme.colorScheme.onSurface,
                          ),
                        ),

                        const SizedBox(height: 2),

                        Text(
                          data.message,
                          style: FixbackTypography.bodySmallStyle.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),

                  IconButton(
                    onPressed: onDismiss,
                    tooltip: 'Dismiss notification',
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.close_rounded,
                      size: FixbackSizes.iconSmall,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
