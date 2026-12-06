import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/core/utils/app_motion.dart';
import 'package:user/features/activity/presentation/screens/activity_screen.dart';
import 'package:user/features/home/presentation/screens/home_screen.dart';
import 'package:user/features/profile/presentation/screens/profile_screen.dart';
import 'package:user/features/report/presentation/screens/report_screen.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _selectedIndex = 1;

  static const _screens = [
    _SettingsPlaceholder(),
    HomeScreen(),
    ActivityScreen(),
    ProfileScreen(),
  ];

  void _selectDestination(int index) {
    if (_selectedIndex == index) return;
    setState(() => _selectedIndex = index);
  }

  void _openReport() {
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const ReportScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: _screens),
      bottomNavigationBar: _NavigationDock(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectDestination,
        onReportPressed: _openReport,
      ),
    );
  }
}

class _NavigationDock extends StatelessWidget {
  const _NavigationDock({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onReportPressed,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onReportPressed;

  static const _destinations = [
    _NavigationDestination(
      label: 'Pengaturan',
      inactiveIcon: Icons.settings_outlined,
      activeIcon: Icons.settings_rounded,
    ),
    _NavigationDestination(
      label: 'Beranda',
      inactiveIcon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
    ),
    _NavigationDestination(
      label: 'Activity',
      inactiveIcon: Icons.dynamic_feed_outlined,
      activeIcon: Icons.dynamic_feed_rounded,
    ),
    _NavigationDestination(
      label: 'Profil',
      inactiveIcon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            FixbackColors.primary.withValues(alpha: 0.94),
            FixbackColors.primary,
          ],
        ),
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.22),
            width: 0.7,
          ),
        ),
        boxShadow: const [
          BoxShadow(
            color: FixbackColors.shadowStrong,
            blurRadius: 16,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                for (var slot = 0; slot < 5; slot++)
                  Expanded(
                    child: slot == 2
                        ? _ReportNavigationButton(onPressed: onReportPressed)
                        : _NavigationItem(
                            destination:
                                _destinations[slot < 2 ? slot : slot - 1],
                            selected:
                                selectedIndex == (slot < 2 ? slot : slot - 1),
                            onTap: () {
                              onDestinationSelected(slot < 2 ? slot : slot - 1);
                            },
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

class _NavigationItem extends StatefulWidget {
  const _NavigationItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _NavigationDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavigationItem> createState() => _NavigationItemState();
}

class _NavigationItemState extends State<_NavigationItem> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.destination.label,
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.destination.label,
        child: ExcludeSemantics(
          child: Center(
            child: SizedBox.square(
              dimension: 48,
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.onTap,
                  onTapDown: (_) => _setPressed(true),
                  onTapUp: (_) => _setPressed(false),
                  onTapCancel: () => _setPressed(false),
                  hoverColor: Colors.white.withValues(alpha: 0.12),
                  splashColor: Colors.white.withValues(alpha: 0.16),
                  highlightColor: Colors.white.withValues(alpha: 0.08),
                  child: AnimatedContainer(
                    duration: AppMotion.duration(context, AppMotion.navigation),
                    curve: AppMotion.curve(context, AppMotion.standard),
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.selected
                          ? Colors.white.withValues(alpha: 0.19)
                          : Colors.transparent,
                      border: widget.selected
                          ? Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            )
                          : null,
                    ),
                    child: Center(
                      child: AnimatedScale(
                        scale: _pressed
                            ? AppMotion.strongPressScale
                            : widget.selected
                            ? 1.04
                            : 1,
                        duration: AppMotion.duration(context, AppMotion.press),
                        curve: AppMotion.curve(context, AppMotion.standard),
                        child: Icon(
                          widget.selected
                              ? widget.destination.activeIcon
                              : widget.destination.inactiveIcon,
                          size: widget.selected ? 28 : 26,
                          color: Colors.white.withValues(
                            alpha: widget.selected ? 1 : 0.74,
                          ),
                        ),
                      ),
                    ),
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

class _ReportNavigationButton extends StatefulWidget {
  const _ReportNavigationButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<_ReportNavigationButton> createState() =>
      _ReportNavigationButtonState();
}

class _ReportNavigationButtonState extends State<_ReportNavigationButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Buat laporan',
      child: Semantics(
        button: true,
        label: 'Buat laporan',
        child: ExcludeSemantics(
          child: Center(
            child: SizedBox.square(
              dimension: 48,
              child: Material(
                color: Colors.white,
                elevation: 1,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.onPressed,
                  onTapDown: (_) => _setPressed(true),
                  onTapUp: (_) => _setPressed(false),
                  onTapCancel: () => _setPressed(false),
                  hoverColor: FixbackColors.secondary,
                  splashColor: FixbackColors.secondary,
                  child: Center(
                    child: AnimatedScale(
                      scale: _pressed ? AppMotion.strongPressScale : 1,
                      duration: AppMotion.duration(context, AppMotion.press),
                      curve: AppMotion.curve(context, AppMotion.standard),
                      child: const Icon(
                        Icons.add_rounded,
                        size: 28,
                        color: FixbackColors.primary,
                      ),
                    ),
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

class _NavigationDestination {
  const _NavigationDestination({
    required this.label,
    required this.inactiveIcon,
    required this.activeIcon,
  });

  final String label;
  final IconData inactiveIcon;
  final IconData activeIcon;
}

class _SettingsPlaceholder extends StatelessWidget {
  const _SettingsPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FixbackColors.background,
      appBar: AppBar(title: const Text('Pengaturan')),
      body: Center(
        child: Text(
          'Pengaturan aplikasi akan tersedia di sini.',
          style: FixbackTypography.bodyMediumStyle.copyWith(
            color: FixbackColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
