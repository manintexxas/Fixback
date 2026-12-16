import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/features/auth/presentation/shared/widgets/auth_surface_decoration.dart';

Future<T?> showAuthAnchoredDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  GlobalKey? cardAnchorKey,
}) {
  Offset? anchorCenter;

  final cardContext = cardAnchorKey?.currentContext;
  final cardObject = cardContext?.findRenderObject();

  if (cardObject is RenderBox && cardObject.hasSize) {
    final overlayState = Overlay.of(context, rootOverlay: true);

    final overlayObject = overlayState.context.findRenderObject();

    if (overlayObject != null) {
      anchorCenter = cardObject.localToGlobal(
        cardObject.size.center(Offset.zero),
        ancestor: overlayObject,
      );
    }
  }

  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: false,
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(
        alpha: 0.12,
      ),
      barrierLabel: 'Authentication dialog',
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Material(
          color: Colors.transparent,
          child: SizedBox.expand(
            child: CustomSingleChildLayout(
              delegate: _AuthAnchoredDialogLayoutDelegate(
                anchorCenter: anchorCenter,
              ),
              child: builder(dialogContext),
            ),
          ),
        );
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curvedAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );

        final scaleAnimation = Tween<double>(
          begin: 0.94,
          end: 1,
        ).animate(curvedAnimation);

        return FadeTransition(
          opacity: curvedAnimation,
          child: ScaleTransition(scale: scaleAnimation, child: child),
        );
      },
    ),
  );
}

class AuthAnchoredDialog extends StatelessWidget {
  const AuthAnchoredDialog({
    required this.icon,
    required this.foregroundColor,
    required this.iconBackground,
    required this.title,
    required this.description,
    required this.actions,
    this.extra,
    this.headerAction,
    super.key,
  });

  final IconData icon;
  final Color foregroundColor;
  final Color iconBackground;

  final String title;
  final String description;

  final Widget actions;
  final Widget? extra;
  final Widget? headerAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return SizedBox(
      width: 340,
      child: DecoratedBox(
        decoration: AuthSurfaceDecoration.notificationLike(
          context,
          foregroundColor: foregroundColor,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(FixbackSizes.radiusMedium),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(FixbackSizes.space5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: iconBackground,
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.radiusSmall,
                        ),
                      ),
                      child: Icon(
                        icon,
                        color: foregroundColor,
                        size: FixbackSizes.iconMedium,
                      ),
                    ),
                    const Spacer(),
                    ?headerAction,
                  ],
                ),

                const SizedBox(height: FixbackSizes.space5),

                Text(
                  title,
                  style: FixbackTypography.titleMediumStyle.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),

                const SizedBox(height: FixbackSizes.space2),

                Text(
                  description,
                  style: FixbackTypography.bodySmallStyle.copyWith(
                    color: colors.textSecondary,
                  ),
                ),

                if (extra != null) ...[
                  const SizedBox(height: FixbackSizes.space3),
                  extra!,
                ],

                const SizedBox(height: FixbackSizes.space5),

                actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AuthDialogInformationOption extends StatelessWidget {
  const AuthDialogInformationOption({
    required this.title,
    required this.description,
    super.key,
  });

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FixbackColors.of(context);

    return Semantics(
      container: true,
      label: '$title. $description',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: FixbackTypography.labelLargeStyle.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              description,
              style: FixbackTypography.bodySmallStyle.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthAnchoredDialogLayoutDelegate extends SingleChildLayoutDelegate {
  const _AuthAnchoredDialogLayoutDelegate({required this.anchorCenter});

  final Offset? anchorCenter;

  static const double _margin = FixbackSizes.space4;
  static const double _maximumWidth = 340;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final availableWidth = math.max(0.0, constraints.maxWidth - (_margin * 2));

    final availableHeight = math.max(
      0.0,
      constraints.maxHeight - (_margin * 2),
    );

    return BoxConstraints(
      maxWidth: math.min(_maximumWidth, availableWidth),
      maxHeight: availableHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final center = anchorCenter ?? size.center(Offset.zero);

    final minimumLeft = math.min(
      _margin,
      math.max(0.0, size.width - childSize.width),
    );

    final maximumLeft = math.max(
      minimumLeft,
      size.width - childSize.width - _margin,
    );

    final minimumTop = math.min(
      _margin,
      math.max(0.0, size.height - childSize.height),
    );

    final maximumTop = math.max(
      minimumTop,
      size.height - childSize.height - _margin,
    );

    final left = (center.dx - childSize.width / 2)
        .clamp(minimumLeft, maximumLeft)
        .toDouble();

    final top = (center.dy - childSize.height / 2)
        .clamp(minimumTop, maximumTop)
        .toDouble();

    return Offset(left, top);
  }

  @override
  bool shouldRelayout(covariant _AuthAnchoredDialogLayoutDelegate oldDelegate) {
    return oldDelegate.anchorCenter != anchorCenter;
  }
}
