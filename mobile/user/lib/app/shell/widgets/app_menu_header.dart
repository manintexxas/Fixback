import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

/// Shared 64px header frame for the main FIXBACK menu pages.
///
/// Menus provide their own content while this component keeps header height,
/// horizontal alignment and the optional bottom divider consistent.
class AppMenuHeader extends StatelessWidget {
  const AppMenuHeader({
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: FixbackSizes.pagePadding,
    ),
    this.backgroundColor,
    this.showBottomBorder = true,
    super.key,
  });

  static const double height = 64;

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final bool showBottomBorder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Container(
      key: key,
      width: double.infinity,
      height: height,
      padding: padding,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor ?? theme.colorScheme.surface,
        border: showBottomBorder
            ? Border(
                bottom: BorderSide(
                  color: fixback.borderSubtle,
                  width: 1,
                ),
              )
            : null,
      ),
      child: child,
    );
  }
}
