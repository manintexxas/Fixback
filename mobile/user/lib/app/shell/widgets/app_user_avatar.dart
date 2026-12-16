import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

/// Consistent rounded-square identity tile for people and group avatars.
class AppUserAvatar extends StatelessWidget {
  const AppUserAvatar({
    required this.size,
    required this.child,
    this.backgroundColor,
    this.foregroundColor,
    this.borderRadius,
    super.key,
  });

  final double size;
  final Widget child;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final fixback = FixbackColors.of(context);

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: backgroundColor ?? fixback.surfaceContainer,
        borderRadius:
            borderRadius ?? BorderRadius.circular(FixbackSizes.radiusMedium),
      ),
      child: IconTheme(
        data: IconThemeData(color: foregroundColor),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: foregroundColor),
          child: child,
        ),
      ),
    );
  }
}
