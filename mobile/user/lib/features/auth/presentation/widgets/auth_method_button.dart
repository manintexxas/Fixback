import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthMethodButton extends StatelessWidget {
  const AuthMethodButton({
    required this.label,
    required this.assetPath,
    required this.semanticLabel,
    required this.onPressed,
    super.key,
  });

  final String label;
  final String assetPath;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final isEnabled = onPressed != null;

    return SizedBox(
      width: double.infinity,
      height: 48,
      child: Tooltip(
        message: semanticLabel,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.colorScheme.onSurface,
            disabledForegroundColor: theme.disabledColor,
            backgroundColor: colors.surfaceContainer,
            disabledBackgroundColor: colors.surfaceContainer,
            side: BorderSide(color: colors.borderSubtle, width: 1),
            padding: const EdgeInsets.symmetric(
              horizontal: FixbackSizes.space2,
            ),
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            ),
          ),
          child: Semantics(
            button: true,
            enabled: isEnabled,
            label: semanticLabel,
            child: Opacity(
              opacity: isEnabled ? 1 : 0.38,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        assetPath,
                        width: FixbackSizePrimitives.iconLarge,
                        height: FixbackSizePrimitives.iconLarge,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) {
                          return const SizedBox(width: 20, height: 20);
                        },
                      ),

                      const SizedBox(width: 6),

                      Text(
                        label,
                        style: FixbackTypography.bodySmallStyle.copyWith(
                          color: colors.textSecondary,
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
