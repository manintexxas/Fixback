import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthBrandHeader extends StatelessWidget {
  const AuthBrandHeader({
    this.isCompact = false,
    this.title = 'Welcome Back',
    this.subtitle = 'Report issues. Help improve the places we share.',
    super.key,
  });

  final bool isCompact;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(child: _DummyBrandMark(size: isCompact ? 42 : 46)),

        SizedBox(height: isCompact ? FixbackSizes.space1 : FixbackSizes.space2),

        Text(
          title,
          textAlign: TextAlign.center,
          style: FixbackTypography.headingMediumStyle.copyWith(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),

        const SizedBox(height: FixbackSizes.space1),

        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 285),
          child: Center(
            child: Text(
              subtitle,
              textAlign: TextAlign.center,
              style: FixbackTypography.bodySmallStyle.copyWith(
                color: FixbackColors.of(context).textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DummyBrandMark extends StatelessWidget {
  const _DummyBrandMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                theme.colorScheme.primary,
                theme.colorScheme.primary.withValues(alpha: 0.78),
              ],
            ),
          ),
          child: Icon(
            Icons.location_searching_rounded,
            color: theme.colorScheme.onPrimary,
            size: size * 0.53,
          ),
        ),

        Positioned(
          top: -4,
          right: -4,
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.colorScheme.surface,
              border: Border.all(color: colors.borderSubtle),
            ),
            child: Icon(Icons.add, size: 10, color: theme.colorScheme.primary),
          ),
        ),
      ],
    );
  }
}
