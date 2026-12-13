import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthTextLink extends StatefulWidget {
  const AuthTextLink({
    required this.label,
    required this.onPressed,
    this.highlighted = false,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;
  final bool highlighted;

  @override
  State<AuthTextLink> createState() => _AuthTextLinkState();
}

class _AuthTextLinkState extends State<AuthTextLink> {
  bool _isHovered = false;
  bool _isPressed = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    final isLightMode = theme.colorScheme.brightness == Brightness.light;

    final primaryHsl = HSLColor.fromColor(primary);

    // Increase saturation only while rate limiting is active.
    final emphasizedColor = widget.highlighted
        ? primaryHsl
              .withSaturation(
                (primaryHsl.saturation * 1.45).clamp(0.0, 1.0).toDouble(),
              )
              .withLightness(
                (primaryHsl.lightness * (isLightMode ? 0.94 : 1.04))
                    .clamp(0.0, 0.92)
                    .toDouble(),
              )
              .toColor()
        : primary;

    final isInteracting = _isHovered || _isPressed || _isFocused;

    final interactionColor = isInteracting
        ? Color.lerp(emphasizedColor, onSurface, 0.12)!
        : emphasizedColor;

    final List<Shadow> glowShadows;

    if (!widget.highlighted) {
      glowShadows = const [];
    } else if (isLightMode) {
      glowShadows = [
        Shadow(
          color: emphasizedColor.withValues(alpha: 0.30),
          blurRadius: 5,
          offset: Offset.zero,
        ),
        Shadow(
          color: emphasizedColor.withValues(alpha: 0.18),
          blurRadius: 11,
          offset: Offset.zero,
        ),
      ];
    } else {
      glowShadows = [
        Shadow(
          color: emphasizedColor.withValues(alpha: 0.32),
          blurRadius: 6,
          offset: Offset.zero,
        ),
        Shadow(
          color: emphasizedColor.withValues(alpha: 0.22),
          blurRadius: 13,
          offset: Offset.zero,
        ),
      ];
    }

    final linkStyle = FixbackTypography.labelMediumStyle.copyWith(
      color: interactionColor,
      fontWeight: widget.highlighted ? FontWeight.w700 : FontWeight.w500,
      decoration: TextDecoration.none,
      shadows: glowShadows,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onPressed,
        onHover: (value) {
          if (_isHovered != value) {
            setState(() {
              _isHovered = value;
            });
          }
        },
        onHighlightChanged: (value) {
          if (_isPressed != value) {
            setState(() {
              _isPressed = value;
            });
          }
        },
        onFocusChange: (value) {
          if (_isFocused != value) {
            setState(() {
              _isFocused = value;
            });
          }
        },
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusSmall),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FixbackSizes.space1,
            ),
            child: Center(
              widthFactor: 1,
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeInOutCubic,
                style: linkStyle,
                child: Text(widget.label),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
