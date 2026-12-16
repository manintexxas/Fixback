import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

/// A single, independent Settings row following the FIXBACK post container style.
class SettingsField extends StatelessWidget {
  const SettingsField({
    required this.icon,
    required this.title,
    required this.description,
    required this.trailing,
    this.fieldKey,
    super.key,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget trailing;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Container(
      key: fieldKey,
      width: double.infinity,
      padding: const EdgeInsets.all(FixbackSizes.cardPadding),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(FixbackSizes.cardRadius),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.075),
              borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            ),
            child: Icon(
              icon,
              size: 19,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: FixbackSizes.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: FixbackSizes.space2),
          trailing,
        ],
      ),
    );
  }
}

class SettingsFieldAction extends StatelessWidget {
  const SettingsFieldAction({
    required this.label,
    required this.onPressed,
    this.isDestructive = false,
    this.isBusy = false,
    this.buttonKey,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isDestructive;
  final bool isBusy;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);
    final foreground = isDestructive
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    final background = isDestructive
        ? colors.errorContainer
        : theme.colorScheme.primary.withValues(alpha: 0.10);

    return SizedBox(
      height: 38,
      child: FilledButton(
        key: buttonKey,
        onPressed: isBusy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: colors.surfaceContainer,
          disabledForegroundColor: colors.textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space3),
          minimumSize: const Size(72, 38),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
          ),
          textStyle: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.15,
          ),
        ),
        child: isBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              )
            : Text(label),
      ),
    );
  }
}

class SettingsFieldStatus extends StatelessWidget {
  const SettingsFieldStatus({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);
    final theme = Theme.of(context);

    return Text(
      label,
      style: theme.textTheme.labelSmall?.copyWith(
        color: colors.textSecondary,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.25,
      ),
    );
  }
}
