
import 'package:flutter/material.dart';
import 'package:user/features/auth/application/auth_controller.dart';
import 'package:user/features/message/presentation/pages/message_page.dart';
import 'package:user/features/profile/presentation/pages/profile_page.dart';

/// FIXBACK application shell.
/// AppShell owns the five-tab navigation and displays each feature page.
class AppShell extends StatefulWidget {
  const AppShell({required this.authController, super.key});

  final AuthController authController;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _homeIndex = 0;
  static const int _activityIndex = 1;
  static const int _mapsIndex = 2;
  static const int _messageIndex = 3;
  static const int _profileIndex = 4;

  int _selectedIndex = _homeIndex;
  bool _isLoggingOut = false;

  Future<void> _confirmAndLogout() async {
    if (_isLoggingOut) return;

    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to sign in again to use FIXBACK.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('LOG OUT'),
          ),
        ],
      ),
    );

    if (shouldLogout != true || !mounted) return;

    setState(() => _isLoggingOut = true);

    try {
      await widget.authController.logout();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to log out. Check your connection and try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoggingOut = false);
    }
  }

  // Changes the active tab while preserving each page's state.
  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _selectedIndex,
          children: [
            _HomePage(
              isLoggingOut: _isLoggingOut,
              onLogout: _confirmAndLogout,
            ),
            _ActivityPage(),
            _MapsPage(),
            MessagePage(),
            ProfilePage(),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNavigation(context),
    );
  }

  // The five-tab navigation remains owned by AppShell.
  Widget _buildBottomNavigation(BuildContext context) {
    return SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
            top: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: 0.7,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: SizedBox(
            height: 50,
            child: Row(
              children: [
                Expanded(
                  child: _ShellNavigationItem(
                    tooltip: 'Home',
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home_rounded,
                    selected: _selectedIndex == _homeIndex,
                    onTap: () => _selectTab(_homeIndex),
                  ),
                ),
                Expanded(
                  child: _ShellNavigationItem(
                    tooltip: 'Activity',
                    icon: Icons.notifications_none_rounded,
                    selectedIcon: Icons.notifications_rounded,
                    selected: _selectedIndex == _activityIndex,
                    onTap: () => _selectTab(_activityIndex),
                  ),
                ),
                Expanded(
                  child: _ShellNavigationItem(
                    tooltip: 'Maps',
                    icon: Icons.map_outlined,
                    selectedIcon: Icons.map_rounded,
                    selected: _selectedIndex == _mapsIndex,
                    isCenterHero: true,
                    onTap: () => _selectTab(_mapsIndex),
                  ),
                ),
                Expanded(
                  child: _ShellNavigationItem(
                    tooltip: 'Message',
                    icon: Icons.chat_bubble_outline_rounded,
                    selectedIcon: Icons.chat_bubble_rounded,
                    selected: _selectedIndex == _messageIndex,
                    onTap: () => _selectTab(_messageIndex),
                  ),
                ),
                Expanded(
                  child: _ShellNavigationItem(
                    tooltip: 'Profile',
                    icon: Icons.person_outline_rounded,
                    selectedIcon: Icons.person_rounded,
                    selected: _selectedIndex == _profileIndex,
                    onTap: () => _selectTab(_profileIndex),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// HOME
class _HomePage extends StatelessWidget {
  const _HomePage({
    required this.isLoggingOut,
    required this.onLogout,
  });

  final bool isLoggingOut;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _PageHeader(
          leading: const _HomeBrandMark(),
          actions: [
            _HeaderIconButton(
              tooltip: isLoggingOut ? 'Logging out' : 'Log out',
              icon: Icons.logout_rounded,
              onPressed: isLoggingOut ? null : onLogout,
            ),
            _HeaderIconButton(
              tooltip: 'Search',
              icon: Icons.search_rounded,
              onPressed: () {},
            ),
            _HeaderIconButton(
              tooltip: 'Filter',
              icon: Icons.tune_rounded,
              onPressed: () {},
            ),
          ],
        ),
        const Expanded(child: _UnderConstructionPlaceholder()),
      ],
    );
  }
}

class _HomeBrandMark extends StatelessWidget {
  const _HomeBrandMark();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(13),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.location_on_rounded,
        size: 24,
        color: colors.onPrimary,
      ),
    );
  }
}

// ACTIVITY
class _ActivityPage extends StatelessWidget {
  const _ActivityPage();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        _PageHeader(
          leading: Text('Activity', style: textTheme.titleLarge),
          actions: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '0',
                style: textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            _HeaderIconButton(
              tooltip: 'Filter activity',
              icon: Icons.filter_list_rounded,
              onPressed: () {},
            ),
          ],
        ),
        const Expanded(child: _UnderConstructionPlaceholder()),
      ],
    );
  }
}

// MAPS
class _MapsPage extends StatelessWidget {
  const _MapsPage();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Stack(
      children: [
        const Positioned.fill(
          child: _UnderConstructionPlaceholder(),
        ),
        Positioned(
          top: 14,
          left: 16,
          right: 16,
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: colors.surface,
                  elevation: 1,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {},
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Search places',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Material(
                color: colors.surface,
                elevation: 1,
                borderRadius: BorderRadius.circular(16),
                child: IconButton(
                  tooltip: 'Map layers',
                  onPressed: () {},
                  icon: const Icon(Icons.layers_outlined),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// SHARED HEADER
class _PageHeader extends StatelessWidget {
  const _PageHeader({
    required this.leading,
    required this.actions,
  });

  final Widget leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
      child: Row(
        children: [
          Expanded(child: leading),
          ...actions,
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }
}

// PLACEHOLDER FOR FEATURES THAT ARE NOT IMPLEMENTED YET
class _UnderConstructionPlaceholder extends StatelessWidget {
  const _UnderConstructionPlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.construction_rounded,
              size: 38,
              color: colors.onSurfaceVariant.withValues(alpha: 0.72),
            ),
            const SizedBox(height: 14),
            Text(
              'Under Construction',
              textAlign: TextAlign.center,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              "We're preparing this space for you.",
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// BOTTOM NAVIGATION ITEM
class _ShellNavigationItem extends StatelessWidget {
  const _ShellNavigationItem({
    required this.tooltip,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
    this.isCenterHero = false,
  });

  final String tooltip;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final bool isCenterHero;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final backgroundColor = isCenterHero
        ? (selected ? colors.primary : colors.primaryContainer)
        : (selected ? colors.secondaryContainer : Colors.transparent);

    final foregroundColor = isCenterHero
        ? (selected ? colors.onPrimary : colors.onPrimaryContainer)
        : (selected ? colors.onSecondaryContainer : colors.onSurfaceVariant);

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(isCenterHero ? 17 : 15),
    );

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: Center(
          child: Material(
            color: backgroundColor,
            shape: shape,
            child: InkWell(
              onTap: onTap,
              customBorder: shape,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: isCenterHero ? 50 : 46,
                height: isCenterHero ? 50 : 46,
                alignment: Alignment.center,
                child: Icon(
                  selected ? selectedIcon : icon,
                  size: isCenterHero ? 25 : 23,
                  color: foregroundColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
