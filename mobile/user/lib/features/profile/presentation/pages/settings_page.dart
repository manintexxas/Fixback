import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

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
                  IconButton(
                    key: const ValueKey('settings-back-button'),
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: FixbackSizes.space2),
                  Text(
                    'Settings',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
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
                    Text(
                      'Account',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: fixback.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: FixbackSizes.space2),
                    Text(
                      'Manage your FIXBACK account session.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: fixback.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    Divider(color: fixback.borderSubtle, height: 1),
                    const SizedBox(height: FixbackSizes.space4),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('settings-logout-button'),
                        onPressed: _isLoggingOut ? null : _handleLogoutTap,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          foregroundColor: theme.colorScheme.error,
                          side: BorderSide(color: fixback.borderSubtle),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              FixbackSizes.radiusMedium,
                            ),
                          ),
                          textStyle: FixbackTypography.labelLargeStyle.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.35,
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
                            : const Icon(Icons.logout_outlined),
                        label: Text(
                          _isLoggingOut ? 'LOGGING OUT' : 'LOG OUT',
                        ),
                      ),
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
