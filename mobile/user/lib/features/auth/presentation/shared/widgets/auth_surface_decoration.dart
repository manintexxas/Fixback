import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

abstract final class AuthSurfaceDecoration {
  static BoxDecoration notificationLike(
    BuildContext context, {
    required Color foregroundColor,
  }) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return BoxDecoration(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
      border: Border.all(
        color: foregroundColor.withValues(alpha: 0.28),
        width: 1,
      ),
      boxShadow: [
        BoxShadow(
          color: colors.shadow,
          blurRadius: 22,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }
}
