import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

class AuthIconActionButton extends StatefulWidget {
  const AuthIconActionButton({
    required this.icon,
    required this.tooltip,
    required this.semanticLabel,
    required this.onPressed,
    this.enabled = true,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool enabled;

  @override
  State<AuthIconActionButton> createState() => _AuthIconActionButtonState();
}

class _AuthIconActionButtonState extends State<AuthIconActionButton> {
  bool _isHovered = false;
  bool _isPressed = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    final Color backgroundColor;

    if (!widget.enabled) {
      backgroundColor = Colors.transparent;
    } else if (_isPressed) {
      backgroundColor = theme.colorScheme.primary.withValues(alpha: 0.09);
    } else if (_isHovered) {
      backgroundColor = colors.surfaceContainer.withValues(alpha: 0.55);
    } else {
      backgroundColor = Colors.transparent;
    }

    final iconColor = Color.lerp(
      colors.textSecondary,
      theme.colorScheme.primary,
      _isPressed
          ? 0.55
          : _isHovered
          ? 0.30
          : 0,
    )!;

    return Semantics(
      button: true,
      label: widget.semanticLabel,
      enabled: widget.enabled,
      child: Tooltip(
        message: widget.tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.enabled ? widget.onPressed : null,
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
            mouseCursor: widget.enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              width: FixbackSizes.minimumTouchTarget,
              height: FixbackSizes.minimumTouchTarget,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
                border: _isFocused
                    ? Border.all(color: colors.borderSubtle, width: 1)
                    : null,
              ),
              child: Icon(
                widget.icon,
                size: FixbackSizes.iconMedium,
                color: widget.enabled ? iconColor : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
