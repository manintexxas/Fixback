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

class _AuthTextLinkState extends State<AuthTextLink>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulse;

  bool _isHovered = false;
  bool _isPressed = false;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );

    _pulse = CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut);

    _syncPulse();
  }

  void _syncPulse() {
    if (widget.highlighted) {
      _pulseController
        ..value = 0
        ..repeat(reverse: true);
    } else {
      _pulseController
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didUpdateWidget(covariant AuthTextLink oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.highlighted != widget.highlighted) {
      _syncPulse();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    final emphasizedColor = Color.lerp(primary, onSurface, 0.22)!;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onPressed,
        onHover: (value) {
          if (_isHovered != value) {
            setState(() => _isHovered = value);
          }
        },
        onHighlightChanged: (value) {
          if (_isPressed != value) {
            setState(() => _isPressed = value);
          }
        },
        onFocusChange: (value) {
          if (_isFocused != value) {
            setState(() => _isFocused = value);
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
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) {
                final pulseColor = widget.highlighted
                    ? Color.lerp(primary, emphasizedColor, _pulse.value)!
                    : primary;

                final interactionColor = _isHovered || _isPressed || _isFocused
                    ? Color.lerp(pulseColor, onSurface, 0.22)!
                    : pulseColor;

                return Center(
                  widthFactor: 1,
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeInOut,
                    style: FixbackTypography.labelMediumStyle.copyWith(
                      color: interactionColor,
                      fontWeight: widget.highlighted
                          ? FontWeight.w600
                          : FontWeight.w500,
                      decoration: TextDecoration.none,
                    ),
                    child: Text(widget.label),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
