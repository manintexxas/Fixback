import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_icon_action_button.dart';
import 'package:user/app/shell/widgets/app_menu_header.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    required this.onLogoutTap,
    super.key,
  });

  final Future<bool> Function() onLogoutTap;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _isAccountExpanded = false;
  bool _isLoggingOut = false;

  Future<void> _handleLogoutTap() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);

    var didLogout = false;
    try {
      didLogout = await widget.onLogoutTap();
    } catch (_) {
      didLogout = false;
    }

    if (!mounted) return;
    if (didLogout) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      setState(() => _isLoggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            AppMenuHeader(
              key: const ValueKey('settings-header'),
              child: Row(
                children: [
                  Text(
                    'Settings',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  AppIconActionButton(
                    key: const ValueKey('settings-close-button'),
                    icon: Icons.close_rounded,
                    tooltip: 'Close settings',
                    semanticLabel: 'Close settings',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  FixbackSizes.pagePadding,
                  FixbackSizes.space4,
                  FixbackSizes.pagePadding,
                  FixbackSizes.space5,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(
                        FixbackSizes.cardRadius,
                      ),
                      child: InkWell(
                        key: const ValueKey('settings-account-expand'),
                        borderRadius: BorderRadius.circular(
                          FixbackSizes.cardRadius,
                        ),
                        onTap: () => setState(
                          () => _isAccountExpanded = !_isAccountExpanded,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(FixbackSizes.space3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.cardRadius,
                            ),
                            border: Border.all(color: fixback.borderSubtle),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    FixbackSizes.radiusMedium,
                                  ),
                                ),
                                child: Icon(
                                  Icons.manage_accounts_outlined,
                                  color: theme.colorScheme.primary,
                                  size: 21,
                                ),
                              ),
                              const SizedBox(width: FixbackSizes.space3),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Account',
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Sign-in and session management',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: fixback.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: FixbackSizes.space2),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isAccountExpanded
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded,
                                    color: fixback.textSecondary,
                                  ),
                                  Text(
                                    _isAccountExpanded ? 'Close' : 'Manage',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: _isAccountExpanded
                                          ? theme.colorScheme.primary
                                          : fixback.textSecondary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeInOutCubic,
                      alignment: Alignment.topCenter,
                      child: _isAccountExpanded
                          ? Container(
                              key: const ValueKey('settings-account-expanded'),
                              padding: const EdgeInsets.only(
                                left: FixbackSizes.space3,
                                right: FixbackSizes.space3,
                                bottom: FixbackSizes.space2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface,
                                border: Border(
                                  left: BorderSide(color: fixback.borderSubtle),
                                  right: BorderSide(color: fixback.borderSubtle),
                                  bottom: BorderSide(color: fixback.borderSubtle),
                                ),
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(
                                    FixbackSizes.cardRadius,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Divider(
                                    height: 1,
                                    color: fixback.borderSubtle,
                                  ),
                                  const SizedBox(height: FixbackSizes.space2),
                                  Text(
                                    'Manage the session currently signed in to this device.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: fixback.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: FixbackSizes.space2),
                                  SizedBox(
                                    height: 44,
                                    child: TextButton.icon(
                                      key: const ValueKey('settings-logout-button'),
                                      onPressed: _isLoggingOut
                                          ? null
                                          : _handleLogoutTap,
                                      style: TextButton.styleFrom(
                                        alignment: Alignment.centerLeft,
                                        foregroundColor: theme.colorScheme.error,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: FixbackSizes.space2,
                                        ),
                                      ),
                                      icon: _isLoggingOut
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.logout_outlined,
                                              size: 19,
                                            ),
                                      label: Text(
                                        _isLoggingOut ? 'LOGGING OUT' : 'LOG OUT',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                    const SizedBox(height: FixbackSizes.space3),
                    Divider(
                      key: const ValueKey('settings-bottom-divider'),
                      height: 1,
                      color: fixback.borderSubtle,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
