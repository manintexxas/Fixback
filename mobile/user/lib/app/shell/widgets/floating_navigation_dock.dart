import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

/// Compact floating icon-only dock for the five established FIXBACK tabs.
class FloatingNavigationDock extends StatelessWidget {
  const FloatingNavigationDock({
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.hasUnreadActivity = false,
    this.hasUnreadMessages = false,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool hasUnreadActivity;
  final bool hasUnreadMessages;

  static const double height = 64;

  static const _destinations = [
    _Destination('Home', Icons.home_outlined, Icons.home_rounded),
    _Destination(
      'Activity',
      Icons.notifications_none_rounded,
      Icons.notifications_rounded,
    ),
    _Destination(
      'Maps',
      Icons.map_outlined,
      Icons.map_rounded,
      isCenterHero: true,
    ),
    _Destination(
      'Message',
      Icons.chat_bubble_outline_rounded,
      Icons.chat_bubble_rounded,
    ),
    _Destination('Profile', Icons.person_outline_rounded, Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    // Constrain height before using Center. An unconstrained Center can expand
    // to the viewport height when this widget is placed in a Stack.
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: FixbackSizes.space4),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              key: const ValueKey('floating-navigation-dock'),
              height: height,
              padding: const EdgeInsets.symmetric(
                horizontal: FixbackSizes.space2,
                vertical: FixbackSizes.space2,
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(
                  FixbackBottomNavigationTokens.dockRadius,
                ),
                border: Border.all(
                  color: fixback.borderSubtle.withValues(alpha: 0.8),
                ),
                boxShadow: [
                  BoxShadow(
                    color: FixbackBottomNavigationTokens.shadowColor(fixback)
                        .withValues(alpha: 0.18),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const followerWidth = 48.0;
                  const followerHeight = 44.0;
                  final segmentWidth =
                      constraints.maxWidth / _destinations.length;

                  return Stack(
                    children: [
                      AnimatedPositioned(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        left: segmentWidth * selectedIndex +
                            (segmentWidth - followerWidth) / 2,
                        top: (constraints.maxHeight - followerHeight) / 2,
                        width: followerWidth,
                        height: followerHeight,
                        child: Container(
                          key: const ValueKey(
                            'floating-navigation-gliding-follower',
                          ),
                          decoration: BoxDecoration(
                            color: fixback.accentLilac.withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.radiusLarge,
                            ),
                            border: Border.all(
                              color: fixback.accentLilac.withValues(
                                alpha: 0.14,
                              ),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: fixback.shadow.withValues(alpha: 0.14),
                                blurRadius: 12,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < _destinations.length; i++)
                            Expanded(
                              child: _DockItem(
                                destination: _destinations[i],
                                selected: selectedIndex == i,
                                reduceMotion: reduceMotion,
                                showUnreadIndicator:
                                    (i == 1 && hasUnreadActivity) ||
                                    (i == 3 && hasUnreadMessages),
                                onTap: () => onDestinationSelected(i),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Destination {
  const _Destination(
    this.label,
    this.icon,
    this.selectedIcon, {
    this.isCenterHero = false,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool isCenterHero;
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.destination,
    required this.selected,
    required this.reduceMotion,
    required this.showUnreadIndicator,
    required this.onTap,
  });

  final _Destination destination;
  final bool selected;
  final bool reduceMotion;
  final bool showUnreadIndicator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final center = destination.isCenterHero;

    final background = center
        ? (selected
            ? theme.colorScheme.primary
            : theme.colorScheme.primaryContainer)
        : Colors.transparent;
    final foreground = center
        ? (selected
            ? theme.colorScheme.onPrimary
            : theme.colorScheme.onPrimaryContainer)
        : (selected
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(
        center ? FixbackSizes.radiusLarge : FixbackSizes.radiusMedium,
      ),
    );

    return Tooltip(
      message: destination.label,
      child: Semantics(
        label: showUnreadIndicator
            ? '${destination.label}, unread'
            : destination.label,
        button: true,
        selected: selected,
        child: SizedBox(
          width: FixbackSizes.minimumTouchTarget,
          height: FixbackSizes.minimumTouchTarget,
          child: Center(
            child: AnimatedContainer(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: center ? 48 : 44,
              height: center ? 48 : 44,
              decoration: ShapeDecoration(color: background, shape: shape),
              child: Material(
                color: Colors.transparent,
                shape: shape,
                child: InkWell(
                  customBorder: shape,
                  onTap: onTap,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                            child: Icon(
                              selected
                                  ? destination.selectedIcon
                                  : destination.icon,
                              key: ValueKey<bool>(selected),
                              size: FixbackSizes.iconLarge,
                              color: foreground,
                            ),
                          ),
                        ),
                      ),
                      if (showUnreadIndicator)
                        Positioned(
                          top: 7,
                          right: 7,
                          child: Container(
                            key: ValueKey(
                              'floating-navigation-unread-${destination.label.toLowerCase()}',
                            ),
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: theme.colorScheme.surface,
                                width: 1.5,
                              ),
                            ),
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
